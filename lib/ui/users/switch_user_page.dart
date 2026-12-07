import 'package:flutter/material.dart';

import '../../account_client.dart';
import '../../app_language.dart';
import '../../local_profiles.dart';
import '../../local_store.dart';
import '../widgets/group_card.dart';
import 'user_editor.dart';
import 'users_view.dart';

/// 登录页：上面是幻想乐园账号（云端），下面是这台设备上的本机账号。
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

  final _acct = TextEditingController();
  final _acctPass = TextEditingController();
  final _acctNick = TextEditingController();
  final _account = AccountClient();
  bool _accountBusy = false;
  String? _accountError;
  bool _syncBusy = false;
  String? _syncNote;

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    _acct.dispose();
    _acctPass.dispose();
    _acctNick.dispose();
    super.dispose();
  }

  // ---------- 幻想乐园账号 ----------

  Future<void> _accountLogin() async {
    final account = _acct.text.trim();
    if (account.isEmpty || _acctPass.text.isEmpty) {
      setState(() => _accountError = tr('账号和密码都要填'));
      return;
    }
    setState(() {
      _accountBusy = true;
      _accountError = null;
    });
    final result = await _account.login(account, _acctPass.text);
    await _applyAccount(result);
  }

  Future<void> _accountRegister() async {
    final account = _acct.text.trim();
    if (account.isEmpty || _acctPass.text.isEmpty) {
      setState(() => _accountError = tr('账号和密码都要填'));
      return;
    }
    if (account.indexOf('@') < 0) {
      setState(() => _accountError = tr('注册要填完整邮箱，比如 123456@qq.com'));
      return;
    }
    final nick = _acctNick.text.trim().isEmpty
        ? account.split('@').first
        : _acctNick.text.trim();
    setState(() {
      _accountBusy = true;
      _accountError = null;
    });
    final result = await _account.register(account, _acctPass.text, nick);
    await _applyAccount(result);
  }

  Future<void> _applyAccount(AccountResult result) async {
    if (!mounted) return;
    if (result.ok) {
      await widget.store.saveAccount(
        email: result.email,
        name: result.displayName,
        token: result.token,
      );
      if (!mounted) return;
      setState(() {
        _accountBusy = false;
        _accountError = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('已登录幻想乐园：{0}', [result.displayName]))),
      );
      await _resolveAfterLogin();
    } else {
      setState(() {
        _accountBusy = false;
        _accountError = result.error;
      });
    }
  }

  /// 登录后先看云端有没有记录，再决定谁覆盖谁，别默默覆盖。
  Future<void> _resolveAfterLogin() async {
    final token = widget.store.accountToken;
    setState(() => _accountBusy = true);
    final remote = await _account.downloadSync(token);
    if (!mounted) return;
    if (!remote.ok) {
      setState(() {
        _accountBusy = false;
        _syncNote = remote.error;
      });
      return;
    }
    if (remote.data == null) {
      final local = await widget.store.exportRecords();
      final uploaded = await _account.uploadSync(token, local);
      if (uploaded.ok) await widget.store.setAccountSyncReady(true);
      if (!mounted) return;
      setState(() {
        _accountBusy = false;
        _syncNote = uploaded.ok
            ? tr('云端还没有记录，已把这台设备的记录传上去')
            : uploaded.error;
      });
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('云端有记录')),
        content: Text(
          tr('这个账号之前同步过收藏、追剧和观看记录。要把云端的恢复下来，还是用这台设备的记录覆盖云端？'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'later'),
            child: Text(tr('稍后')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'upload'),
            child: Text(tr('用本机覆盖')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'restore'),
            child: Text(tr('恢复云端')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    var note = tr('先不同步；想同步点上面的按钮');
    if (choice == 'restore') {
      try {
        await widget.store.importRecords(remote.data!);
        await widget.store.setAccountSyncReady(true);
        note = tr('已恢复云端的记录');
      } catch (error) {
        note = tr('恢复失败：{0}', ['$error']);
      }
    } else if (choice == 'upload') {
      final local = await widget.store.exportRecords();
      final uploaded = await _account.uploadSync(token, local);
      if (uploaded.ok) await widget.store.setAccountSyncReady(true);
      note = uploaded.ok ? tr('已用本机记录覆盖云端') : uploaded.error;
    }
    if (!mounted) return;
    setState(() {
      _accountBusy = false;
      _syncNote = note;
    });
  }

  Future<void> _accountLogout() async {
    setState(() => _accountBusy = true);
    await _account.logout(widget.store.accountToken);
    await widget.store.clearAccount();
    if (!mounted) return;
    setState(() {
      _accountBusy = false;
      _accountError = null;
      _syncNote = null;
    });
  }

  Future<void> _uploadSync() async {
    setState(() {
      _syncBusy = true;
      _syncNote = null;
    });
    final data = await widget.store.exportRecords();
    final result = await _account.uploadSync(
      widget.store.accountToken,
      data,
    );
    if (result.ok) await widget.store.setAccountSyncReady(true);
    if (!mounted) return;
    setState(() {
      _syncBusy = false;
      _syncNote = result.ok ? tr('已上传到账号，换手机也能恢复') : result.error;
    });
  }

  Future<void> _restoreSync() async {
    setState(() {
      _syncBusy = true;
      _syncNote = null;
    });
    final result = await _account.downloadSync(widget.store.accountToken);
    if (!mounted) return;
    if (!result.ok) {
      setState(() {
        _syncBusy = false;
        _syncNote = result.error;
      });
      return;
    }
    final data = result.data;
    if (data == null) {
      setState(() {
        _syncBusy = false;
        _syncNote = tr('云端还没有记录，先在本机点「上传记录」');
      });
      return;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('从云端恢复？')),
        content: Text(
          tr('会用账号里的收藏、追剧和观看记录覆盖这台设备当前账号的记录，先上传一次备份更稳妥。'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('恢复')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (accepted != true) {
      setState(() => _syncBusy = false);
      return;
    }
    try {
      await widget.store.importRecords(data);
      await widget.store.setAccountSyncReady(true);
      if (!mounted) return;
      setState(() {
        _syncBusy = false;
        _syncNote = tr('已从云端恢复');
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _syncBusy = false;
        _syncNote = tr('恢复失败：{0}', ['$error']);
      });
    }
  }

  Widget _accountCard(ColorScheme colors) {
    if (widget.store.accountSignedIn) {
      final avatar = widget.store.accountName.isEmpty
          ? '?'
          : widget.store.accountName.substring(0, 1);
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: colors.primary,
                  child: Text(
                    avatar,
                    style: TextStyle(color: colors.onPrimary),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.store.accountName,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        widget.store.accountEmail,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton(
                  onPressed: _accountBusy ? null : _accountLogout,
                  child: Text(tr('退出登录')),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _syncBusy ? null : _uploadSync,
                    icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                    label: Text(tr('上传记录')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _syncBusy ? null : _restoreSync,
                    icon: const Icon(Icons.cloud_download_outlined, size: 18),
                    label: Text(tr('从云端恢复')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _syncNote ??
                  tr('收藏、追剧、观看记录、我的合集都会传给这个账号；换手机登录后「从云端恢复」就能接着看。'),
              style: TextStyle(
                fontSize: 12,
                color: _syncNote == null
                    ? colors.onSurfaceVariant
                    : colors.primary,
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _acct,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: tr('邮箱 / QQ号'),
              hintText: tr('123456@qq.com 或直接填 QQ 号'),
              isDense: true,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _acctPass,
            obscureText: true,
            onSubmitted: (_) => _accountLogin(),
            decoration: InputDecoration(
              labelText: tr('密码'),
              isDense: true,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _acctNick,
            decoration: InputDecoration(
              labelText: tr('昵称（注册时用，可不填）'),
              isDense: true,
              border: const OutlineInputBorder(),
            ),
          ),
          if (_accountError != null) ...[
            const SizedBox(height: 8),
            Text(
              _accountError!,
              style: TextStyle(fontSize: 12.5, color: colors.error),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _accountBusy ? null : _accountLogin,
                  child: Text(_accountBusy ? tr('稍等…') : tr('登录')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: _accountBusy ? null : _accountRegister,
                  child: Text(tr('注册新账号')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------- 本机账号 ----------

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
                tr('幻想乐园账号'),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                tr('用幻想乐园网站的账号，登录后在 f.huajijiang.app 上也认。'),
                style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              GroupCard(children: [_accountCard(colors)]),
              const SizedBox(height: 22),
              Text(
                tr('本机账号'),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                tr('本机账号只在这台设备上，不联网；换手机要先导出备份。'),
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
                          : () =>
                                switchToProfile(context, widget.store, profile),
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
