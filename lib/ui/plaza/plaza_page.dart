import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../drama_plaza.dart';
import '../../local_store.dart';
import '../../models.dart';
import '../detail/detail_page.dart';
import '../shell/app_shell.dart';
import '../widgets/page_header.dart';

/// 追剧广场：大家把自己在看的短剧、动漫分享出来。
class PlazaPage extends StatefulWidget {
  const PlazaPage({super.key, required this.store});

  final LocalStore store;

  @override
  State<PlazaPage> createState() => _PlazaPageState();
}

class _PlazaPageState extends State<PlazaPage> {
  List<PlazaPost> _posts = const [];
  var _loading = true;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final posts = await DramaPlaza.list(
      source: widget.store.healthMode ? 'hongguo' : null,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = posts == null;
      if (posts != null) _posts = posts;
    });
  }

  Future<void> _refresh() async {
    setState(() => _failed = false);
    await _load();
  }

  void _open(PlazaPost post) {
    final drama = Drama(
      id: post.dramaId,
      source: post.source,
      title: post.title,
      cover: post.cover,
    );
    openPage<void>(
      context,
      (_) => DetailPage(store: widget.store, drama: drama),
    );
  }

  Future<void> _like(PlazaPost post, int index) async {
    final liked = !post.liked;
    final count = (post.likes + (liked ? 1 : -1)).clamp(0, 1 << 30).toInt();
    setState(() {
      _posts = [..._posts]..[index] = PlazaPost(
        id: post.id,
        dramaId: post.dramaId,
        title: post.title,
        cover: post.cover,
        source: post.source,
        note: post.note,
        name: post.name,
        at: post.at,
        likes: count,
        liked: liked,
        mine: post.mine,
        shares: post.shares,
      );
    });
    final state = await DramaPlaza.toggleLike(post.id);
    if (!mounted || state == null) return;
    setState(() {
      _posts = [..._posts]..[index] = PlazaPost(
        id: post.id,
        dramaId: post.dramaId,
        title: post.title,
        cover: post.cover,
        source: post.source,
        note: post.note,
        name: post.name,
        at: post.at,
        likes: state.likes,
        liked: state.liked,
        mine: post.mine,
        shares: post.shares,
      );
    });
  }

  Future<void> _remove(PlazaPost post) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('删掉这条分享？')),
        content: Text(post.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(tr('再想想')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(tr('删掉')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final error = await DramaPlaza.remove(post.id);
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    setState(() => _posts = _posts.where((p) => p.id != post.id).toList());
  }

  String _when(int millis) {
    if (millis <= 0) return '';
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return tr('刚刚');
    if (diff.inHours < 1) return tr('{0} 分钟前', [diff.inMinutes]);
    if (diff.inDays < 1) return tr('{0} 小时前', [diff.inHours]);
    if (diff.inDays < 30) return tr('{0} 天前', [diff.inDays]);
    return '${time.year}-${time.month.toString().padLeft(2, '0')}-'
        '${time.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: tr('广场'),
              actions: [
                IconButton(
                  tooltip: tr('刷新'),
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            Expanded(child: _body(context)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 40, color: colors.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              tr('连不上广场，过会儿再试'),
              style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            FilledButton.tonal(
              onPressed: _refresh,
              child: Text(tr('重试')),
            ),
          ],
        ),
      );
    }
    if (_posts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.groups_2_outlined, size: 44, color: colors.onSurfaceVariant),
              const SizedBox(height: 14),
              Text(
                tr('广场还空着'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                tr('去某部剧的详情页，点「分享到广场」，这里就有东西了'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
        itemCount: _posts.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final post = _posts[index];
          return _PlazaCard(
            post: post,
            when: _when(post.at),
            onTap: () => _open(post),
            onLike: () => _like(post, index),
            onLongPress: post.mine ? () => _remove(post) : null,
          );
        },
      ),
    );
  }
}

class _PlazaCard extends StatelessWidget {
  const _PlazaCard({
    required this.post,
    required this.when,
    required this.onTap,
    required this.onLike,
    this.onLongPress,
  });

  final PlazaPost post;
  final String when;
  final VoidCallback onTap;
  final VoidCallback onLike;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _cover(context),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      post.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                    if (post.note.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        post.note,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            [
                              post.name.isEmpty ? tr('匿名') : post.name,
                              when,
                              if (post.shares > 1)
                                tr('被分享 {0} 次', [post.shares]),
                            ].where((s) => s.isNotEmpty).join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: onLike,
                          borderRadius: BorderRadius.circular(999),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  post.liked
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  size: 16,
                                  color: post.liked
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                ),
                                if (post.likes > 0) ...[
                                  const SizedBox(width: 4),
                                  Text(
                                    '${post.likes}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: post.liked
                                          ? colors.primary
                                          : colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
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

  Widget _cover(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: 62,
      height: 86,
      color: colors.surfaceContainerHighest,
      child: Icon(
        Icons.movie_outlined,
        size: 20,
        color: colors.onSurfaceVariant,
      ),
    );
    if (post.cover.isEmpty) return placeholder;
    return Image.network(
      post.cover,
      width: 62,
      height: 86,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : placeholder,
    );
  }
}
