import 'package:flutter/material.dart';

import '../../age_filters.dart';

/// 「年份 · 季度」时间目录的选择面板。
///
/// 只挑年、季两个维度，其余条件保持 all，拼成 AGE 的 /catalog/ 地址段。
/// 返回 null 表示取消；返回的 map 直接喂给 buildAgeFilterSlug。
Future<Map<String, String>?> showAgeTimeSheet(
  BuildContext context, {
  Map<String, String> current = const {},
}) {
  return showModalBottomSheet<Map<String, String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => _AgeTimeSheet(current: current),
  );
}

/// 给分类栏显示的名字，比如「2026 · 7月」「2026 · 全年」「不限 · 7月」。
String ageTimeFilterLabel(Map<String, String> picked) {
  final year = (picked['year'] ?? '').trim();
  final season = (picked['season'] ?? '').trim();
  return '${year.isEmpty ? '不限' : year} · ${season.isEmpty ? '全年' : season}';
}

class _AgeTimeSheet extends StatefulWidget {
  const _AgeTimeSheet({required this.current});

  final Map<String, String> current;

  @override
  State<_AgeTimeSheet> createState() => _AgeTimeSheetState();
}

class _AgeTimeSheetState extends State<_AgeTimeSheet> {
  late String _year;
  late String _season;

  static AgeFilterGroup? _group(String key) {
    for (final group in ageFilterGroups) {
      if (group.key == key) return group;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _year = (widget.current['year'] ?? '').trim();
    _season = (widget.current['season'] ?? '').trim();
  }

  @override
  Widget build(BuildContext context) {
    final years = _group('year')?.options ?? const <AgeFilterOption>[];
    final seasons = _group('season')?.options ?? const <AgeFilterOption>[];
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .72,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('按时间找番', style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _sectionTitle('年份'),
                      _chips(
                        options: years,
                        selected: _year,
                        onTap: (value) => setState(() => _year = value),
                      ),
                      const SizedBox(height: 14),
                      _sectionTitle('季度'),
                      _chips(
                        options: seasons,
                        selected: _season,
                        onTap: (value) => setState(() => _season = value),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () {
                  Navigator.of(context).pop({
                    if (_year.isNotEmpty) 'year': _year,
                    if (_season.isNotEmpty) 'season': _season,
                  });
                },
                child: const Text('看这一季'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.labelLarge),
  );

  Widget _chips({
    required List<AgeFilterOption> options,
    required String selected,
    required ValueChanged<String> onTap,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final option in options)
          ChoiceChip(
            label: Text(option.name),
            selected: selected == option.value,
            onSelected: (_) {
              // 再点一次同一个就取消，回到不限。
              onTap(selected == option.value ? '' : option.value);
            },
          ),
      ],
    );
  }
}
