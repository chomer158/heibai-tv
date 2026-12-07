import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_language.dart';
import '../../moegirl.dart';

/// 详情页的「萌娘百科」资料补充卡：首段简介 + 词条分类。
/// 查不到就整块不显示，不留空卡。
class MoegirlCard extends StatefulWidget {
  const MoegirlCard({super.key, required this.title});

  final String title;

  @override
  State<MoegirlCard> createState() => _MoegirlCardState();
}

class _MoegirlCardState extends State<MoegirlCard> {
  late Future<MoegirlInfo?> _future = _load();
  bool _expanded = false;

  Future<MoegirlInfo?> _load() => MoegirlLookup.find(widget.title);

  @override
  void didUpdateWidget(MoegirlCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.title != widget.title) {
      _expanded = false;
      _future = _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FutureBuilder<MoegirlInfo?>(
      future: _future,
      builder: (context, snapshot) {
        final info = snapshot.data;
        if (snapshot.connectionState != ConnectionState.done || info == null) {
          return const SizedBox.shrink();
        }
        final summary = info.summary;
        return Container(
          decoration: BoxDecoration(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.4)),
          ),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.menu_book_rounded,
                    size: 17,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      tr('萌娘百科 · {0}', [info.title]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => launchUrl(
                      Uri.parse(info.url),
                      mode: LaunchMode.externalApplication,
                    ),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    child: Text(tr('打开词条'), style: const TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                summary,
                maxLines: _expanded ? 100 : 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.6,
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (summary.length > 90)
                GestureDetector(
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _expanded ? tr('收起') : tr('展开'),
                      style: TextStyle(fontSize: 12, color: colors.primary),
                    ),
                  ),
                ),
              if (info.categories.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final category in info.categories.take(8))
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primary.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          category,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.primary,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
