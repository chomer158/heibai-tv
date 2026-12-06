import 'package:flutter/material.dart';

import '../../drama_social.dart';

/// 详情页底部的赞 + 评论区。
class DramaSocialCard extends StatefulWidget {
  const DramaSocialCard({super.key, required this.dramaId});

  final String dramaId;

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
    final state = await DramaSocial.likeState(widget.dramaId);
    final list = await DramaSocial.comments(widget.dramaId);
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
    final state = await DramaSocial.toggleLike(widget.dramaId);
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
      widget.dramaId,
      name: '我',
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
    final list = await DramaSocial.comments(widget.dramaId);
    if (!mounted) return;
    setState(() {
      _comments = list;
      _sending = false;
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
                _comments.isEmpty ? '还没有评论' : '${_comments.length} 条评论',
                style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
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
