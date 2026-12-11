import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_language.dart';
import '../../drama_social.dart';

/// 意见反馈：一台设备一条对话，站长在后台回，下次打开就能看到。
class FeedbackPage extends StatefulWidget {
  const FeedbackPage({super.key});

  @override
  State<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;
  bool _sending = false;
  bool _uploading = false;
  String _image = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final data = await DramaSocial.feedbackMine();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (data == null) {
        _error = tr('没连上服务器，过会儿再试');
      } else {
        _items = data.items;
        _error = null;
      }
    });
    _scrollToEnd();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickImage() async {
    if (_uploading) return;
    PlatformFile? file;
    try {
      file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp', 'gif'],
      );
    } on PlatformException catch (error) {
      _toast(error.message ?? tr('打不开文件选择器'));
      return;
    }
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return;
    if (bytes.length > 3 * 1024 * 1024) {
      _toast(tr('图片不能超过 3MB'));
      return;
    }
    final lower = file.name.toLowerCase();
    final ext = lower.endsWith('.png')
        ? 'png'
        : lower.endsWith('.gif')
        ? 'gif'
        : lower.endsWith('.webp')
        ? 'webp'
        : 'jpg';
    setState(() => _uploading = true);
    final upload = await DramaSocial.feedbackUploadImage(bytes, ext);
    if (!mounted) return;
    setState(() => _uploading = false);
    final error = upload.error;
    if (error != null) {
      _toast(error);
      return;
    }
    setState(() => _image = upload.url ?? '');
  }

  Future<void> _send() async {
    if (_sending) return;
    final text = _input.text.trim();
    if (text.replaceAll(RegExp(r'\s'), '').length < 5 && _image.isEmpty) {
      _toast(tr('多写几个字吧（至少 5 个字），或者带张图'));
      return;
    }
    setState(() => _sending = true);
    final error = await DramaSocial.feedbackSend(text: text, image: _image);
    if (!mounted) return;
    setState(() => _sending = false);
    if (error != null) {
      _toast(error);
      return;
    }
    _input.clear();
    setState(() => _image = '');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        Expanded(child: _body(colors)),
        _composer(colors),
      ],
    );
  }

  Widget _body(ColorScheme colors) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: _load, child: Text(tr('重试'))),
          ],
        ),
      );
    }
    if (_items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            tr('有什么打不开、播不了，或者想加什么，写在这里就行。'),
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      itemCount: _items.length,
      itemBuilder: (context, index) => _bubble(colors, _items[index]),
    );
  }

  Widget _bubble(ColorScheme colors, Map<String, dynamic> item) {
    final mine = item['from'] == 'u';
    final text = (item['text'] as String?) ?? '';
    final image = (item['image'] as String?) ?? '';
    final align = mine ? Alignment.centerRight : Alignment.centerLeft;
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 520),
      margin: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: mine
            ? colors.primaryContainer
            : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            mine ? tr('我') : tr('站长'),
            style: TextStyle(
              fontSize: 11.5,
              color: colors.onSurfaceVariant,
            ),
          ),
          if (text.isNotEmpty) ...[
            const SizedBox(height: 4),
            SelectableText(text, style: const TextStyle(height: 1.45)),
          ],
          if (image.isNotEmpty) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                image,
                width: 200,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Text(
                  tr('图片加载不出来'),
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ),
            ),
          ],
        ],
      ),
    );
    return Align(alignment: align, child: bubble);
  }

  Widget _composer(ColorScheme colors) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_image.isNotEmpty || _uploading)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  if (_uploading)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.network(_image, width: 56, height: 56, fit: BoxFit.cover),
                    ),
                  const SizedBox(width: 8),
                  if (!_uploading)
                    TextButton(
                      onPressed: () => setState(() => _image = ''),
                      child: Text(tr('去掉图片')),
                    ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                tooltip: tr('加一张图（最大 3MB）'),
                onPressed: _uploading ? null : _pickImage,
                icon: const Icon(Icons.image_outlined),
              ),
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    hintText: tr('写点什么…'),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _sending ? null : _send,
                child: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(tr('发送')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
