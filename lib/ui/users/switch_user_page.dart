import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../local_store.dart';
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
                        ? tr('主账号 · 全部功能')
                        : profileSummary(profile),
                    current: profile.id == current,
                    onTap: profile.id == current
                        ? null
                        : () => switchToProfile(context, store, profile),
                  ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
