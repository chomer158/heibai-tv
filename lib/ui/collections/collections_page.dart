import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../collections.dart';
import '../../local_store.dart';
import '../../models.dart';
import '../detail/detail_page.dart';
import '../shell/app_shell.dart';
import '../widgets/cover_image.dart';
import '../widgets/drama_tile.dart';
import '../widgets/focus_ring.dart';

const _gridPadding = EdgeInsets.fromLTRB(16, 8, 16, 28);
const _gridSpacing = 14.0;

/// 「我的合集」入口页：自建剧集分组，像鹿谷的专辑。
class CollectionsPage extends StatefulWidget {
  const CollectionsPage({super.key, required this.store});

  final LocalStore store;

  @override
  State<CollectionsPage> createState() => _CollectionsPageState();
}

class _CollectionsPageState extends State<CollectionsPage> {
  late final CollectionsController _controller = CollectionsController(
    widget.store.profile.id,
  );

  @override
  void initState() {
    super.initState();
    _controller.load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = await _promptName(context, tr('新建合集'));
    if (name == null || name.isEmpty) return;
    await _controller.create(name);
  }

  void _open(DramaCollection collection) => openPage<void>(
    context,
    (_) => CollectionDetailPage(
      store: widget.store,
      collectionId: collection.id,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('我的合集')),
      actions: [
        IconButton(
          tooltip: tr('新建合集'),
          onPressed: _create,
          icon: const Icon(Icons.add_rounded),
        ),
        const SizedBox(width: 4),
      ],
    ),
    body: AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        if (!_controller.loaded) {
          return const Center(
            child: SizedBox.square(
              dimension: 26,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          );
        }
        if (_controller.isEmpty) {
          return _EmptyCollections(onCreate: _create);
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 900
                ? 4
                : constraints.maxWidth >= 620
                ? 3
                : 2;
            return GridView.builder(
              padding: _gridPadding,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: _gridSpacing,
                mainAxisSpacing: _gridSpacing,
                childAspectRatio: 0.86,
              ),
              itemCount: _controller.items.length,
              itemBuilder: (context, index) {
                final collection = _controller.items[index];
                return _CollectionCard(
                  collection: collection,
                  onTap: () => _open(collection),
                  onMenu: () => _showCollectionMenu(collection),
                );
              },
            );
          },
        );
      },
    ),
  );

  Future<void> _showCollectionMenu(DramaCollection collection) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(tr('重命名')),
              onTap: () => Navigator.pop(sheetContext, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: Text(tr('删除合集')),
              onTap: () => Navigator.pop(sheetContext, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'rename') {
      final name = await _promptName(context, tr('重命名合集'), initial: collection.name);
      if (name == null || name.isEmpty) return;
      await _controller.rename(collection.id, name);
    } else if (action == 'delete') {
      final confirmed = await _confirm(
        context,
        tr('删除「{0}」？', [collection.name]),
        tr('合集里的剧不会被删，只是这个分组没了。'),
      );
      if (confirmed) await _controller.remove(collection.id);
    }
  }
}

class CollectionDetailPage extends StatefulWidget {
  const CollectionDetailPage({
    super.key,
    required this.store,
    required this.collectionId,
  });

  final LocalStore store;
  final String collectionId;

  @override
  State<CollectionDetailPage> createState() => _CollectionDetailPageState();
}

class _CollectionDetailPageState extends State<CollectionDetailPage> {
  late final CollectionsController _controller = CollectionsController(
    widget.store.profile.id,
  );

  @override
  void initState() {
    super.initState();
    _controller.load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) {
      final collection = _controller.byId(widget.collectionId);
      final dramas = collection?.dramas ?? const <Drama>[];
      return Scaffold(
        appBar: AppBar(
          title: Text(collection?.name ?? tr('合集')),
          actions: [
            if (collection != null)
              IconButton(
                tooltip: tr('重命名'),
                onPressed: () async {
                  final name = await _promptName(
                    context,
                    tr('重命名合集'),
                    initial: collection.name,
                  );
                  if (name == null || name.isEmpty) return;
                  await _controller.rename(collection.id, name);
                },
                icon: const Icon(Icons.edit_outlined),
              ),
          ],
        ),
        body: !_controller.loaded
            ? const Center(
                child: SizedBox.square(
                  dimension: 26,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              )
            : dramas.isEmpty
            ? _EmptyCollectionDetail()
            : LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 1100
                      ? 6
                      : constraints.maxWidth >= 820
                      ? 5
                      : constraints.maxWidth >= 560
                      ? 4
                      : 3;
                  return GridView.builder(
                    padding: _gridPadding,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: _gridSpacing,
                      mainAxisSpacing: _gridSpacing,
                      childAspectRatio: 0.56,
                    ),
                    itemCount: dramas.length,
                    itemBuilder: (context, index) {
                      final drama = dramas[index];
                      return DramaTile(
                        drama: drama,
                        onTap: () => openPage<void>(
                          context,
                          (_) => DetailPage(
                            store: widget.store,
                            drama: drama,
                          ),
                        ),
                        onMore: () => _removeDrama(collection!.id, drama),
                      );
                    },
                  );
                },
              ),
      );
    },
  );

  Future<void> _removeDrama(String collectionId, Drama drama) async {
    final confirmed = await _confirm(
      context,
      tr('从合集里移除「{0}」？', [drama.title]),
      null,
    );
    if (confirmed) await _controller.removeDrama(collectionId, drama.id);
  }
}

