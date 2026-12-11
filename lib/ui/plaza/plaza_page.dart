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
      _posts = [..._posts]..[index] = post.copyWith(likes: count, liked: liked);
    });
    final state = await DramaPlaza.toggleLike(post.id);
    if (!mounted || state == null) return;
    setState(() {
      _posts = [..._posts]
        ..[index] = post.copyWith(likes: state.likes, liked: state.liked);
    });
  }

  void _replace(PlazaPost post) {
    final index = _posts.indexWhere((p) => p.id == post.id);
    if (index < 0) return;
    setState(() {
      _posts = [..._posts]..[index] = post;
    });
  }

  Future<void> _openComments(PlazaPost post) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => _CommentsSheet(
        post: post,
        name: widget.store.profile.name.trim().isEmpty
            ? tr('黑白观众')
            : widget.store.profile.name.trim(),
        onCountChanged: (count) => _replace(post.copyWith(comments: count)),
      ),
    );
  }

  Future<void> _menu(PlazaPost post) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) {
        final colors = Theme.of(sheet).colorScheme;
        Widget item(String id, IconData icon, String label, {Color? color}) {
          return ListTile(
            leading: Icon(icon, color: color ?? colors.onSurface),
            title: Text(label, style: TextStyle(color: color)),
            onTap: () => Navigator.of(sheet).pop(id),
          );
        }

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (post.mine)
                item('delete', Icons.delete_outline_rounded, tr('删掉这条分享')),
              if (!post.mine) ...[
                item('hide', Icons.visibility_off_outlined, tr('不再看这条')),
                item('dislike', Icons.thumb_down_alt_outlined, tr('不喜欢这类')),
                item(
                  'report',
                  Icons.flag_outlined,
                  tr('举报这条'),
                  color: colors.error,
                ),
              ],
            ],
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'delete':
        await _remove(post);
      case 'hide':
        await _mark(post, hidden: true);
      case 'dislike':
        await _mark(post, hidden: false);
      case 'report':
        await _report(post);
    }
  }

  Future<void> _mark(PlazaPost post, {required bool hidden}) async {
    final error = hidden
        ? await DramaPlaza.setHidden(post.dramaId, true)
        : await DramaPlaza.setDisliked(post.dramaId, true);
    if (!mounted) return;
    if (error != null) {
      _toast(error);
      return;
    }
    setState(() => _posts = _posts.where((p) => p.id != post.id).toList());
    _toast(hidden ? tr('以后不再显示这条') : tr('少给你看这类'));
  }

  Future<void> _report(PlazaPost post) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('举报这条分享')),
        content: TextField(
          controller: controller,
          maxLines: 3,
          maxLength: 120,
          decoration: InputDecoration(
            hintText: tr('说说哪里不对（可不填）'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop<String>(),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(controller.text.trim()),
            child: Text(tr('提交')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || reason == null) return;
    final error = await DramaPlaza.report(post.dramaId, reason);
    if (!mounted) return;
    _toast(error ?? tr('收到了，我们会看'));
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
      _toast(error);
      return;
    }
    setState(() => _posts = _posts.where((p) => p.id != post.id).toList());
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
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
            Icon(
              Icons.cloud_off_rounded,
              size: 40,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              tr('连不上广场，过会儿再试'),
              style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            FilledButton.tonal(onPressed: _refresh, child: Text(tr('重试'))),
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
              Icon(
                Icons.groups_2_outlined,
                size: 44,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 14),
              Text(
                tr('广场还空着'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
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
            onComments: () => _openComments(post),
            onLongPress: () => _menu(post),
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
    required this.onComments,
    required this.onLongPress,
  });

  final PlazaPost post;
  final String when;
  final VoidCallback onTap;
  final VoidCallback onLike;
  final VoidCallback onComments;
  final VoidCallback onLongPress;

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
                        _MiniAvatar(name: post.name, avatar: post.avatar),
                        const SizedBox(width: 6),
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
                        const SizedBox(width: 4),
                        _ActionChip(
                          icon: Icons.chat_bubble_outline_rounded,
                          count: post.comments,
                          active: false,
                          onTap: onComments,
                        ),
                        const SizedBox(width: 2),
                        _ActionChip(
                          icon: post.liked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          count: post.likes,
                          active: post.liked,
                          onTap: onLike,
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

/// 名字首字小头像，没头像图时用它占位。
class _MiniAvatar extends StatelessWidget {
  const _MiniAvatar({required this.name, this.size = 20, this.avatar = ''});

  final String name;
  final double size;
  final String avatar;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final trimmed = name.trim();
    final initial = trimmed.isEmpty ? '?' : trimmed.substring(0, 1);
    final avatarPath = avatar.trim();
    if (avatarPath.isNotEmpty) {
      final url = avatarPath.startsWith('http')
          ? avatarPath
          : DramaPlaza.baseUrl + avatarPath;
      return ClipOval(
        child: Image.network(
          url,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _fallback(colors, initial, size),
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.primaryContainer,
      ),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: size * 0.52,
          fontWeight: FontWeight.w700,
          color: colors.onPrimaryContainer,
        ),
      ),
    );
  }

  Widget _fallback(ColorScheme colors, String initial, double size) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.primaryContainer,
      ),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: size * 0.52,
          fontWeight: FontWeight.w700,
          color: colors.onPrimaryContainer,
        ),
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.icon,
    required this.count,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final int count;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = active ? colors.primary : colors.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            if (count > 0) ...[
              const SizedBox(width: 3),
              Text(
                '$count',
                style: TextStyle(fontSize: 11.5, color: color),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 评论面板：列表 + 输入框；评论本身也能点赞、自己的能删。
class _CommentsSheet extends StatefulWidget {
  const _CommentsSheet({
    required this.post,
    required this.name,
    this.onCountChanged,
  });

  final PlazaPost post;
  final String name;
  final ValueChanged<int>? onCountChanged;

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<PlazaComment> _comments = const [];
  var _loading = true;
  var _failed = false;
  var _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await DramaPlaza.comments(widget.post.dramaId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = list == null;
      if (list != null) _comments = list;
    });
    if (list != null) _notifyCount();
  }

  void _notifyCount() {
    widget.onCountChanged?.call(_comments.length);
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final result = await DramaPlaza.postComment(
      dramaId: widget.post.dramaId,
      text: text,
      name: widget.name,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (result.error != null) {
      _toast(result.error!);
      return;
    }
    _input.clear();
    final comment = result.comment;
    if (comment != null) {
      setState(() => _comments = [..._comments, comment]);
      _notifyCount();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      });
    } else {
      await _load();
    }
  }

  Future<void> _toggleLike(PlazaComment comment) async {
    final index = _comments.indexWhere((c) => c.id == comment.id);
    if (index < 0) return;
    final liked = !comment.liked;
    setState(() {
      _comments = [..._comments]
        ..[index] = PlazaComment(
          id: comment.id,
          name: comment.name,
          text: comment.text,
          at: comment.at,
          mine: comment.mine,
          likes: (comment.likes + (liked ? 1 : -1)).clamp(0, 1 << 30).toInt(),
          liked: liked,
        );
    });
    final state = await DramaPlaza.toggleCommentLike(comment.id);
    if (!mounted || state == null) return;
    setState(() {
      _comments = [..._comments]
        ..[index] = PlazaComment(
          id: comment.id,
          name: comment.name,
          text: comment.text,
          at: comment.at,
          mine: comment.mine,
          likes: state.likes,
          liked: state.liked,
        );
    });
  }

  Future<void> _delete(PlazaComment comment) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('删掉这条评论？')),
        content: Text(comment.text),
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
    final error = await DramaPlaza.deleteComment(
      widget.post.dramaId,
      comment.id,
    );
    if (!mounted) return;
    if (error != null) {
      _toast(error);
      return;
    }
    setState(() {
      _comments = _comments.where((c) => c.id != comment.id).toList();
    });
    _notifyCount();
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String _when(int millis) {
    if (millis <= 0) return '';
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return tr('刚刚');
    if (diff.inHours < 1) return tr('{0} 分钟前', [diff.inMinutes]);
    if (diff.inDays < 1) return tr('{0} 小时前', [diff.inHours]);
    return tr('{0} 天前', [diff.inDays]);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .68,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('评论'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    widget.post.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: _list(colors)),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 300,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: tr('说点什么…'),
                        counterText: '',
                        isDense: true,
                        filled: true,
                        fillColor: colors.surfaceContainerHigh,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded, size: 20),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(ColorScheme colors) {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr('评论没加载出来'),
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            FilledButton.tonal(onPressed: _load, child: Text(tr('重试'))),
          ],
        ),
      );
    }
    if (_comments.isEmpty) {
      return Center(
        child: Text(
          tr('还没有评论，来说第一句'),
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      itemCount: _comments.length,
      itemBuilder: (context, index) {
        final comment = _comments[index];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _MiniAvatar(name: comment.name, size: 30, avatar: comment.avatar),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${comment.name.isEmpty ? tr('匿名') : comment.name} · ${_when(comment.at)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      comment.text,
                      style: const TextStyle(fontSize: 14, height: 1.4),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: () => _toggleLike(comment),
                borderRadius: BorderRadius.circular(999),
                onLongPress: comment.mine ? () => _delete(comment) : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Column(
                    children: [
                      Icon(
                        comment.liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 16,
                        color: comment.liked
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                      if (comment.likes > 0) ...[
                        const SizedBox(height: 2),
                        Text(
                          '${comment.likes}',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: comment.liked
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
        );
      },
    );
  }
}
