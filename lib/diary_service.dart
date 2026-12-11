import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

class DiaryService {
  static final List<String> _entries = <String>[];
  static const int maxEntries = 500;
  static String? nativeLogPath;
  static String _nativeText = '';
  static int _clears = 0;
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static void add(String message) {
    final entry = '[${_clock(DateTime.now())}] $message';
    _entries.add(entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
    revision.value++;
    debugPrint('[Diary] $message');
  }

  static List<String> get entries => List<String>.unmodifiable([
    ..._entries,
    if (_nativeText.isNotEmpty) ..._nativeText.split('\n'),
  ]);

  static Future<void> clear() async {
    _entries.clear();
    _nativeText = '';
    _clears++;
    revision.value++;
    final path = nativeLogPath;
    if (path == null) return;
    for (final name in [path, '$path.1', '$path.2']) {
      try {
        await File(name).delete();
      } on FileSystemException {
        continue;
      }
    }
  }

  static String get fullText => [_entries.join('\n'), _nativeText].join('\n');

  /// 脱敏后的全文：URL 只留协议、主机和路径，去掉查询串/片段与长 token。
  /// 保留主机名是为了排障时还能看出是哪个站；账号、签名、Cookie 不会跟着出去。
  static String get redactedText {
    final url = RegExp(r'https?://[^\s，。；）)】]+');
    return fullText
        .replaceAllMapped(url, (match) {
          final uri = Uri.tryParse(match.group(0)!);
          if (uri == null) return '<url>';
          final path = uri.path.isEmpty ? '' : uri.path;
          return '${uri.scheme}://${uri.host}$path';
        })
        .replaceAll(
          RegExp(r'[a-f0-9]{24,}', caseSensitive: false),
          '<token>',
        );
  }

  static Future<void> refreshNativeLogs() async {
    final path = nativeLogPath;
    if (path == null) return;
    final clears = _clears;
    final lines = <String>[];
    for (final name in ['$path.1', path]) {
      RandomAccessFile? file;
      try {
        file = await File(name).open();
        final size = await file.length();
        final start = size > 128 * 1024 ? size - 128 * 1024 : 0;
        await file.setPosition(start);
        final text = utf8.decode(
          await file.read(size - start),
          allowMalformed: true,
        );
        for (final line in text.split('\n').skip(start > 0 ? 1 : 0)) {
          try {
            final event = jsonDecode(line) as Map<String, dynamic>;
            final name = event['event'] as String? ?? '';
            if (name.startsWith('stream.')) {
              lines.add(_nativeLine(event, name.substring('stream.'.length)));
            } else if (name == 'video.decoder') {
              final time = DateTime.parse(event['time'] as String).toLocal();
              lines.add('[${_clock(time)}] [Video] ${event['message']}');
            }
          } catch (_) {}
        }
      } on FileSystemException {
        continue;
      } finally {
        await file?.close();
      }
    }
    if (clears != _clears) return;
    _nativeText = lines
        .skip(lines.length > 500 ? lines.length - 500 : 0)
        .join('\n');
  }

  static String _nativeLine(Map<String, dynamic> event, String name) {
    final time = DateTime.parse(event['time'] as String).toLocal();
    final status = event['httpStatus'];
    return [
      '[${_clock(time)}] [Stream] $name',
      event['host'],
      if (status != null) 'HTTP $status',
      event['responseType'],
      event['message'],
    ].whereType<String>().where((part) => part.isNotEmpty).join(' ');
  }

  static String _clock(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:${time.second.toString().padLeft(2, '0')}.${time.millisecond ~/ 100}';
}
