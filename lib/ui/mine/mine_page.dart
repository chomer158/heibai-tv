import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_language.dart';
import '../../download_converter.dart';
import '../../merge_queue.dart';
import '../../download_overview.dart';
import '../../local_store.dart';
import '../../models.dart';
import '../app_scope.dart';
import '../collections/collections_page.dart';
import '../detail/detail_page.dart';
import '../downloads/downloads_page.dart';
import '../history/history_page.dart';
import '../modules/modules_page.dart';
import '../settings/settings_page.dart';
import '../settings/source_account_view.dart';
import '../shell/app_shell.dart';
import '../users/profile_editor.dart';
import '../widgets/drama_tile.dart';
import '../widgets/focus_ring.dart';
import '../widgets/group_card.dart';
import '../widgets/page_header.dart';

class MinePage extends StatelessWidget {
  const MinePage({
    super.key,
    required this.store,
    required this.downloads,
    required this.converter,
    required this.merges,
    required this.entryFocus,
    required this.onExitUp,
  });
  final LocalStore store;
  final DownloadOverview downloads;
  final DownloadConverter converter;
  final MergeQueue merges;
  final FocusNode entryFocus;
  final VoidCallback onExitUp;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: store,
        builder: (context, _) => switch (AppScope.formFactorOf(context)) {
          FormFactor.phone => _phone(context),
          FormFactor.pad || FormFactor.window => _wide(context),
          FormFactor.television => _television(context),
        },
      ),
    ),
  );

  void _openHistory(BuildContext context) =>
      openPage<void>(context, (_) => HistoryPage(store: store));

  void _openCollections(BuildContext context) =>
      openPage<void>(context, (_) => CollectionsPage(store: store));

  void _openDownloads(BuildContext context) => openPage<void>(
    context,
    (_) => DownloadsPage(
      store: store,
      downloads: downloads,
      converter: converter,
      merges: merges,
    ),
  );

  void _openSettings(BuildContext context) =>
      openPage<void>(context, (_) => SettingsPage(store: store));

  void _openModules(BuildContext context) =>
      openPage<void>(context, (_) => ModulesPage(store: store));

  Widget _entries(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      if (store.canDownload)
        _Entry(
          icon: Icons.download_rounded,
          title: tr('我的下载'),
          onTap: () => _openDownloads(context),
        ),
      _Entry(
        icon: Icons.history_rounded,
        title: tr('观看历史'),
        onTap: () => _openHistory(context),
      ),
      _Entry(
        icon: Icons.collections_bookmark_outlined,
        title: tr('我的合集'),
        onTap: () => _openCollections(context),
      ),
      if (store.profile.admin)
        _Entry(
          icon: Icons.extension_outlined,
          title: tr('站源与模块'),
          onTap: () => _openModules(context),
        ),
      _Entry(
        icon: Icons.settings_outlined,
        title: tr('设置'),
        onTap: () => _openSettings(context),
      ),
    ],
  );

  Widget _poster(
    BuildContext context,
    WatchEntry entry,
    double width, {
    FocusNode? focusNode,
  }) {
    final drama = entry.drama;
    final total = drama.episodes;
    return ProgressPoster(
      drama: drama,
      width: width,
      focusNode: focusNode,
      progress: total > 0 ? entry.episode / total : 0,
      caption: total > 0 && entry.episode >= total && entry.finished
          ? tr('已看完')
          : tr('看到第 {0} 集', [entry.episode]),
      tag: SourceSite.byId(drama.source).name,
      onTap: () => openPage<void>(
        context,
        (_) => DetailPage(store: store, drama: drama),
      ),
    );
  }

  Widget _recent(BuildContext context, {required int limit}) {
    const width = 100.0;
    final history = store.history.take(limit).toList();
    if (history.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: _EmptyHistory(height: 150),
      );
    }
    return SizedBox(
      height: ProgressPoster.extentFor(context, width),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: history.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) =>
            _poster(context, history[index], width),
      ),
    );
  }

  Widget _phone(BuildContext context) => ListView(
    padding: const EdgeInsets.only(bottom: 24),
    children: [
      PageHeader(title: tr('我的')),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _ProfileHeader(store: store, downloads: downloads),
      ),
      SectionHeader(
        title: tr('最近在看'),
        action: tr('全部'),
        onAction: () => _openHistory(context),
      ),
      const SizedBox(height: 6),
      _recent(context, limit: 12),
      const SizedBox(height: 18),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _Heatmap(history: store.history),
      ),
      const SizedBox(height: 18),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _AccountsCard(store: store),
      ),
      const SizedBox(height: 18),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _entries(context),
      ),
    ],
  );

  Widget _wide(BuildContext context) {
    final desktop = AppScope.formFactorOf(context) == FormFactor.window;
    final side = desktop ? 360.0 : 340.0;
    final gap = desktop ? 32.0 : 28.0;
    const sectionPadding = EdgeInsets.fromLTRB(4, 12, 0, 0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - 48;
        final split = width >= side + gap + 400;
        final summary = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ProfileHeader(store: store, downloads: downloads),
            const SizedBox(height: 16),
            _AccountsCard(store: store),
            const SizedBox(height: 16),
            _entries(context),
          ],
        );
        final recent = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              title: tr('最近在看'),
              action: tr('全部'),
              onAction: () => _openHistory(context),
              padding: split ? const EdgeInsets.only(left: 4) : sectionPadding,
            ),
            const SizedBox(height: 10),
            _historyGrid(
              context,
              split ? width - side - gap : width,
              desktop: desktop,
            ),
            const SizedBox(height: 18),
            _Heatmap(history: store.history),
          ],
        );
        return ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            PageHeader(title: tr('我的')),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: split
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: gap,
                      children: [
                        SizedBox(width: side, child: summary),
                        Expanded(child: recent),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [summary, recent],
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _television(BuildContext context) {
    const columns = 7;
    const gap = 20.0;
    const padding = EdgeInsets.fromLTRB(
      televisionInset,
      14,
      televisionInset,
      27,
    );
    final history = store.history;
    final recent = history.take(columns - 1).toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final tile =
            (constraints.maxWidth - padding.horizontal - gap * (columns - 1)) /
            columns;
        final page = SingleChildScrollView(
          padding: padding,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight - padding.vertical,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              spacing: 22,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 14,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        tr('最近在看'),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (recent.isEmpty)
                      const _EmptyHistory(height: 200)
                    else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: gap,
                        children: [
                          for (final (index, entry) in recent.indexed)
                            _poster(
                              context,
                              entry,
                              tile,
                              focusNode: index == 0 ? entryFocus : null,
                            ),
                          SizedBox(
                            width: tile,
                            child: _AllHistoryTile(
                              count: history.length,
                              onTap: () => _openHistory(context),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                Row(
                  spacing: 20,
                  children: [
                    Expanded(
                      child: _TelevisionEntry(
                        icon: Icons.person_rounded,
                        primary: true,
                        focusNode: recent.isEmpty ? entryFocus : null,
                        title: store.profile.name,
                        subtitle: tr('切换用户'),
                        onTap: () => openUsers(context, store),
                      ),
                    ),
                    Expanded(
                      child: _TelevisionEntry(
                        icon: Icons.settings_outlined,
                        title: tr('设置'),
                        subtitle: tr('外观、播放、站源与网络'),
                        onTap: () => _openSettings(context),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
        return Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: (_, event) {
            if (event is KeyUpEvent ||
                event.logicalKey != LogicalKeyboardKey.arrowUp) {
              return KeyEventResult.ignored;
            }
            final moved = FocusManager.instance.primaryFocus?.focusInDirection(
              TraversalDirection.up,
            );
            if (moved != true) onExitUp();
            return KeyEventResult.handled;
          },
          child: page,
        );
      },
    );
  }

  Widget _historyGrid(
    BuildContext context,
    double width, {
    required bool desktop,
  }) {
    final minimum = desktop ? 140.0 : 120.0;
    final columnGap = desktop ? 18.0 : 16.0;
    final rowGap = desktop ? 22.0 : 20.0;
    final columns = ((width + columnGap) / (minimum + columnGap)).floor().clamp(
      1,
      99,
    );
    final tile = (width - columnGap * (columns - 1)) / columns;
    final history = store.history.take(columns * 2).toList();
    if (history.isEmpty) return const _EmptyHistory(height: 240);
    return Column(
      spacing: rowGap,
      children: [
        for (var start = 0; start < history.length; start += columns)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: columnGap,
            children: [
              for (var index = start; index < start + columns; index++)
                Expanded(
                  child: index < history.length
                      ? _poster(context, history[index], tile)
                      : const SizedBox.shrink(),
                ),
            ],
          ),
      ],
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.store, required this.downloads});
  final LocalStore store;
  final DownloadOverview downloads;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final profile = store.profile;
    final name = profile.name.trim();
    final displayName = name.isEmpty ? tr('黑白观众') : name;
    final bio = profile.bio.trim().isEmpty
        ? tr('看过 {0} 部，追着 {1} 部', [
            store.history.length,
            store.favorites.length,
          ])
        : profile.bio.trim();
    final watched = store.history.length;
    final following = store.favorites.length;
    final finished = store.history.where((entry) => entry.finished).length;
    return FocusRing(
      radius: 26,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(26),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                colors.primary.withValues(alpha: 0.28),
                colors.surfaceContainer,
              ],
            ),
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                right: -34,
                top: -34,
                child: Container(
                  width: 140,
                  height: 140,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.primary.withValues(alpha: 0.10),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Avatar(name: displayName, seed: profile.id),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 3,
                            children: [
                              Text(
                                displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                bio,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.35,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (profile.admin)
                          FocusRing(
                            radius: 20,
                            child: IconButton(
                              tooltip: tr('编辑资料'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => openPage<void>(
                                context,
                                (_) => ProfileEditor(store: store),
                              ),
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 19,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        _Stat(value: '$watched', label: tr('看过')),
                        _Stat(value: '$following', label: tr('追剧')),
                        _Stat(value: '${downloads.completed}', label: tr('下载')),
                        _Stat(value: '$finished', label: tr('看完')),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.name,
    required this.seed,
    this.size = 62,
  });
  final String name;
  final String seed;
  final double size;

  List<Color> _colors(ColorScheme colors) {
    final index = seed.codeUnits.fold<int>(0, (sum, unit) => sum + unit) % 4;
    final pairs = [
      [colors.primary, colors.tertiary],
      [colors.tertiary, colors.secondary],
      [colors.secondary, colors.primary],
      [colors.primary, colors.secondary],
    ];
    return pairs[index];
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final initial = name.isEmpty
        ? '黑'
        : String.fromCharCode(name.runes.first);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _colors(colors),
        ),
        boxShadow: [
          BoxShadow(
            color: colors.primary.withValues(alpha: 0.22),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: size * 0.4,
          fontWeight: FontWeight.w800,
          color: colors.onPrimary,
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _Heatmap extends StatelessWidget {
  const _Heatmap({required this.history});
  final List<WatchEntry> history;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final counts = <DateTime, int>{};
    for (final entry in history) {
      final time = entry.updatedAt.toLocal();
      final day = DateTime(time.year, time.month, time.day);
      counts[day] = (counts[day] ?? 0) + 1;
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = today.subtract(
      Duration(days: today.weekday % 7 + 7 * 11),
    );
    final activeDays = counts.keys
        .where((day) => !day.isBefore(start))
        .length;
    Color colorOf(int value) => value <= 0
        ? colors.surfaceContainerHighest
        : value == 1
        ? colors.primary.withValues(alpha: 0.35)
        : value <= 3
        ? colors.primary.withValues(alpha: 0.62)
        : colors.primary;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                tr('观看活跃度'),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                tr('最近 12 周'),
                style: TextStyle(
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 3.0;
              final width = constraints.maxWidth.clamp(0.0, 420.0);
              final cell = ((width - gap * 11) / 12).clamp(10.0, 28.0);
              return Row(
                children: [
                  for (var week = 0; week < 12; week++)
                    Padding(
                      padding: EdgeInsets.only(right: week == 11 ? 0 : gap),
                      child: Column(
                        children: [
                          for (var day = 0; day < 7; day++)
                            Padding(
                              padding: EdgeInsets.only(
                                bottom: day == 6 ? 0 : gap,
                              ),
                              child: Container(
                                width: cell,
                                height: cell,
                                decoration: BoxDecoration(
                                  color: colorOf(
                                    counts[start.add(
                                          Duration(days: week * 7 + day),
                                        )] ??
                                        0,
                                  ),
                                  borderRadius: BorderRadius.circular(2.5),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          Text(
            activeDays == 0
                ? tr('这 12 周还没有观看记录')
                : tr('这 12 周有 {0} 天在看，按每部剧最后的追剧进度统计', [activeDays]),
            style: TextStyle(
              fontSize: 11.5,
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountsCard extends StatelessWidget {
  const _AccountsCard({required this.store});
  final LocalStore store;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final profile = store.profile;
    final name = profile.name.trim().isEmpty
        ? tr('黑白观众')
        : profile.name.trim();
    final accountSites = [
      for (final site in SourceSite.values)
        if (site.account && store.allowsSource(site.id)) site,
    ];
    return GroupCard(
      children: [
        TileFocus(
          builder: (focusNode) => ListTile(
            focusNode: focusNode,
            minTileHeight: 68,
            contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
            leading: _Avatar(name: name, seed: profile.id, size: 40),
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              tr('本机用户'),
            ),
            trailing: FocusRing(
              radius: 20,
              child: TextButton(
                onPressed: () => openUsers(context, store),
                child: Text(tr('切换')),
              ),
            ),
          ),
        ),
        if (accountSites.isNotEmpty) ...[
          for (final site in accountSites)
            TileFocus(
              builder: (focusNode) => ListTile(
                focusNode: focusNode,
                minTileHeight: 64,
                contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
                leading: Icon(
                  Icons.account_circle_outlined,
                  color: colors.onSurfaceVariant,
                ),
                title: Text(site.name),
                subtitle: Text(tr('登录后可同步追剧、解锁画质')),
                trailing: SourceAccountButton(
                  source: site.id,
                  sourceName: site.name,
                  admin: profile.admin,
                ),
              ),
            ),
        ] else
          ListTile(
            minTileHeight: 64,
            contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            leading: Icon(
              Icons.account_circle_outlined,
              color: colors.onSurfaceVariant,
            ),
            title: Text(tr('站源账号')),
            subtitle: Text(tr('安装支持账号的站源后，可以在这里登录')),
          ),
      ],
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.icon, required this.title, required this.onTap});
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FocusRing(
      radius: 20,
      child: Material(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 60,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                spacing: 14,
                children: [
                  Icon(icon, size: 22, color: colors.onSurfaceVariant),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AllHistoryTile extends StatelessWidget {
  const _AllHistoryTile({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FocusRing(
      radius: 12,
      child: Material(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: AspectRatio(
            aspectRatio: 2 / 3,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: colors.secondaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    color: colors.onSecondaryContainer,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  tr('全部'),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  tr('{0} 部', [count]),
                  style: TextStyle(
                    fontSize: 13,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TelevisionEntry extends StatelessWidget {
  const _TelevisionEntry({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.primary = false,
    this.focusNode,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool primary;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FocusRing(
      radius: 20,
      scale: 1,
      child: Material(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          focusNode: focusNode,
          focusColor: Colors.transparent,
          onTap: onTap,
          child: SizedBox(
            height: 84,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                spacing: 16,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: primary
                          ? colors.primaryContainer
                          : colors.secondaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      icon,
                      size: primary ? 26 : 24,
                      color: primary
                          ? colors.onPrimaryContainer
                          : colors.onSecondaryContainer,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 2,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory({required this.height});
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 8,
        children: [
          Icon(Icons.history_rounded, size: 32, color: colors.onSurfaceVariant),
          Text(
            tr('还没有观看记录'),
            style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
