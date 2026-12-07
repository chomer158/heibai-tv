import 'dart:async';

import 'package:flutter/material.dart';

import '../app_language.dart';
import '../app_update.dart';
import '../core_bridge.dart';
import '../drama_social.dart';
import '../local_store.dart';
import '../update_downloader.dart';
import 'app_scope.dart';

var _backgroundStarted = false;
var _checked = false;
const _manualCooldown = Duration(seconds: 30);
DateTime? _lastManualCheck;
AppUpdate? _lastManualUpdate;

enum _UpdateChoice { mute, skip, dismiss, download, mirrorDownload }

void startBackgroundStartupTasks(BuildContext context, LocalStore store) {
  if (_backgroundStarted) return;
  _backgroundStarted = true;
  final repository = AppScope.of(context).repository;
  unawaited(repository.updateBundledModules().catchError((_) => false));
  if (store.shareUsage) {
    unawaited(() async {
      try {
        final current = await currentAppVersion();
        await repository.reportUsage(current);
        await DramaSocial.reportLaunch(version: current);
      } catch (_) {}
    }());
  }
}

Future<void> runStartupChecks(
  BuildContext context,
  LocalStore store,
) async {
  startBackgroundStartupTasks(context, store);
  await _checkAppUpdateAtStartup(context, store);
}

Future<void> _checkAppUpdateAtStartup(
  BuildContext context,
  LocalStore store,
) async {
  if (_checked) return;
  _checked = true;
  final repository = AppScope.of(context).repository;
  final String current;
  final AppUpdate update;
  var forced = false;
  try {
    current = await currentAppVersion();
    final remote = await DramaSocial.config();
    forced = remote?['forceUpdate'] == true;
    if (!forced && !store.checkUpdates) return;
    final latest = await repository.checkUpdate(current);
    if (latest == null) return;
    update = latest;
  } catch (_) {
    return;
  }
  if (!context.mounted) return;
  if (forced) {
    await _forceUpdate(context, current, update);
    return;
  }
  if (update.version == store.ignoredUpdate) return;
  final choice = await _askUpdate(context, current, update, manual: false);
  switch (choice) {
    case _UpdateChoice.mute:
      await store.setCheckUpdates(false);
    case _UpdateChoice.skip:
      await store.setIgnoredUpdate(update.version);
    case _UpdateChoice.download || _UpdateChoice.mirrorDownload:
      if (context.mounted) await _installUpdate(context, update);
    case _UpdateChoice.dismiss || null:
      return;
  }
}

bool _checkingBackground = false;

/// App 一直开着的时候也要能发现新版本：每 10 分钟、回到前台各查一次。
Future<void> checkUpdatePeriodically(
  BuildContext context,
  LocalStore store,
) async {
  if (_checkingBackground) return;
  _checkingBackground = true;
  try {
    final repository = AppScope.of(context).repository;
    final String current;
    final AppUpdate? update;
    var forced = false;
    try {
      current = await currentAppVersion();
      final remote = await DramaSocial.config();
      forced = remote?['forceUpdate'] == true;
      if (!forced && !store.checkUpdates) return;
      update = await repository.checkUpdate(current);
    } catch (_) {
      return;
    }
    if (update == null || !context.mounted) return;
    if (forced) {
      await _forceUpdate(context, current, update);
      return;
    }
    if (update.version == store.ignoredUpdate) return;
    final choice = await _askUpdate(context, current, update, manual: false);
    switch (choice) {
      case _UpdateChoice.mute:
        await store.setCheckUpdates(false);
      case _UpdateChoice.skip:
        await store.setIgnoredUpdate(update.version);
      case _UpdateChoice.download || _UpdateChoice.mirrorDownload:
        if (context.mounted) await _installUpdate(context, update);
      case _UpdateChoice.dismiss || null:
        return;
    }
  } finally {
    _checkingBackground = false;
  }
}

Future<void> checkUpdateManually(BuildContext context) async {
  final repository = AppScope.of(context).repository;
  final messenger = ScaffoldMessenger.of(context);
  final String current;
  final AppUpdate? update;
  try {
    current = await currentAppVersion();
    final last = _lastManualCheck;
    if (last != null && DateTime.now().difference(last) < _manualCooldown) {
      update = _lastManualUpdate;
    } else {
      update = await repository.checkUpdate(current);
      _lastManualCheck = DateTime.now();
      _lastManualUpdate = update;
    }
  } catch (failure) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          failure is AppFailure
              ? tr('检查更新失败：{0}', [failure])
              : tr('检查更新失败，请稍后再试'),
        ),
      ),
    );
    return;
  }
  if (update == null) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(tr('已是最新版本（如果刚发过版，可能更新服务器还没指过来）')),
      ),
    );
    return;
  }
  if (!context.mounted) return;
  final choice = await _askUpdate(context, current, update, manual: true);
  if (!context.mounted) return;
  if (choice == _UpdateChoice.mirrorDownload ||
      choice == _UpdateChoice.download) {
    await _installUpdate(context, update);
  }
}

