import 'package:flutter/material.dart';

import '../../age_filters.dart';
import '../../app_language.dart';

/// AGE 官网「目录」那整屏筛选：地区 / 版本 / 首字母 / 年份 / 季度 / 状态 / 类型 / 资源 / 排序。
Future<Map<String, String>?> showAgeFilterSheet(
  BuildContext context, {
  Map<String, String> current = const {},
}) {
  return showModalBottomSheet<Map<String, String>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _AgeFilterSheet(initial: current),
  );
}

class _AgeFilterSheet extends StatefulWidget {
  const _AgeFilterSheet({required this.initial});

  final Map<String, String> initial;

  @override
  State<_AgeFilterSheet> createState() => _AgeFilterSheetState();
}

class _AgeFilterSheetState extends State<_AgeFilterSheet> {
  late final Map<String, String> _picked = Map<String, String>.of(
    widget.initial,
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    return FractionallySizedBox(
      heightFactor: 0.82,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr('筛选'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              children: [
                for (final group in ageFilterGroups) ...[
                  Text(
                    group.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final option in group.options)
                        ChoiceChip(
                          label: Text(option.name),
                          selected: _picked[group.key] == option.value,
                          showCheckmark: false,
                          onSelected: (selected) => setState(() {
                            if (selected) {
                              _picked[group.key] = option.value;
                            } else {
                              _picked.remove(group.key);
                            }
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 8 + insets),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() => _picked.clear()),
                    child: Text(tr('清空')),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(
                      context,
                    ).pop(Map<String, String>.of(_picked)),
                    child: Text(tr('应用筛选')),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
