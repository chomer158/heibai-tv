import 'package:package_info_plus/package_info_plus.dart';

const appBuildChannel = String.fromEnvironment('BUILD_CHANNEL');

class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.url,
    this.downloadUrl = '',
    this.serverUrl = '',
  });
  final String version;
  final String url;
  final String downloadUrl;

  /// 自己服务器上的同一个包（优先用它下载，GitHub 作兜底）。
  final String serverUrl;
}

int baseBuildNumber(String buildNumber) =>
    (int.tryParse(buildNumber) ?? 0) % 1000;

String formatDisplayVersion(
  String version, {
  String channel = appBuildChannel,
}) {
  final trimmedVersion = version.trim();
  if (trimmedVersion.isEmpty) return '';
  final displayVersion = trimmedVersion.replaceFirst(RegExp(r'\+\d+$'), '');
  final trimmedChannel = channel.trim();
  if (trimmedChannel.isEmpty) return displayVersion;
  return '$displayVersion ($trimmedChannel)';
}

Future<String> currentAppVersion() async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version}+${baseBuildNumber(info.buildNumber)}';
}
