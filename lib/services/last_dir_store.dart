import 'package:shared_preferences/shared_preferences.dart';

/// 记住每个选择场景上次打开的目录。
///
/// 电脑端的「上次目录」存在 Electron 自己的 `file-dialog-state.json` 里，
/// HTTP 服务端并没有暴露这个文件，安卓端读不到；所以这里在本机按场景
/// （服务端设置 / 文件浏览器 / 各工具保存目录）各记一份，行为与电脑端一致：
/// 下次打开先从上次的目录开始，没有记录时再回落到服务端的保存目录。
class LastDirStore {
  const LastDirStore._();

  static String _key(String scope) => 'baolive.lastdir.$scope';

  static Future<String?> read(String scope) async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_key(scope));
    if (value == null || value.trim().isEmpty) return null;
    return value;
  }

  static Future<void> save(String scope, String path) async {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(scope), trimmed);
  }

  /// 选了一个文件时记它所在的目录，选目录时记目录本身。
  static Future<void> remember(
    String scope,
    String path, {
    bool isDir = false,
  }) {
    return save(scope, isDir ? path : parentOf(path));
  }

  static String parentOf(String path) {
    final normalized = path.replaceAll('\\', '/');
    final index = normalized.lastIndexOf('/');
    if (index <= 0) return path;
    final parent = normalized.substring(0, index);
    // Windows 盘符根目录（C:）要保留反斜杠形式，服务端更认这个。
    if (RegExp(r'^[A-Za-z]:$').hasMatch(parent)) return '$parent\\';
    return parent;
  }
}
