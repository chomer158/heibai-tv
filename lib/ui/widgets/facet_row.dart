import 'package:flutter/material.dart';

/// 一个筛选项：左边一个标签块，右边选项自动换行铺开。
///
/// 参考的是一般网站「facet filter」的做法（左侧 facet 名 + 右侧可换行的值），
/// 以及 Flutter 社区把横向 ListView 换成 Wrap 的通用改法：
/// 不再用一根横条左右滑，选项按屏幕宽度自动换行。
class FacetOption {
  const FacetOption(this.id, this.label);
  final String id;
  final String label;
}

class FacetRow extends StatelessWidget {
  const FacetRow({
    super.key,
    required this.label,
    required this.options,
    required this.selectedId,
    required this.onSelected,
  });

  final String label;
  final List<FacetOption> options;
  final String selectedId;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 54,
            padding: const EdgeInsets.symmetric(vertical: 7),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.primary,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: colors.onPrimary,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Wrap(
                spacing: 4,
                runSpacing: 0,
                children: [
                  for (final option in options)
                    _FacetItem(
                      label: option.label,
                      selected: option.id == selectedId,
                      onTap: () => onSelected(option.id),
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

class _FacetItem extends StatelessWidget {
  const _FacetItem({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected ? colors.primary.withValues(alpha: 0.14) : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? colors.primary : colors.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
