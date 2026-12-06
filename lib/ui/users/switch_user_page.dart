import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../local_store.dart';
import '../shell/app_shell.dart';
import '../widgets/group_card.dart';
import 'users_view.dart';

/// 干净的「切换用户」页：选人、输密码，不再把用户管理混进来。
class SwitchUserPage extends StatelessWidget {
  const SwitchUserPage({super.key, required this.store});
  final LocalStore store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('切换用户'))),
    body: ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final current = store.profile.id;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            GroupCard(
              children: [
                for (final profile in store.profiles)
                  ProfileTile(
                    key: ValueKey('switch-${profile.id}'),
                    profile: profile,
                    subtitle: profile.admin
                        ? tr('管理员 · 全部权限')
                        : profileSummary(profile),
                    current: profile.id == current,
                    onTap: profile.id == current
                        ? null
                        : () => switchToProfile(context, store, profile),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (store.profile.admin)
              GroupCard(
                children: [
                  SettingsTile(
                    title: tr('管理用户'),
                    subtitle: tr('添加、编辑或删除本机用户'),
                    icon: Icons.manage_accounts_outlined,
                    onTap: () => openPage<void>(
                      context,
                      (_) => Scaffold(
                        appBar: AppBar(title: Text(tr('用户'))),
                        body: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          children: [
                            UsersView(
                              store: store,
                              open: (title, body) => openPage<void>(
                                context,
                                (_) => Scaffold(
                                  appBar: AppBar(title: Text(title)),
                                  body: body(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    ),
  );
}