Future<_UpdateChoice?> _askUpdate(
  BuildContext context,
  String current,
  AppUpdate update, {
  required bool manual,
}) {
  return showDialog<_UpdateChoice>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (dialogContext) => _UpdateDialog(
      current: current,
      update: update,
      manual: manual,
    ),
  );
}

/// 后台把「强制更新」打开后，低于最新版就一直卡在这里，更新完才能用。
Future<void> _forceUpdate(
  BuildContext context,
  String current,
  AppUpdate update,
) async {
  while (context.mounted) {
    final choice = await showDialog<_UpdateChoice>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: _UpdateDialog(
          current: current,
          update: update,
          manual: true,
          forced: true,
        ),
      ),
    );
    if (choice != _UpdateChoice.download) return;
    if (!context.mounted) return;
    await _installUpdate(context, update);
  }
}

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog({
    required this.current,
    required this.update,
    required this.manual,
    this.forced = false,
  });
  final String current;
  final AppUpdate update;
  final bool manual;
  final bool forced;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final smallMuted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      height: 1.4,
    );
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.primaryContainer,
                    ),
                    child: Icon(
                      Icons.system_update_alt_rounded,
                      size: 22,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(forced ? '必须更新才能继续用' : '发现新版本'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(tr('新版本 {0}', [update.version]), style: smallMuted),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('当前版本'), style: smallMuted),
                          const SizedBox(height: 2),
                          Text(
                            current,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(tr('新版本'), style: smallMuted),
                          const SizedBox(height: 2),
                          Text(
                            update.version,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (forced) ...[
                const SizedBox(height: 12),
                Text(
                  tr('这个版本太旧了，更新完才能打开 App。'),
                  style: smallMuted,
                ),
              ] else if (!manual) ...[
                const SizedBox(height: 14),
                Text(
                  tr('选「不再提醒」后，可在 设置 › 关于 里重新打开检查更新。'),
                  style: smallMuted,
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                height: 48,
                child: FilledButton(
                  autofocus: true,
                  onPressed: () => Navigator.pop(
                    context,
                    _UpdateChoice.download,
                  ),
                  child: Text(tr('立即更新')),
                ),
              ),
              if (!forced) ...[
                const SizedBox(height: 4),
                SizedBox(
                  height: 44,
                  child: TextButton(
                    onPressed: () =>
                        Navigator.pop(context, _UpdateChoice.dismiss),
                    child: Text(tr('稍后再说')),
                  ),
                ),
              ],
              if (!manual) ...[
                Divider(
                  height: 20,
                  color: colors.outlineVariant.withValues(alpha: 0.5),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: colors.onSurfaceVariant,
                      ),
                      onPressed: () => Navigator.pop(context, _UpdateChoice.skip),
                      child: Text(tr('忽略此版本')),
                    ),
                    Text('·', style: smallMuted),
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: colors.onSurfaceVariant,
                      ),
                      onPressed: () => Navigator.pop(context, _UpdateChoice.mute),
                      child: Text(tr('不再提醒')),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _installUpdate(BuildContext context, AppUpdate update) async {
  final repository = AppScope.of(context).repository;
  var url = '';
  if (update.downloadUrl.isNotEmpty) {
    try {
      url = await repository.resolveUpdateDownload(update.downloadUrl);
    } catch (_) {
      url = update.downloadUrl;
    }
  }
  if (url.isEmpty) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('没拿到下载地址，过一会儿再试'))),
      );
    }
    return;
  }
  if (!context.mounted) return;
  final progress = ValueNotifier<double>(0);
  final navigator = Navigator.of(context, rootNavigator: true);
  var closed = false;
  void closeProgress() {
    if (closed) return;
    closed = true;
    try {
      navigator.pop();
    } catch (_) {}
  }

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      title: Text(tr('正在下载更新')),
      content: ValueListenableBuilder<double>(
        valueListenable: progress,
        builder: (context, value, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinearProgressIndicator(value: value > 0 ? value : null),
            const SizedBox(height: 12),
            Text(
              value > 0
                  ? tr('已下载 {0}%', ['${(value * 100).toStringAsFixed(0)}'])
                  : tr('准备下载…'),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );

  try {
    final file = await UpdateDownloader.download(
      url,
      onProgress: (value) => progress.value = value,
    );
    closeProgress();
    if (!context.mounted) return;
    try {
      await UpdateDownloader.open(file);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('安装包已下载：{0}', [file.path]))),
        );
      }
    }
  } catch (_) {
    closeProgress();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('下载更新失败，过一会儿再试'))),
      );
    }
  } finally {
    progress.dispose();
  }
}
