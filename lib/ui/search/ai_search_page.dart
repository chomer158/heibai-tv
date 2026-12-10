import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ai_query.dart';
import '../../app_language.dart';
import '../../local_store.dart';
import '../../models.dart';
import '../app_scope.dart';
import '../detail/detail_page.dart';
import '../shell/app_shell.dart';
import '../widgets/drama_grid.dart';
import '../widgets/drama_tile.dart';
import '../widgets/page_header.dart';
import '../widgets/status_view.dart';

/// AI 搜索：一句话说想看什么，拆成条件后跨站源找。
///
/// 「AI」这层现在是本地规则（题材/状态/年份/排序 + 书名号），
/// 不依赖外部模型，断网也能用；认不出来的话原文兜底搜。
class AiSearchPage extends StatefulWidget {
  const AiSearchPage({super.key, required this.store});
  final LocalStore store;

  @override
  State<AiSearchPage> createState() => _AiSearchPageState();
}

class _AiSearchPageState extends State<AiSearchPage> {
  final _controller = TextEditingController();
  AiQuery? _query;
  List<Drama> _results = const [];
  bool _loading = false;
  bool _searched = false;
  String _error = '';

  static const _examples = <String>[
    '最近完结的甜宠短剧',
    '重生复仇大女主',
    '类似《赘婿》的逆袭爽剧',
    '2025 年古装权谋',
  ];

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _fill(String text) {
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
    unawaited(_search());
  }

  List<SourceSite> _pickSources() {
    final all = widget.store.sources.where((site) => site.available).toList();
    final current = widget.store.source;
    final ordered = <SourceSite>[
      ...all.where((site) => site.id == current),
      ...all.where((site) => site.id != current),
    ];
    return ordered.take(4).toList();
  }

  String _titleKey(String title) => title
      .replaceAll(RegExp(r'[\s《》【】\[\]（）()·:：!！?？,，.。]'), '')
      .toLowerCase();

  double _score(Drama drama, AiQuery query) {
    var score = 0.0;
    final haystack =
        '${drama.title} ${drama.description} '
        '${drama.category} ${drama.tags.join(' ')}';
    for (final keyword in query.keywords) {
      if (drama.title.contains(keyword)) score += 4;
      if (haystack.contains(keyword)) score += 1.5;
    }
    for (final genre in query.genres) {
      if (haystack.contains(genre)) score += 3;
    }
    if (query.year > 0 && drama.onlineDate.contains('${query.year}')) {
      score += 1.5;
    }
    if (query.status == '完结' &&
        const {'finished', 'completed'}.contains(drama.releaseStatus)) {
      score += 1;
    }
    if (drama.episodes > 0) score += math.min(drama.episodes, 120) / 240;
    return score;
  }

  bool _passesFilter(Drama drama, AiQuery query) {
    if (query.status == '完结' &&
        drama.releaseStatus.isNotEmpty &&
        !const {'finished', 'completed'}.contains(drama.releaseStatus)) {
      return false;
    }
    if (query.status == '更新中' &&
        const {'finished', 'completed'}.contains(drama.releaseStatus)) {
      return false;
    }
    if (query.year > 0 &&
        drama.onlineDate.isNotEmpty &&
        !drama.onlineDate.contains('${query.year}')) {
      return false;
    }
    return true;
  }

