import 'dart:async';
import 'dart:convert';

import 'account_client.dart';
import 'local_store.dart';

/// 登录幻想乐园账号之后，后台自动把记录传上去。
///
/// 只在有变化时上传：把导出的记录算一个指纹，两次一样就不发。
/// 登录那一刻不自动覆盖云端，由登录页让用户选「恢复」还是「覆盖」。
class AccountSync {
  AccountSync(this.store) {
    store.addListener(_touched);
  }

  final LocalStore store;
  final AccountClient _client = AccountClient();
  Timer? _timer;
  String? _fingerprint;
  bool _busy = false;
  DateTime? lastSyncedAt;

  /// 用户刚做完「恢复/覆盖」的选择，把当前状态当基线，避免立刻又传一次。
  Future<void> markBaseline() async {
    if (!store.accountSignedIn) return;
    try {
      final data = await store.exportRecords();
      _fingerprint = _print(data);
    } catch (_) {}
  }

  void _touched() {
    if (!store.accountSignedIn || !store.accountSyncReady) return;
    _timer?.cancel();
    _timer = Timer(const Duration(minutes: 2), () => flush());
  }

  Future<void> flush({bool force = false}) async {
    if (_busy || !store.accountSignedIn) return;
    if (!store.accountSyncReady && !force) return;
    final token = store.accountToken;
    if (token.isEmpty) return;
    _busy = true;
    try {
      final data = await store.exportRecords();
      final fingerprint = _print(data);
      if (!force && fingerprint == _fingerprint) return;
      final result = await _client.uploadSync(token, data);
      if (result.ok) {
        _fingerprint = fingerprint;
        lastSyncedAt = DateTime.now();
      }
    } catch (_) {
      // 网络不好就算了，下一次变化会再试。
    } finally {
      _busy = false;
    }
  }

  String _print(Map<String, dynamic> data) {
    final text = jsonEncode(data);
    return '${text.length}:${text.hashCode}';
  }

  void dispose() {
    _timer?.cancel();
    store.removeListener(_touched);
  }
}
