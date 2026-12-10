import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../drama_plaza.dart';
import '../../drama_social.dart';
import '../../models.dart';

/// 详情页底部的赞 + 评论区。
class DramaSocialCard extends StatefulWidget {
  const DramaSocialCard({
    super.key,
    required this.drama,
    this.name = '我',
  });

  final Drama drama;
  final String name;

  @override
  State<DramaSocialCard> createState() => _DramaSocialCardState();
}

class _DramaSocialCardState extends State<DramaSocialCard> {
  final TextEditingController _input = TextEditingController();
  int _likes = 0;
  bool _liked = false;
  bool _likeBusy = false;
  bool _loading = true;
  bool _sending = false;
  bool _sharing = false;
  List<Map<String, dynamic>> _comments = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final state = await DramaSocial.likeState(widget.drama.id);
    final list = await DramaSocial.comments(widget.drama.id);
    if (!mounted) return;
    setState(() {
      if (state != null) {
        _likes = state.count;
        _liked = state.liked;
      }
      _comments = list;
      _loading = false;
    });
  }

  Future<void> _toggle() async {
    if (_likeBusy) return;
    setState(() => _likeBusy = true);
    // 先动一下，手感快
    setState(() {
      _liked = !_liked;
      _likes += _liked ? 1 : -1;
      if (_likes < 0) _likes = 0;
    });
    final state = await DramaSocial.toggleLike(widget.drama.id);
    if (!mounted) return;
    setState(() {
      _likeBusy = false;
      if (state != null) {
        _likes = state.count;
        _liked = state.liked;
      }
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final error = await DramaSocial.post(
      widget.drama.id,
      name: widget.name,
      title: widget.drama.title,
      text: text,
    );
    if (!mounted) return;
    if (error != null) {
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error)),
      );
      return;
    }
    _input.clear();
    FocusScope.of(context).unfocus();
    final list = await DramaSocial.comments(widget.drama.id);
    if (!mounted) return;
    setState(() {
      _comments = list;
      _sending = false;
    });
  }

  Future<void> _share() async {
    final note = await _askNote();
    if (note == null || _sharing) return;
    setState(() => _sharing = true);
    final error = await DramaPlaza.share(
      dramaId: widget.drama.id,
      title: widget.drama.title,
      cover: widget.drama.cover,
      source: widget.drama.source,
      note: note,
      name: widget.name,
    );
    if (!mounted) return;
    setState(() => _sharing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error ?? tr('已分享到广场'))),
    );
  }

  Future<String?> _askNote() {
    final input = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('分享到广场')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('说一句推荐语，广场里别人也看得见'),
              style: const TextStyle(fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: input,
              autofocus: true,
              maxLength: 60,
              minLines: 2,
              maxLines: 3,
              style: const TextStyle(fontSize: 14),
              decoration: InputDecoration(
                counterText: '',
                hintText: tr('比如：这部三集就上头'),
                hintStyle: const TextStyle(fontSize: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(null),
            child: Text(tr('算了')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(input.text.trim()),
            child: Text(tr('发出去')),
          ),
        ],
      ),
    ).whenComplete(() {
      WidgetsBinding.instance.addPostFrameCallback((_) => input.dispose());
    });
  }

  String _when(int millis) {
    if (millis <= 0) return '';
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return '刚刚';
    if (diff.inHours < 1) return '${diff.inMinutes} 分钟前';
    if (diff.inDays < 1) return '${diff.inHours} 小时前';
    if (diff.inDays < 30) return '${diff.inDays} 天前';
    return '${time.year}-${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              InkWell(
                onTap: _toggle,
                borderRadius: BorderRadius.circular(999),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                        size: 20,
                        color: _liked ? colors.primary : colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _likes > 0 ? '$_likes 人赞过' : '赞一个',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: _liked ? colors.primary : colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              Text(
                _comments.isEmpty ? tr('还没有评论') : tr('{0} 条评论', [_comments.length]),
                style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
              ),
              const SizedBox(width: 4),
              TextButton.icon(
                onPressed: _sharing ? null : _share,
                icon: _sharing
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_rounded, size: 15),
                label: Text(
                  tr('分享到广场'),
                  style: const TextStyle(fontSize: 12),
                ),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 32),
                ),
              ),
            ],
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else ...[
            if (_comments.isNotEmpty) const SizedBox(height: 8),
            for (final item in _comments.take(20))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Text(
                          (item['name'] as String?)?.trim().isNotEmpty == true
                              ? item['name'] as String
                              : '匿名',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _when((item['at'] as num?)?.toInt() ?? 0),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      (item['text'] as String?) ?? '',
                      style: const TextStyle(fontSize: 13.5, height: 1.4),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    maxLength: 200,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    style: const TextStyle(fontSize: 13.5),
                    decoration: InputDecoration(
                      counterText: '',
                      isDense: true,
                      hintText: '说点什么…',
                      hintStyle: TextStyle(
                        fontSize: 13.5,
                        color: colors.onSurfaceVariant,
                      ),
                      filled: true,
                      fillColor: colors.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _sending ? null : _send,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _sending
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('发送'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
