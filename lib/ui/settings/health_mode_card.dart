import 'package:flutter/material.dart';

import '../../account_client.dart';
import '../../app_language.dart';
import '../../local_store.dart';
import '../widgets/group_card.dart';

/// 健康模式：开启后只显示红果短剧、隐藏换源入口，广场只看红果分享。
/// 退出要密码；忘记密码可以用幻想乐园账号密码重置。
class HealthModeCard extends StatelessWidget {
  const HealthModeCard({super.key, required this.store});

  final LocalStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        GroupCard(
          children: [
            SettingsTile(
              icon: Icons.health_and_safety_outlined,
              title: tr('健康模式'),
              subtitle: store.healthMode
                  ? tr('已开启：只显示红果短剧，换源按钮已隐藏，广场只看红果分享')
                  : tr('开启后只显示红果短剧，不能换源；退出要密码'),
              trailing: Switch(
                value: store.healthMode,
                onChanged: (value) => value ? _enable(context) : _disable(context),
              ),
              onTap: () => store.healthMode ? _disable(context) : _enable(context),
            ),
          ],
        ),
        GroupCard(
          children: [
            SettingsTile(
              icon: Icons.info_outline_rounded,
              title: tr('说明'),
              subtitle: tr(
                '健康模式密码是开启时自己设的；忘了可以用幻想乐园账号密码重置。'
                '开启后 App 只显示红果短剧，广场也只显示红果的分享。',
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Future<void> _enable(BuildContext context) async {
    if (!store.accountSignedIn) {
      _toast(context, tr('先登录幻想乐园账号再用健康模式'));
      return;
    }
    final password = await _askPassword(
      context,
      title: tr('设置健康模式密码'),
      description: tr('至少 4 位。以后退出健康模式要用它。'),
      confirm: true,
    );
    if (password == null) return;
    try {
      await store.enableHealthMode(password);
      if (context.mounted) _toast(context, tr('健康模式已开启'));
    } catch (error) {
      if (context.mounted) _toast(context, _message(error));
    }
  }

  Future<void> _disable(BuildContext context) async {
    final password = await _askPassword(
      context,
      title: tr('关闭健康模式'),
      description: tr('输入健康模式密码。'),
      allowForgot: true,
    );
    if (password == null) return;
    if (password == _forgotMarker) {
      await _forgot(context);
      return;
    }
    try {
      await store.disableHealthMode(password);
      if (context.mounted) _toast(context, tr('健康模式已关闭'));
    } catch (error) {
      if (context.mounted) _toast(context, _message(error));
    }
  }

  Future<void> _forgot(BuildContext context) async {
    if (!store.accountSignedIn) {
      _toast(context, tr('先登录幻想乐园账号再重置'));
      return;
    }
    final account = store.accountEmail;
    final accountPassword = await _askPassword(
      context,
      title: tr('验证幻想乐园账号'),
      description: tr('输入幻想乐园账号密码（{0}）来重置健康模式密码。', [account]),
    );
    if (accountPassword == null) return;
    final result = await AccountClient().login(account, accountPassword);
    if (!result.ok) {
      if (context.mounted) {
        _toast(
          context,
          result.error.isNotEmpty ? result.error : tr('幻想乐园账号密码不正确'),
        );
      }
      return;
    }
    if (!context.mounted) return;
    final next = await _askPassword(
      context,
      title: tr('设置新的健康模式密码'),
      description: tr('至少 4 位。健康模式仍然保持开启。'),
      confirm: true,
    );
    if (next == null) return;
    try {
      await store.resetHealthPassword(next);
      if (context.mounted) _toast(context, tr('健康模式密码已重置'));
    } catch (error) {
      if (context.mounted) _toast(context, _message(error));
    }
  }

  static const _forgotMarker = '__forgot__';

  Future<String?> _askPassword(
    BuildContext context, {
    required String title,
    String? description,
    bool confirm = false,
    bool allowForgot = false,
  }) => showDialog<String>(
    context: context,
    builder: (dialogContext) => _PasswordDialog(
      title: title,
      description: description,
      confirm: confirm,
      allowForgot: allowForgot,
    ),
  );

  static String _message(Object error) =>
      error.toString().replaceFirst('Bad state: ', '');

  static void _toast(BuildContext context, String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({
    required this.title,
    this.description,
    required this.confirm,
    required this.allowForgot,
  });

  final String title;
  final String? description;
  final bool confirm;
  final bool allowForgot;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  final _again = TextEditingController();
  String _error = '';

  @override
  void dispose() {
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  void _submit() {
    final password = _password.text.trim();
    if (password.length < 4) {
      setState(() => _error = tr('密码至少 4 位'));
      return;
    }
    if (widget.confirm && password != _again.text.trim()) {
      setState(() => _error = tr('两次输入的密码不一样'));
      return;
    }
    Navigator.pop(context, password);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.description != null) ...[
          Text(widget.description!),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _password,
          autofocus: true,
          obscureText: true,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: widget.confirm ? tr('新密码') : tr('密码'),
            hintText: tr('至少 4 位'),
            errorText: _error.isEmpty ? null : _error,
          ),
        ),
        if (widget.confirm) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _again,
            obscureText: true,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(labelText: tr('再输一次')),
          ),
        ],
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('取消')),
      ),
      if (widget.allowForgot)
        TextButton(
          onPressed: () => Navigator.pop(context, HealthModeCard._forgotMarker),
          child: Text(tr('忘记密码')),
        ),
      FilledButton(
        onPressed: _submit,
        child: Text(tr('确定')),
      ),
    ],
  );
}
