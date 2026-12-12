import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart' as url_launcher;

import '../app_language.dart';
import '../app_update.dart';
import '../core_bridge.dart';
import '../diary_service.dart';
import '../drama_social.dart';
import '../local_store.dart';
import '../update_downloader.dart';
import 'app_scope.dart';

var _backgroundStarted = false;
var _checked = false;
const _manualCooldown = Duration(seconds: 30);
DateTime? _lastManualCheck;

/// 2026-12-12：更新包优先从我们自己的服务器下（稳定、有 Range），
/// 失败再退回 GitHub（走镜像测速），两个都失败才算失败。
Future<File> _downloadUpdate(
  AppRepository repository,
  AppUpdate update, {
  void Function(double progress)? onProgress,
  void Function(int received, int total)? onBytes,
}) async {
  final candidates = <String>[];
  void add(String url) {
    final trimmed = url.trim();
    if (trimmed.isNotEmpty && !candidates.contains(trimmed)) candidates.add(trimmed);
  }

  add(update.serverUrl);
  if (update.downloadUrl.isNotEmpty) {
    try {
      add(await repository.resolveUpdateDownload(update.downloadUrl));
    } catch (_) {}
    add(update.downloadUrl);
  }
  Object? lastError;
  for (final url in candidates) {
    try {
      return await UpdateDownloader.download(
        url,
        onProgress: onProgress,
        onBytes: onBytes,
      );
    } catch (error) {
      lastError = error;
    }
  }
  throw lastError ?? StateError(tr('没拿到下载地址，过一会儿再试'));
}

/// 后台配的网盘兜底（更新失败时给一个「用网盘下载」）。
Future<({String url, String text})> _updateFallbackLink() async {
  try {
    final config = await DramaSocial.config();
    final url = (config?['upFallbackUrl'] as String? ?? '').trim();
    final text = (config?['upFallbackText'] as String? ?? '').trim();
    if (url.isNotEmpty) return (url: url, text: text);
  } catch (_) {}
  return (url: '', text: '');
}
AppUpdate? _lastManualUpdate;

enum _UpdateChoice { mute, skip, dismiss, download, mirrorDownload }

void startBackgroundStartupTasks(BuildContext context, LocalStore store) {
  if (_backgroundStarted) return;
  _backgroundStarted = true;
  final repository = AppScope.of(context).repository;
  unawaited(repository.updateBundledModules().catchError((_) => false));
  if (store.shareUsage) {
    unawaited(() async {
      final String current;
      try {
        current = await currentAppVersion();
      } catch (_) {
        return;
      }
      // 后台统计只认这一条，先发；后面那个 ping 是历史遗留，挂了也不能连累它。
      try {
        await DramaSocial.reportLaunch(version: current);
      } catch (_) {}
      try {
        await repository.reportUsage(current);
      } catch (_) {}
    }());
  }
}

