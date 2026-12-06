import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_language.dart';
import '../../local_store.dart';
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
  final _port = TextEditingController(text: '7890');
  bool _testing = false;
  String? _testResult;

  ResourceSettings? get _settings => widget.editor.settings;

  @override
  void initState() {
    super.initState();
    _subscription.addListener(_changed);
    _subscription.load().then((_) {
      if (!mounted) return;
      _link.text = _subscription.value.url;
      _port.text = '${_subscription.value.port}';
      if (_subscription.value.url.isNotEmpty) {
        final age =
            DateTime.now().millisecondsSinceEpoch -
            _subscription.value.updatedAt;
        if (age > const Duration(hours: 6).inMilliseconds) {
          _subscription.refresh();
        }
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
    _port.dispose();
    super.dispose();
  }

  int get _portValue => int.tryParse(_port.text.trim()) ?? 7890;

  Future<void> _import() async {
    final link = _link.text.trim();
    if (link.isEmpty) return;
    await _subscription.save(
      _subscription.value.copyWith(
        url: link,
        port: _portValue,
        error: '',
      ),
    );
    await _subscription.refresh();
  }

  Future<void> _refresh() async {
    if (_subscription.value.url.isEmpty) return;
    await _subscription.save(
      _subscription.value.copyWith(port: _portValue),
    );
    await _subscription.refresh();
  }

  Future<void> _savePort() async {
    if (_subscription.value.port == _portValue) return;
    await _subscription.save(_subscription.value.copyWith(port: _portValue));
    if (_subscription.value.enabled) {
      final settings = _settings;
      if (settings != null) await _applyProxy(settings, _portValue);
    }
  }

  Future<void> _toggle(bool enabled) async {
    final settings = _settings;
    if (settings == null) return;
    await _subscription.save(
      _subscription.value.copyWith(enabled: enabled, port: _portValue),
    );
    if (enabled) {
      await _applyProxy(settings, _portValue);
      await _test();
    } else {
      await widget.editor.save(
        settings.copyWith(proxyMode: 'auto', proxyUrl: ''),
      );
    }
  }

  Future<void> _applyProxy(ResourceSettings settings, int port) =>
      widget.editor.save(
        settings.copyWith(
          proxyMode: 'manual',
          proxyUrl: 'http://127.0.0.1:$port',
        ),
      );

  Future<void> _test() async {
    final port = _portValue;
    setState(() {
      _testing = true;
      _testResult = null;
    });
    Socket? socket;
    try {
      socket = await Socket.connect(
        '127.0.0.1',
        port,
        timeout: const Duration(seconds: 2),
      );
      if (mounted) setState(() => _testResult = tr('端口连通，可以用了'));
    } catch (_) {
      if (mounted) {
        setState(
          () => _testResult = tr(
            '连不上 127.0.0.1:{0}，先在本机打开 Clash / Mihomo',
            [port],
          ),
        );
      }
    } finally {
      socket?.destroy();
      if (mounted) setState(() => _testing = false);
    }
  }

  String _updatedLabel(int millis) {
    if (millis <= 0) return '';
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    final now = DateTime.now();
    final diff = now.difference(time);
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
    final canEdit = settings != null && !widget.editor.saving;
    final expire = subscription.expireAt;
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
            tr('把机场的 Clash / Mihomo 订阅链接粘进来，App 会记住它、显示流量。开启后只让黑白短剧库走代理，系统和其他应用不受影响。'),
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
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(
                width: 120,
                child: TextField(
                  controller: _port,
                  enabled: canEdit,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: tr('本地端口'),
                    hintText: '7890',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onSubmitted: (_) => _savePort(),
                ),
              ),
              const SizedBox(width: 8),
              FocusRing(
                radius: 20,
                child: TextButton(
                  onPressed: canEdit ? _test : null,
                  child: Text(_testing ? tr('检测中…') : tr('检测端口')),
                ),
              ),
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
                ] else if (subscription.url.isNotEmpty)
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
        if (subscription.error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(
              subscription.error,
              style: TextStyle(fontSize: 12.5, color: colors.error),
            ),
          ),
        if (_testResult != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(
              _testResult!,
              style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
            ),
          ),
        SwitchTile(
          title: tr('只给黑白短剧库开代理'),
          subtitle: subscription.enabled
              ? tr('已开启，走 127.0.0.1:{0}；系统和其他应用不受影响', [_portValue])
              : tr('只影响本 App，需要本机 Clash / Mihomo 在 127.0.0.1:{0} 监听', [
                  _portValue,
                ]),
          value: subscription.enabled && settings != null,
          onChanged: canEdit ? _toggle : null,
        ),
      ],
    );
  }
}