/// 详情页「加入合集」弹窗：勾选要放进去的合集，也可以直接新建。
Future<void> showAddToCollection(
  BuildContext context,
  LocalStore store,
  Drama drama,
) async {
  final controller = CollectionsController(store.profile.id);
  await controller.load();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AnimatedBuilder(
      animation: controller,
      builder: (context, _) => AlertDialog(
        title: Text(tr('加入合集')),
        content: SizedBox(
          width: 380,
          child: controller.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    tr('还没有合集，先建一个吧。'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final collection in controller.items)
                        ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          leading: Icon(
                            collection.contains(drama.id)
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            color: collection.contains(drama.id)
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.outline,
                          ),
                          title: Text(collection.name),
                          subtitle: Text(tr('{0} 部', [collection.count])),
                          onTap: () => controller.toggle(collection.id, drama),
                        ),
                    ],
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final name = await _promptName(context, tr('新建合集'));
              if (name == null || name.isEmpty) return;
              final collection = await controller.create(name);
              await controller.toggle(collection.id, drama);
            },
            child: Text(tr('新建合集')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('完成')),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
}

Future<String?> _promptName(
  BuildContext context,
  String title, {
  String initial = '',
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: 24,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(hintText: tr('给合集起个名字')),
        onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
          child: Text(tr('确定')),
        ),
      ],
    ),
  ).whenComplete(controller.dispose);
}

Future<bool> _confirm(BuildContext context, String title, String? message) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(tr('取消')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(tr('确定')),
        ),
      ],
    ),
  );
  return result == true;
}

class _EmptyCollections extends StatelessWidget {
  const _EmptyCollections({required this.onCreate});
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.collections_bookmark_outlined,
            size: 56,
            color: colors.outline,
          ),
          const SizedBox(height: 14),
          Text(
            tr('还没有合集'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            tr('把喜欢的剧收进自己的合集，像专辑一样。'),
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: onCreate,
            icon: const Icon(Icons.add_rounded),
            label: Text(tr('新建合集')),
          ),
        ],
      ),
    );
  }
}

class _EmptyCollectionDetail extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.movie_filter_outlined, size: 52, color: colors.outline),
          const SizedBox(height: 12),
          Text(
            tr('合集里还没有剧'),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            tr('在剧集详情页点「加入合集」'),
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _CollectionCard extends StatelessWidget {
  const _CollectionCard({
    required this.collection,
    required this.onTap,
    required this.onMenu,
  });
  final DramaCollection collection;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FocusRing(
      radius: 18,
      child: Material(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onMenu,
          onSecondaryTap: onMenu,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _CoverMosaic(dramas: collection.dramas)),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            collection.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            tr('{0} 部', [collection.count]),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: tr('更多'),
                      visualDensity: VisualDensity.compact,
                      onPressed: onMenu,
                      icon: Icon(
                        Icons.more_horiz_rounded,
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
    );
  }
}

class _CoverMosaic extends StatelessWidget {
  const _CoverMosaic({required this.dramas});
  final List<Drama> dramas;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (dramas.isEmpty) {
      return Container(
        color: colors.surfaceContainerHighest,
        child: Icon(
          Icons.collections_bookmark_outlined,
          size: 34,
          color: colors.outline,
        ),
      );
    }
    final covers = dramas.take(4).toList();
    if (covers.length == 1) {
      return DramaCover(drama: covers.first, radius: 0, details: false);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = covers.length <= 2 ? 1 : 2;
        final rows = covers.length <= 2 ? covers.length : 2;
        return GridView.count(
          crossAxisCount: columns,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final drama in covers)
              DramaCover(drama: drama, radius: 0, details: false),
            for (var i = covers.length; i < columns * rows; i++)
              Container(color: colors.surfaceContainerHighest),
          ],
        );
      },
    );
  }
}
