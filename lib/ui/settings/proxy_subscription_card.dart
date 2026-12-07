import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../local_store.dart';
import '../../proxy_core.dart';
import '../../proxy_subscription.dart';
import '../../resource_settings.dart';
import '../../resource_settings_editor.dart';
import '../widgets/focus_ring.dart';
import '../widgets/form_text_field.dart';
import 'settings_rows.dart';

class ProxySubscriptionCard extends StatefulWidget {
  const ProxySubscriptionCard({
    super.key,
    required this.store,
    required this.editor,
  });
  final LocalStore store;
  final ResourceSettingsEditor editor;

  @override
  State<ProxySubscriptionCard> createState() => _ProxySubscriptionCardState();
}

class _ProxySubscriptionCardState extends State<ProxySubscriptionCard> {
  final _subscription = ProxySubscriptionStore();
  final _link = TextEditingController();
  bool _starting = false;
  String? _message;

  ResourceSettings? get _settings => widget.editor.settings;

  int get _preferredPort {
    final port = _subscription.value.port;
    return port >= 17890 && port < 17940 ? port : 0;
  }

  @override
  void initState() {
    super.initState();
    _subscription.addListener(_changed);
    _subscription.load().then((_) {
      if (!mounted) return;
      _link.text = _subscription.value.url;
      final value = _subscription.value;
      if (value.url.isNotEmpty) {
        final age =
            DateTime.now().millisecondsSinceEpoch - value.updatedAt;
        if (age > const Duration(hours: 6).inMilliseconds) {
          _subscription.refresh();
        }
      }
      if (value.enabled && value.config.isNotEmpty) {
        _restore();
      }
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _subscription.removeListener(_changed);
    _subscription.dispose();
    _link.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      final port = await ProxyCore.instance.start(
        _subscription.value.config,
        preferredPort: _preferredPort,
        node: _subscription.value.node,
      );
      await _subscription.save(_subscription.value.copyWith(port: port));
      if (mounted) {
        setState(
          () => _message = tr('内核运行中 · 127.0.0.1:{0}', [port]),
        );
      }
    } catch (failure) {
      if (mounted) setState(() => _message = '$failure');
    }
  }

  Future<void> _import() async {
    final link = _link.text.trim();
    if (link.isEmpty) return;
    setState(() => _message = null);
    await _subscription.save(
      _subscription.value.copyWith(url: link, error: ''),
    );
    await _subscription.refresh();
    if (!mounted) return;
    if (_subscription.value.enabled && _subscription.value.config.isNotEmpty) {
      await _restore();
    }
  }

  Future<void> _refresh() async {
    if (_subscription.value.url.isEmpty) return;
    await _subscription.refresh();
  }

  Future<void> _toggle(bool enabled) async {
    final settings = _settings;
    if (settings == null || _starting) return;
    final value = _subscription.value;
    if (enabled) {
      if (value.config.isEmpty) {
        setState(() => _message = tr('先导入订阅，再打开开关'));
        return;
      }
      setState(() {
        _starting = true;
        _message = tr('正在启动内核…');
      });
      try {
        final port = await ProxyCore.instance.start(
          value.config,
          preferredPort: _preferredPort,
          node: value.node,
        );
        await widget.editor.save(
          settings.copyWith(
            proxyMode: 'manual',
            proxyUrl: 'http://127.0.0.1:$port',
          ),
        );
        await _subscription.save(
          value.copyWith(enabled: true, port: port),
        );
        if (mounted) {
          setState(
            () => _message = tr('内核运行中 · 127.0.0.1:{0}', [port]),
          );
        }
      } catch (failure) {
        await _subscription.save(value.copyWith(enabled: false));
        if (mounted) setState(() => _message = '$failure');
      } finally {
        if (mounted) setState(() => _starting = false);
      }
      return;
    }
    await ProxyCore.instance.stop();
    await widget.editor.save(
      settings.copyWith(proxyMode: 'auto', proxyUrl: ''),
    );
    await _subscription.save(value.copyWith(enabled: false));
    if (mounted) setState(() => _message = tr('已关闭，只影响本 App'));
  }

  Future<void> _pickNode() async {
    final value = _subscription.value;
    final nodes = ProxyCore.instance.nodesOf(value.config);
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.7,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr('选择节点'),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        tr('{0} 个可选', [nodes.length + 1]),
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      ListTile(
                        title: Text(tr('自动选择（推荐）')),
                        subtitle: Text(
                          tr('内核自己测速，挑当前最快的，挂了会自动换'),
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        trailing: value.node.isEmpty
                            ? Icon(Icons.check_rounded, color: colors.primary)
                            : null,
                        onTap: () => Navigator.of(context).pop(''),
                      ),
                      if (nodes.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                          child: Text(
                            tr('这个订阅没有列出节点（节点在远端），只能用自动选择'),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      for (final node in nodes)
                        ListTile(
                          title: Text(
                            node,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: value.node == node
                              ? Icon(
                                  Icons.check_rounded,
                                  color: colors.primary,
                                )
                              : null,
                          onTap: () => Navigator.of(context).pop(node),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    final next = value.copyWith(node: picked);
    await _subscription.save(next);
    if (!next.enabled) return;
    setState(() => _message = tr('正在切换节点…'));
    try {
      final port = await ProxyCore.instance.start(
        next.config,
        preferredPort: _preferredPort,
        node: picked,
      );
      await _subscription.save(next.copyWith(port: port));
      if (mounted) {
        setState(
          () => _message = picked.isEmpty
              ? tr('自动选择 · 内核运行中 · 127.0.0.1:{0}', [port])
              : tr('已固定「{0}」 · 127.0.0.1:{1}', [picked, port]),
        );
      }
    } catch (failure) {
      if (mounted) setState(() => _message = '$failure');
    }
  }

  String _updatedLabel(int millis) {
    if (millis <= 0) return '';
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return tr('刚刚更新');
    if (diff.inHours < 1) return tr('{0} 分钟前更新', [diff.inMinutes]);
    if (diff.inDays < 1) return tr('{0} 小时前更新', [diff.inHours]);
    return tr('{0} 天前更新', [diff.inDays]);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final subscription = _subscription.value;
    final settings = _settings;
    final canEdit = settings != null && !widget.editor.saving && !_starting;
    final expire = subscription.expireAt;
    final supported = ProxyCore.instance.supported;
    return SettingsCard(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tr('订阅'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (subscription.url.isNotEmpty)
                FocusRing(
                  radius: 20,
                  child: IconButton(
                    tooltip: tr('刷新流量'),
                    visualDensity: VisualDensity.compact,
                    onPressed: _subscription.refreshing ? null : _refresh,
                    icon: _subscription.refreshing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 20),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(
            tr('App 自带 Mihomo 内核：粘订阅链接就能直接用，不用另装 Clash。开关只让黑白短剧库走代理，系统和其他应用不受影响。'),
            style: TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: FormTextField(
            controller: _link,
            url: true,
            enabled: canEdit,
            decoration: InputDecoration(
              labelText: tr('订阅链接'),
              hintText: 'https://…/subscribe?...',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(
            children: [
              const Spacer(),
              FocusRing(
                radius: 20,
                child: FilledButton.tonalIcon(
                  onPressed: canEdit ? _import : null,
                  icon: const Icon(Icons.cloud_download_outlined, size: 18),
                  label: Text(tr('导入')),
                ),
              ),
            ],
          ),
        ),
        if (subscription.url.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        subscription.name.isEmpty
                            ? tr('已保存订阅')
                            : subscription.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (subscription.nodes > 0)
                      Text(
                        tr('{0} 个节点', [subscription.nodes]),
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                if (subscription.hasTraffic) ...[
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: subscription.progress,
                      minHeight: 6,
                      backgroundColor: colors.surfaceContainerHighest,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr('已用 {0} / {1}，还剩 {2}', [
                      formatTraffic(subscription.used),
                      formatTraffic(subscription.total),
                      formatTraffic(subscription.remaining),
                    ]),
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ] else
                  Text(
                    tr('这个订阅没有返回流量信息'),
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                if (expire != null || subscription.updatedAt > 0)
                  Text(
                    [
                      if (expire != null)
                        tr('{0} 到期', [formatExpire(subscription.expire)]),
                      if (subscription.updatedAt > 0)
                        _updatedLabel(subscription.updatedAt),
                    ].join(' · '),
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (subscription.config.isNotEmpty)
          ListTile(
            title: Text(tr('节点')),
            subtitle: Text(
              subscription.node.isEmpty
                  ? tr('自动选择（内核测速挑最快）')
                  : subscription.node,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: canEdit ? _pickNode : null,
          ),
        if (subscription.error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(
              subscription.error,
              style: TextStyle(fontSize: 12.5, color: colors.error),
            ),
          ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(
              _message!,
              style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
            ),
          ),
        SwitchTile(
          title: tr('只给黑白短剧库开代理'),
          subtitle: !supported
              ? tr('这个平台暂不支持内置内核，可以先用外部代理地址')
              : subscription.enabled
              ? tr('已开启，App 流量走 127.0.0.1:{0}', [subscription.port])
              : tr('打开后内置内核启动，只影响本 App'),
          value: subscription.enabled && settings != null,
          onChanged: canEdit && supported ? _toggle : null,
        ),
      ],
    );
  }
}
