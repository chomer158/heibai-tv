import 'package:flutter/widgets.dart';

/// 全局导航器 key。给那些没有 BuildContext 的地方（比如后台取址）找 Overlay 用。
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();