Future<void> runStartupChecks(
  BuildContext context,
  LocalStore store,
) async {
  // 每次真正打开界面都重新查一次：Activity 被重建、进程还活着时也不能漏掉强制更新。
  _checked = false;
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
    if (latest == null) {
      if (forced) DiaryService.add('[Update] 强更开着，但没有比 $current 更新的版本');
      return;
    }
    update = latest;
  } catch (error) {
    if (forced) DiaryService.add('[Update] 强更检查失败：$error');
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

/// 后台把「强制更新」打开后，低于最新版就必须更新：整页盖住，不能返回、不能跳过。
var _forcedRouteOpen = false;

Future<void> _forceUpdate(
  BuildContext context,
  String current,
  AppUpdate update,
) async {
  if (_forcedRouteOpen) return;
  final navigator = Navigator.of(context, rootNavigator: true);
  while (context.mounted) {
    _forcedRouteOpen = true;
    try {
      await navigator.push<void>(
        PageRouteBuilder<void>(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 220),
          reverseTransitionDuration: const Duration(milliseconds: 160),
          pageBuilder: (_, _, _) =>
              _ForcedUpdatePage(current: current, update: update),
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      );
    } catch (_) {
      return;
    } finally {
      _forcedRouteOpen = false;
    }
    if (!context.mounted) return;
    // 正常情况这页不会退出；万一被系统或代码关掉，立刻再盖回去，不留可用空档。
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
}

/// 强制更新的整页界面：版本信息 + 下载进度都在这页里完成，中间没有能回到首页的缝。
class _ForcedUpdatePage extends StatefulWidget {
  const _ForcedUpdatePage({required this.current, required this.update});
  final String current;
  final AppUpdate update;

  @override
  State<_ForcedUpdatePage> createState() => _ForcedUpdatePageState();
}

class _ForcedUpdatePageState extends State<_ForcedUpdatePage> {
  bool _downloading = false;
  double _progress = 0;
  String _error = '';
  String _fallbackUrl = '';
  String _fallbackText = '';
  File? _file;

  String _speedText = '';

  String get _buttonLabel => _file != null
      ? tr('打开安装包')
      : _error.isEmpty
      ? tr('立即更新')
      : tr('重试');

  Future<void> _install() async {
    if (_downloading) return;
    final existing = _file;
    if (existing != null) {
      await _openInstaller(existing);
      return;
    }
    setState(() {
      _downloading = true;
      _progress = 0;
      _speedText = '';
      _error = '';
    });
    try {
      final repository = AppScope.of(context).repository;
      final startedAt = DateTime.now();
      final file = await _downloadUpdate(
        repository,
        widget.update,
        onProgress: (value) {
          if (mounted) setState(() => _progress = value);
        },
        onBytes: (received, total) {
          final seconds = DateTime.now().difference(startedAt).inMilliseconds / 1000;
          if (seconds < 0.8 || received <= 0) return;
          final mbps = received / 1024 / 1024 / seconds;
          if (mounted) {
            setState(() => _speedText = '${mbps.toStringAsFixed(1)} MB/s');
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _file = file;
        _downloading = false;
        _progress = 1;
      });
      await _openInstaller(file);
    } catch (error) {
      final fallback = await _updateFallbackLink();
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = tr('下载失败：{0}', ['$error']);
        _fallbackUrl = fallback.url;
        _fallbackText = fallback.text;
      });
    }
  }

  Future<void> _openFallback() async {
    if (_fallbackUrl.isEmpty) return;
    try {
      await url_launcher.launchUrl(
        Uri.parse(_fallbackUrl),
        mode: url_launcher.LaunchMode.externalApplication,
      );
    } catch (_) {}
  }

  Future<void> _openInstaller(File file) async {
    try {
      await UpdateDownloader.open(file);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = tr('安装包已下载：{0}', [file.path]);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      height: 1.5,
    );
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: colors.surface,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 86,
                        height: 86,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.primaryContainer,
                        ),
                        child: Icon(
                          Icons.system_update_alt_rounded,
                          size: 40,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      tr('必须更新才能继续用'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      tr(
                        '当前版本 {0}，新版本 {1}。更新完才能打开 App。',
                        [formatDisplayVersion(widget.current),
                         formatDisplayVersion(widget.update.version)],
                      ),
                      textAlign: TextAlign.center,
                      style: muted,
                    ),
                    const SizedBox(height: 22),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest.withValues(
                          alpha: 0.55,
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(tr('当前版本'), style: muted),
                                const SizedBox(height: 3),
                                Text(
                                  formatDisplayVersion(widget.current),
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
                                Text(tr('新版本'), style: muted),
                                const SizedBox(height: 3),
                                Text(
                                  formatDisplayVersion(widget.update.version),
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
                    const SizedBox(height: 22),
                    if (_downloading) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: _progress > 0 ? _progress : null,
                          minHeight: 6,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _progress > 0
                            ? tr('已下载 {0}%', [
                                '${(_progress * 100).toStringAsFixed(0)}',
                              ]) +
                                  (_speedText.isEmpty
                                      ? ''
                                      : ' · $_speedText')
                            : tr('准备下载…'),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tr('请保持网络连接，下载完会自动打开安装界面。'),
                        textAlign: TextAlign.center,
                        style: muted,
                      ),
                    ] else ...[
                      SizedBox(
                        height: 52,
                        child: FilledButton(
                          autofocus: true,
                          onPressed: _install,
                          child: Text(_buttonLabel),
                        ),
                      ),
                      if (_file != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          tr('如果安装界面没有弹出，点上面的按钮再打开一次。'),
                          textAlign: TextAlign.center,
                          style: muted,
                        ),
                      ],
                    ],
                    if (_error.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.errorContainer.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _error,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onErrorContainer,
                            height: 1.4,
                          ),
                        ),
                      ),
                      if (_fallbackUrl.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        TextButton.icon(
                          onPressed: _openFallback,
                          icon: const Icon(Icons.cloud_download_outlined, size: 18),
                          label: Text(
                            _fallbackText.isEmpty
                                ? tr('用网盘下载')
                                : _fallbackText,
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 26),
                    Text(
                      tr('更新后才能继续使用，不能跳过。'),
                      textAlign: TextAlign.center,
                      style: muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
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
                        Text(
                          tr('新版本 {0}', [
                            formatDisplayVersion(update.version),
                          ]),
                          style: smallMuted,
                        ),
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
  if (update.serverUrl.isEmpty && update.downloadUrl.isEmpty) {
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
    final file = await _downloadUpdate(
      repository,
      update,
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
    final fallback = await _updateFallbackLink();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('下载更新失败，过一会儿再试')),
          action: fallback.url.isEmpty
              ? null
              : SnackBarAction(
                  label: fallback.text.isEmpty ? tr('用网盘下载') : fallback.text,
                  onPressed: () {
                    url_launcher.launchUrl(
                      Uri.parse(fallback.url),
                      mode: url_launcher.LaunchMode.externalApplication,
                    );
                  },
                ),
        ),
      );
    }
  } finally {
    progress.dispose();
  }
}