  Future<void> _search() async {
    final query = parseAiQuery(_controller.text);
    if (query.raw.isEmpty || _loading) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _query = query;
      _loading = true;
      _searched = false;
      _error = '';
      _results = const [];
    });
    final repository = AppScope.of(context).repository;
    final sources = _pickSources();
    final terms = query.searchTerms;
    final found = <String, Drama>{};
    var reachable = 0;
    await Future.wait([
      for (final source in sources)
        () async {
          for (final term in terms.take(3)) {
            try {
              final page = await repository.catalog(source.id, query: term);
              reachable++;
              if (page.items.isEmpty) continue;
              for (final drama in page.items) {
                final key = _titleKey(drama.title);
                if (key.isNotEmpty) found.putIfAbsent(key, () => drama);
              }
              return;
            } catch (_) {}
          }
        }(),
    ]);
    if (!mounted) return;
    var results = found.values.where((d) => _passesFilter(d, query)).toList();
    results.sort((a, b) => _score(b, query).compareTo(_score(a, query)));
    setState(() {
      _loading = false;
      _searched = true;
      _results = results.take(60).toList();
      _error = found.isEmpty && sources.isNotEmpty && reachable == 0
          ? tr('几个站源都没连上，过会儿再试')
          : '';
    });
  }

  void _open(Drama drama) => openPage<void>(
    context,
    (_) => DetailPage(store: widget.store, drama: drama),
  );

  @override
  Widget build(BuildContext context) {
    final television = AppScope.of(context).television;
    final body = SafeArea(
      top: !television,
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                television ? televisionInset : 16,
                television ? 20 : 12,
                television ? televisionInset : 16,
                4,
              ),
              child: television
                  ? PageHeader(title: tr('AI 搜索'), actions: const [])
                  : const SizedBox.shrink(),
            ),
          ),
          SliverToBoxAdapter(child: _input(context)),
          if (_query != null && !_loading)
            SliverToBoxAdapter(child: _parsed(context, _query!)),
          ..._content(context),
        ],
      ),
    );
    if (television) {
      return Scaffold(body: body);
    }
    return Scaffold(
      appBar: AppBar(title: Text(tr('AI 搜索')), titleSpacing: 0),
      body: body,
    );
  }

  List<Widget> _content(BuildContext context) {
    if (_loading) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: StatusView.loading(title: tr('正在跨站源找')),
        ),
      ];
    }
    if (_error.isNotEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: StatusView(
            title: tr('没连上'),
            message: _error,
            icon: Icons.cloud_off_rounded,
            action: tr('重试'),
            onAction: () => unawaited(_search()),
          ),
        ),
      ];
    }
    if (!_searched) {
      return [SliverToBoxAdapter(child: _intro(context))];
    }
    if (_results.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: StatusView(
            title: tr('没找到合适的'),
            message: tr('换个说法试试，比如只说题材，或者去掉年份和「完结」。'),
            icon: Icons.travel_explore_rounded,
          ),
        ),
      ];
    }
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Text(
            tr('找到 {0} 部 · 按相关度排', [_results.length]),
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          AppScope.of(context).television ? televisionInset : 16,
          0,
          AppScope.of(context).television ? televisionInset : 16,
          24,
        ),
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.crossAxisExtent;
            return SliverGrid(
              gridDelegate: dramaGridDelegate(context, width),
              delegate: SliverChildBuilderDelegate((context, index) {
                final drama = _results[index];
                final source = SourceSite.byId(drama.source).name;
                return DramaTile(
                  drama: drama,
                  subtitle: drama.episodes > 0
                      ? '$source · ${tr('{0} 集', [drama.episodes])}'
                      : source,
                  onTap: () => _open(drama),
                );
              }, childCount: _results.length),
            );
          },
        ),
      ),
    ];
  }

  Widget _input(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final television = AppScope.of(context).television;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        television ? televisionInset : 16,
        0,
        television ? televisionInset : 16,
        8,
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => unawaited(_search()),
              decoration: InputDecoration(
                hintText: tr('用一句话说你想看什么'),
                isDense: true,
                filled: true,
                fillColor: colors.surfaceContainerHigh,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                prefixIcon: const Icon(Icons.auto_awesome_rounded, size: 20),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(color: colors.primary, width: 2),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _loading || _controller.text.trim().isEmpty
                ? null
                : () => unawaited(_search()),
            style: FilledButton.styleFrom(
              minimumSize: const Size(64, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(tr('找')),
          ),
        ],
      ),
    );
  }

  Widget _parsed(BuildContext context, AiQuery query) {
    if (query.chips.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final chip in query.chips)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                chip,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: colors.primary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _intro(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('一句话，帮你拆成题材、状态和关键词，再去几个站源一起找。'),
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final example in _examples)
                ActionChip(
                  avatar: const Icon(Icons.auto_awesome_rounded, size: 16),
                  label: Text(example),
                  onPressed: () => _fill(example),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            tr(
              '能认的：题材（甜宠、重生、复仇、系统…）、完结/更新中、年份、'
              '「类似《某某》」、高分/热门/最新。',
            ),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
