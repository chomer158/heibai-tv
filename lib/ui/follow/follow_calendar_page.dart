import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../follow_update_log.dart';
import '../../local_store.dart';
import '../../models.dart';
import '../detail/detail_page.dart';
import '../shell/app_shell.dart';
import '../widgets/page_header.dart';
import '../widgets/status_view.dart';

/// 追剧日历：把「我追的剧」的更新流水按天排出来。
///
/// 数据只记在本机（followUpdates），从这版开始有更新就会落一条；
/// 所以第一次打开时可能只有今天以后的日子，这是正常的。
class FollowCalendarPage extends StatefulWidget {
  const FollowCalendarPage({super.key, required this.store});
  final LocalStore store;

  @override
  State<FollowCalendarPage> createState() => _FollowCalendarPageState();
}

class _FollowCalendarPageState extends State<FollowCalendarPage> {
  late DateTime _weekStart = _startOfWeek(DateTime.now());
  DateTime? _picked;

  static DateTime _startOfWeek(DateTime day) {
    final date = DateTime(day.year, day.month, day.day);
    return date.subtract(Duration(days: date.weekday - 1));
  }

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  void _shiftWeek(int weeks) {
    setState(() {
      _weekStart = _weekStart.add(Duration(days: weeks * 7));
      _picked = null;
    });
  }

  void _backToToday() {
    setState(() {
      _weekStart = _startOfWeek(DateTime.now());
      _picked = null;
    });
  }

  void _open(Drama drama) => openPage<void>(
    context,
    (_) => DetailPage(store: widget.store, drama: drama),
  );

  bool _isToday(DateTime day) {
    final now = DateTime.now();
    return day.year == now.year && day.month == now.month && day.day == now.day;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final grouped = groupFollowUpdatesByDay(widget.store.followUpdates);
      final days = [
        for (var i = 0; i < 7; i++) _weekStart.add(Duration(days: i)),
      ];
      final today = _startOfWeek(DateTime.now());
      final thisWeek = _weekStart.isAtSameMomentAs(today);
      final picked = _picked ?? _defaultDay(days, grouped);
      final events = grouped[picked] ?? const <FollowUpdateEvent>[];
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: PageHeader(
                    title: tr('追剧日历'),
                    actions: [
                      if (!thisWeek)
                        TextButton.icon(
                          onPressed: _backToToday,
                          icon: const Icon(Icons.today_rounded, size: 18),
                          label: Text(tr('本周')),
                        ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: tr('上一周'),
                        onPressed: () => _shiftWeek(-1),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Expanded(
                        child: Text(
                          '${_weekStart.month}${tr('月')}${_weekStart.day}${tr('日')}'
                          ' - '
                          '${days.last.month}${tr('月')}${days.last.day}${tr('日')}',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      IconButton(
                        tooltip: tr('下一周'),
                        onPressed: () => _shiftWeek(1),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Row(
                    children: [
                      for (var i = 0; i < days.length; i++)
                        Expanded(
                          child: _DayCell(
                            day: days[i],
                            weekday: _weekdays[i],
                            count: grouped[days[i]]?.length ?? 0,
                            today: _isToday(days[i]),
                            selected: days[i].isAtSameMomentAs(picked),
                            onTap: () => setState(() => _picked = days[i]),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (events.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: StatusView(
                    icon: Icons.event_available_rounded,
                    title: tr('这天没有更新'),
                    message: widget.store.followUpdates.isEmpty
                        ? tr('追的剧一有更新就会记在这里；这版之前的更新补不回来。')
                        : tr('换一天看看，或者点下面回到本周。'),
                  ),
                )
              else ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Text(
                      tr('{0} 部更新', [events.length]),
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                SliverList.separated(
                  itemCount: events.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) => _EventTile(
                    event: events[index],
                    drama: _dramaOf(events[index].dramaId),
                    onTap: _open,
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ],
          ),
        ),
      );
    },
  );

  DateTime _defaultDay(
    List<DateTime> days,
    Map<DateTime, List<FollowUpdateEvent>> grouped,
  ) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (days.any((day) => day.isAtSameMomentAs(today))) return today;
    for (final day in days.reversed) {
      if ((grouped[day]?.isNotEmpty ?? false) && !day.isAfter(now)) return day;
    }
    return days.first;
  }

  Drama? _dramaOf(String id) {
    for (final drama in widget.store.favorites) {
      if (drama.id == id) return drama;
    }
    return null;
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.weekday,
    required this.count,
    required this.today,
    required this.selected,
    required this.onTap,
  });
  final DateTime day;
  final String weekday;
  final int count;
  final bool today;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = selected ? colors.onPrimary : colors.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Material(
        color: selected
            ? colors.primary
            : today
            ? colors.primaryContainer.withValues(alpha: 0.45)
            : colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                Text(
                  tr('周{0}', [weekday]),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: selected
                        ? foreground.withValues(alpha: 0.86)
                        : colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${day.day}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  height: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: count == 0
                        ? Colors.transparent
                        : selected
                        ? foreground.withValues(alpha: 0.18)
                        : colors.primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    count == 0 ? '' : '$count',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: selected ? foreground : colors.primary,
                    ),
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

class _EventTile extends StatelessWidget {
  const _EventTile({
    required this.event,
    required this.drama,
    required this.onTap,
  });
  final FollowUpdateEvent event;
  final Drama? drama;
  final ValueChanged<Drama> onTap;

  String get _sourceName {
    final name = SourceSite.byId(event.source).name;
    return name.isEmpty ? event.source : name;
  }

  String get _time {
    final at = event.at;
    return '${at.hour.toString().padLeft(2, '0')}:'
        '${at.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final count = event.toEpisode - event.fromEpisode;
    final detail = drama == null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: detail ? null : () => onTap(drama!),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    count > 1
                        ? Icons.playlist_add_check_rounded
                        : Icons.play_circle_outline_rounded,
                    size: 22,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        event.title.isEmpty ? tr('未命名短剧') : event.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        count > 1
                            ? tr('第 {0}-{1} 集 · {2}', [
                                event.fromEpisode + 1,
                                event.toEpisode,
                                _sourceName,
                              ])
                            : tr('更新到第 {0} 集 · {1}', [
                                event.toEpisode,
                                _sourceName,
                              ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _time,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
