import 'dart:convert';
import 'dart:io';

import 'api_host.dart';

/// 幻想乐园账号的客户端：登录、注册、查我、退出。
///
/// 服务器走 [ApiHost] 里选出来的域名（api. / f. / 备用域），
/// 用的就是幻想乐园网站自己的账号。
/// 在幻想乐园首页登录过的邮箱/QQ 号，这里直接能用。
/// Cloudflare 那一层会把 Cookie 头吃掉，所以 App 这边统一用
/// Authorization: Bearer <token>，token 从登录/注册的返回里拿。
class AccountResult {
  const AccountResult({
    this.ok = false,
    this.error = '',
    this.email = '',
    this.name = '',
    this.token = '',
    this.data,
    this.updatedAt = 0,
  });

  final bool ok;
  final String error;
  final String email;
  final String name;
  final String token;
  final Map<String, dynamic>? data;
  final int updatedAt;

  String get displayName => name.isNotEmpty ? name : email;
}

class AccountClient {
  static const userAgent = 'DuanjuApp/1.0 (Android)';

  Future<String> _base() => ApiHost.resolve();

  Future<AccountResult> login(String account, String password) =>
      _post('/api/user/login', {'email': account.trim(), 'pass': password});

  Future<AccountResult> register(
    String account,
    String password,
    String name,
  ) => _post('/api/user/register', {
    'email': account.trim(),
    'pass': password,
    'name': name.trim(),
  });

  Future<AccountResult> logout(String token) async {
    final client = HttpClient();
    try {
      final base = await _base();
      final request = await client.postUrl(
        Uri.parse('$base/api/user/logout'),
      );
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      if (token.isNotEmpty) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $token',
        );
      }
      final response = await request.close();
      await response.drain<void>();
      return const AccountResult(ok: true);
    } catch (_) {
      // 网络不通也当作本地退出，token 该清还是要清。
      return const AccountResult(ok: true);
    } finally {
      client.close(force: true);
    }
  }

  Future<AccountResult> me(String token) async {
    final client = HttpClient();
    try {
      final base = await _base();
      final request = await client.getUrl(
        Uri.parse('$base/api/user/me'),
      );
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      if (token.isNotEmpty) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $token',
        );
      }
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        return AccountResult(error: _message(response.statusCode));
      }
      final data = jsonDecode(text) as Map<String, dynamic>;
      if (data['ok'] == true) {
        return AccountResult(
          ok: true,
          email: '${data['email'] ?? ''}',
          name: '${data['name'] ?? ''}',
        );
      }
      return const AccountResult(error: '登录已过期，重新登录一次');
    } on SocketException {
      return const AccountResult(error: '连不上服务器，检查一下网络');
    } catch (error) {
      return AccountResult(error: _message(null, extra: '$error'));
    } finally {
      client.close(force: true);
    }
  }

  Future<AccountResult> uploadSync(
    String token,
    Map<String, dynamic> data,
  ) async {
    final client = HttpClient();
    try {
      final base = await _base();
      final request = await client.putUrl(
        Uri.parse('$base/api/sync'),
      );
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode({'data': data}));
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      final parsed = _decode(text);
      if (response.statusCode == 200 && parsed['ok'] == true) {
        return AccountResult(
          ok: true,
          updatedAt: (parsed['updatedAt'] as num?)?.toInt() ?? 0,
        );
      }
      return AccountResult(
        error: _errorOf(parsed, response.statusCode),
      );
    } on SocketException {
      return const AccountResult(error: '连不上服务器，检查一下网络');
    } catch (error) {
      return AccountResult(error: _message(null, extra: '$error'));
    } finally {
      client.close(force: true);
    }
  }

  Future<AccountResult> downloadSync(String token) async {
    final client = HttpClient();
    try {
      final base = await _base();
      final request = await client.getUrl(
        Uri.parse('$base/api/sync'),
      );
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      final parsed = _decode(text);
      if (response.statusCode == 200 && parsed['ok'] == true) {
        final data = parsed['data'];
        return AccountResult(
          ok: true,
          data: data is Map<String, dynamic> ? data : null,
          updatedAt: (parsed['updatedAt'] as num?)?.toInt() ?? 0,
        );
      }
      return AccountResult(error: _errorOf(parsed, response.statusCode));
    } on SocketException {
      return const AccountResult(error: '连不上服务器，检查一下网络');
    } catch (error) {
      return AccountResult(error: _message(null, extra: '$error'));
    } finally {
      client.close(force: true);
    }
  }

  Map<String, dynamic> _decode(String text) {
    if (text.isEmpty) return const {};
    try {
      final value = jsonDecode(text);
      return value is Map<String, dynamic> ? value : const {};
    } catch (_) {
      return const {};
    }
  }

  String _errorOf(Map<String, dynamic> parsed, int status) {
    final message = '${parsed['error'] ?? ''}'.trim();
    return message.isNotEmpty ? message : _message(status);
  }

  Future<AccountResult> _post(String path, Map<String, String> body) async {
    final client = HttpClient();
    try {
      final base = await _base();
      final request = await client.postUrl(
        Uri.parse('$base$path'),
      );
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      Map<String, dynamic> data = const {};
      if (text.isNotEmpty) {
        try {
          data = jsonDecode(text) as Map<String, dynamic>;
        } catch (_) {}
      }
      if (response.statusCode == 200 && data['ok'] == true) {
        return AccountResult(
          ok: true,
          email: '${data['email'] ?? ''}',
          name: '${data['name'] ?? ''}',
          token: '${data['token'] ?? ''}',
        );
      }
      final message = '${data['error'] ?? ''}'.trim();
      return AccountResult(
        error: message.isNotEmpty ? message : _message(response.statusCode),
      );
    } on SocketException {
      return const AccountResult(error: '连不上服务器，检查一下网络');
    } catch (error) {
      return AccountResult(error: _message(null, extra: '$error'));
    } finally {
      client.close(force: true);
    }
  }

  String _message(int? status, {String extra = ''}) {
    if (status == 429) return '试太多次了，歇一会儿再试';
    if (status == 401) return '账号或密码不对';
    if (status != null && status >= 500) return '服务器有点问题（$status），过会儿再试';
    if (extra.isNotEmpty) return '出错了：$extra';
    return '登录失败，稍后再试';
  }
}
