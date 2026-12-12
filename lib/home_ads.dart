import 'dart:convert';
import 'dart:io';

import 'api_host.dart';

/// 首页轮播广告：后台在 /ds/admin →「首页广告」里配，这里只负责取。
class HomeAd {
  const HomeAd({
    required this.id,
    required this.title,
    required this.image,
    required this.link,
    required this.advertiser,
  });

  final String id;
  final String title;
  final String image;
  final String link;
  final String advertiser;

  bool get usable => image.isNotEmpty || title.isNotEmpty;
}

class HomeAds {
  static const userAgent = 'DuanjuApp/1.0 (Android)';

  static Future<List<HomeAd>> fetch() async {
    var host = await ApiHost.resolve();
    for (var attempt = 0; attempt < 2; attempt++) {
      final ads = await _fetchOnce(host);
      if (ads != null) return ads;
      if (attempt == 0) host = await ApiHost.next(host);
    }
    return const [];
  }

  static Future<List<HomeAd>?> _fetchOnce(String host) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(
        Uri.parse(
          '$host/ds/ads?slot=home&t=${DateTime.now().millisecondsSinceEpoch}',
        ),
      );
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) return null;
      final data = jsonDecode(text);
      if (data is! Map || data['items'] is! List) return null;
      return [
        for (final row in data['items'] as List)
          if (row is Map)
            HomeAd(
              id: '${row['id'] ?? ''}',
              title: '${row['title'] ?? ''}',
              image: '${row['image'] ?? ''}',
              link: '${row['link'] ?? ''}',
              advertiser: '${row['advertiser'] ?? ''}',
            ),
      ].where((ad) => ad.usable).toList();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> click(String id) async {
    final client = HttpClient();
    try {
      final request = await client.postUrl(
        Uri.parse('${await ApiHost.resolve()}/ds/ads/click'),
      );
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode({'id': id}));
      final response = await request.close();
      await response.drain<void>();
    } catch (_) {
      // 记不上点击不影响跳转。
    } finally {
      client.close(force: true);
    }
  }
}
