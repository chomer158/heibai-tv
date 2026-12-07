import 'package:flutter/material.dart';

import '../../agedm_week.dart';
import '../../app_language.dart';
import '../../models.dart';

/// 「本周放送列表」：周一到周日切换，下面一行一部，右边是时间/第几集。
/// 放在发现页内容区中间，不再占顶部那一条分类栏。
class AgedmWeekCard extends StatefulWidget {
  const AgedmWeekCard({
    super.key,
    required this.source,
    required this.onOpen,
  });

  final String source;
  final ValueChanged<Drama> onOpen;

  @override
  State<AgedmWeekCard> createState() => _AgedmWeekCardState();
}

class _AgedmWeekCardState extends State<AgedmWeekCard> {
  late Future<AgedmWeek?> _future = AgedmWeekSource.load();
  int _day = DateTime.now().weekday - 1;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FutureBuilder<AgedmWeek?>(
      future: _future,
      builder: (context, snapshot) {
        final week = snapshot.data;
        if (week == null) return const SizedBox.shrink();
        final entries = (_day >= 0 && _day < week.days.length)
            ? week.days[_day]
            : const <AgedmWeekEntry>[];
        final total = entries.length;
        final shown = _expanded ? entries : entries.take(12).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('本周放送列表'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  tr('{0} 部', [total]),
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (var index = 0; index < 7; index++)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: index == 6 ? 0 : 4),
                      child: _DayChip(
                        label: _dayName(index),
                        selected: index == _day,
                        onTap: () => setState(() {
                          _day = index;
                          _expanded = false;
                        }),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Center(
                  child: Text(
                    tr('这天没有更新'),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else ...[
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0) const _DashedLine(),
                _WeekRow(
                  entry: shown[i],
                  onTap: () => widget.onOpen(_dramaOf(shown[i])),
                ),
              ],
              if (!_expanded && total > shown.length)
                GestureDetector(
                  onTap: () => setState(() => _expanded = true),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      tr('展开全部 {0} 部', [total]),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: colors.primary),
                    ),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  String _dayName(int index) {
    const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return tr(names[index]);
  }

  Drama _dramaOf(AgedmWeekEntry entry) => Drama(
    id: '${widget.source}:${entry.id}',
    source: widget.source,
    sourceId: '${entry.id}',
    title: entry.name,
  );
}

class _DayChip extends StatelessWidget {
  const _DayChip({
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
      color: selected ? colors.primary : colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Container(
          height: 34,
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? colors.onPrimary : colors.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _WeekRow extends StatelessWidget {
  const _WeekRow({required this.entry, required this.onTap});

  final AgedmWeekEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final finished = entry.finished;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                entry.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  color: colors.onSurface,
                  decoration: finished ? TextDecoration.underline : null,
                  decorationColor: colors.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              entry.label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: finished ? FontWeight.w700 : FontWeight.w500,
                color: finished ? colors.primary : colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedLine extends StatelessWidget {
  const _DashedLine();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(double.infinity, 1),
      painter: _DashPainter(
        color: Theme.of(context).colorScheme.outlineVariant.withValues(
          alpha: 0.5,
        ),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  _DashPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    const dash = 4.0;
    const gap = 4.0;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, 0), Offset(x + dash, 0), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_DashPainter oldDelegate) => oldDelegate.color != color;
}
