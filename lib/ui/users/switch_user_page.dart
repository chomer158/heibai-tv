import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../local_profiles.dart';
import '../../local_store.dart';
import '../widgets/group_card.dart';
import 'user_editor.dart';
import 'users_view.dart';

/// 登录页：用本机账号登录（账号名 + 密码），也可以直接点账号切过去。
///
/// 这版没有云端账号，账号就存在这台设备上；换设备要走备份导出。
class SwitchUserPage extends StatefulWidget {
  const SwitchUserPage({super.key, required this.store});
  final LocalStore store;

  @override
  State<SwitchUserPage> createState() => _SwitchUserPageState();
}

class _SwitchUserPageState extends State<SwitchUserPage> {
  final _name = TextEditingController();
  final _pin = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = tr('先填账号名'));
      return;
    }
    LocalProfile? match;
    for (final profile in widget.store.profiles) {
      if (profile.name == name) {
        match = profile;
        break;
      }
    }
    if (match == null) {
      setState(() => _error = tr('没有这个账号，点下面的「新建账号」'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.store.switchProfile(match.id, pin: _pin.text);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error
              .toString()
              .replaceFirst('Bad state: ', '')
              .replaceFirst('StateError: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UserEditor(store: widget.store),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('登录'))),
      body: ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final current = widget.store.profile.id;
          final admin = widget.store.profile.admin;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Text(
                tr('用账号登录'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                tr('账号存在这台设备上，不联网；换手机要先导出备份。'),
                style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              GroupCard(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _name,
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: tr('账号名'),
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _pin,
                          obscureText: true,
                          onSubmitted: (_) => _login(),
                          decoration: InputDecoration(
                            labelText: tr('密码'),
                            helperText: tr('没设密码的账号留空就行'),
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _error!,
                            style: TextStyle(fontSize: 12.5, color: colors.error),
                          ),
                        ],
                        const SizedBox(height: 14),
                        FilledButton(
                          onPressed: _busy ? null : _login,
                          child: Text(_busy ? tr('登录中…') : tr('登录')),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                tr('这台设备上的账号'),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              GroupCard(
                children: [
                  for (final profile in widget.store.profiles)
                    ProfileTile(
                      key: ValueKey('switch-${profile.id}'),
                      profile: profile,
                      subtitle: profile.admin
                          ? tr('主账号 · 全部功能')
                          : profileSummary(profile),
                      current: profile.id == current,
                      onTap: profile.id == current
                          ? null
                          : () => switchToProfile(context, widget.store, profile),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (admin)
                OutlinedButton.icon(
                  onPressed: _create,
                  icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                  label: Text(tr('新建账号')),
                )
              else
                Text(
                  tr('新建账号要用主账号登录后再开'),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
