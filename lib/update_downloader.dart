import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// App 内下载更新包并交给系统安装器，不跳浏览器、不跳 GitHub。
class UpdateDownloader {
  static const _channel = MethodChannel('duanju/device');

  static Future<File> download(
    String url, {
    void Function(double progress)? onProgress,
    void Function(int received, int total)? onBytes,
  }) async {
    final directory = Directory('${(await getTemporaryDirectory()).path}/updates');
    await directory.create(recursive: true);
    final target = File('${directory.path}/${_fileName(url)}');
    if (await target.exists()) await target.delete();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final total = response.contentLength;
      var received = 0;
      final sink = target.openWrite();
      try {
        await for (final chunk in response) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) onProgress?.call((received / total).clamp(0, 1));
          onBytes?.call(received, total);
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      if (received == 0) throw const HttpException('下载内容为空');
      return target;
    } finally {
      client.close(force: true);
    }
  }

  static String _fileName(String url) {
    final segments = Uri.parse(url).pathSegments;
    final raw = segments.isEmpty ? 'update' : segments.last;
    final decoded = Uri.decodeComponent(raw);
    final safe = decoded.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return safe.isEmpty ? 'update' : safe;
  }

  /// 把下载好的安装包交给系统：Android 调安装器，桌面直接运行/打开。
  static Future<void> open(File file) async {
    if (Platform.isAndroid) {
      await _channel.invokeMethod<void>('installApk', {'path': file.path});
      return;
    }
    if (Platform.isWindows) {
      await Process.start(file.path, const [], mode: ProcessStartMode.detached);
      return;
    }
    if (Platform.isMacOS) {
      await Process.start('open', [file.path]);
      return;
    }
    if (Platform.isLinux) {
      await Process.run('chmod', ['+x', file.path]);
      await Process.start(file.path, const [], mode: ProcessStartMode.detached);
      return;
    }
    throw UnsupportedError('当前平台不支持应用内安装');
  }
}
