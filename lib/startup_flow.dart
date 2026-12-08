import 'package:flutter/foundation.dart';

import 'app_language.dart';

/// 启动页的进度：首页第一份内容回来之前，启动页一直占着位置。
///
/// 首页负责报告进度和结束，启动页只负责把它显示出来；
/// 这样启动页不会自己去发一次请求，避免和首页抢同一份数据。
class StartupFlow extends ChangeNotifier {
  String _message = '正在打开短剧库';
  bool _done = false;
  bool _failed = false;

  String get message => tr(_message);
  bool get done => _done;
  bool get failed => _failed;

  void status(String message) {
    if (_done || message == _message) return;
    _message = message;
    notifyListeners();
  }

  void finish({bool failed = false}) {
    if (_done) return;
    _done = true;
    _failed = failed;
    notifyListeners();
  }
}
