import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../models/baolive_models.dart';
import 'native_bridge.dart';

/// Current compiled app version.
///
/// Must stay in sync with `pubspec.yaml`; `test/version_sync_test.dart` fails
/// the build if the two drift apart, so an update can never be "forgotten".
const String kAppVersion = '1.2.16';
const String kAppBuildNumber = '29';

/// Public GitHub repository slug hosting Releases for in-app updates.
const String kUpdateRepo = 'duohekaishui123/biliLive-monitor';

class AppReleaseInfo {
  const AppReleaseInfo({
    required this.version,
    required this.releaseNotes,
    required this.htmlUrl,
    this.apkDownloadUrl,
    this.apkSizeBytes,
    this.apkSha256,
  });

  final String version;
  final String releaseNotes;
  final String htmlUrl;
  final String? apkDownloadUrl;
  final int? apkSizeBytes;

  /// GitHub Releases 资源自带的 `digest`（`sha256:<hex>`），老版本 release 没有。
  final String? apkSha256;

  bool get hasApkAsset =>
      apkDownloadUrl != null && apkDownloadUrl!.trim().isNotEmpty;
}

/// Lightweight GitHub Releases in-app updater with China download proxy fallback.
class UpdateService {
  UpdateService({this.repoSlug = kUpdateRepo});

  final String repoSlug;

  static const _downloadMirrors = <String>[
    '', // Direct GitHub Release URL first
    'https://ghfast.top/',
    'https://gh-proxy.com/',
  ];

  /// Compares two semantic version strings (`v1.0.2` vs `1.0.1`).
  /// Returns `> 0` if `latest` is newer than `current`.
  static int compareVersions(String latest, String current) {
    List<int> parse(String s) {
      final cleaned = s
          .trim()
          .replaceFirst(RegExp(r'^[vV]'), '')
          .split('+')
          .first;
      return cleaned
          .split('.')
          .map(
            (part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0,
          )
          .toList();
    }

    final a = parse(latest);
    final b = parse(current);
    final len = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < len; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      if (av != bv) return av.compareTo(bv);
    }
    return 0;
  }

  /// Queries GitHub Releases `latest` API and returns [AppReleaseInfo] if reachable.
  Future<AppReleaseInfo?> fetchLatestRelease() async {
    final uri = Uri.parse(
      'https://api.github.com/repos/$repoSlug/releases/latest',
    );
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(uri);
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'biliLive-monitor/$kAppVersion');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode == 404) return null;
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('检查更新失败 (${res.statusCode})');
      }
      final body = await res.transform(utf8.decoder).join();
      final json = jsonDecode(body);
      if (json is! Map<String, dynamic>) return null;

      final tag = (json['tag_name'] ?? '').toString().trim();
      if (tag.isEmpty) return null;

      String? apkUrl;
      int? apkSize;
      String? apkSha256;
      final assets = json['assets'];
      if (assets is List) {
        for (final item in assets.whereType<Map<String, dynamic>>()) {
          final name = (item['name'] ?? '').toString().toLowerCase();
          if (name.endsWith('.apk') &&
              (name.contains('arm64') || apkUrl == null)) {
            apkUrl = item['browser_download_url']?.toString();
            apkSize = (item['size'] is num)
                ? (item['size'] as num).toInt()
                : null;
            // GitHub 自 2025 起给 release asset 带 `digest: "sha256:<hex>"`；
            // 有就用它校验，第三方加速线路拉下来的包也能确认没被替换。
            final digest = (item['digest'] ?? '').toString().trim();
            if (digest.toLowerCase().startsWith('sha256:')) {
              apkSha256 = digest.substring(7).trim();
            }
            if (name.contains('arm64')) break;
          }
        }
      }

      final notes = (json['body'] ?? '').toString().trim();
      final htmlUrl =
          (json['html_url'] ?? 'https://github.com/$repoSlug/releases/latest')
              .toString();

      return AppReleaseInfo(
        version: tag.replaceFirst(RegExp(r'^[vV]'), ''),
        releaseNotes: notes.isEmpty ? '性能优化与细节改进' : notes,
        htmlUrl: htmlUrl,
        apkDownloadUrl: apkUrl,
        apkSizeBytes: apkSize,
        apkSha256: apkSha256,
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<AppReleaseInfo?> checkForNewerRelease({
    String currentVersion = kAppVersion,
  }) async {
    final latest = await fetchLatestRelease();
    if (latest == null) return null;
    if (compareVersions(latest.version, currentVersion) > 0) {
      return latest;
    }
    return null;
  }

  /// Downloads APK into Android app cache (`updates/baolive-update.apk`) with live progress
  /// and automatically falls back to China GitHub mirrors if direct download fails.
  Future<String> downloadApk({
    required AppReleaseInfo release,
    required void Function(double progress, String statusText) onProgress,
  }) async {
    final rawUrl = release.apkDownloadUrl;
    if (rawUrl == null || rawUrl.isEmpty) {
      throw Exception('该版本未附带安卓安装包');
    }

    final cacheRoot = await NativeBridge.instance.getCacheDirPath();
    final dirPath = cacheRoot != null && cacheRoot.isNotEmpty
        ? '$cacheRoot/updates'
        : '${Directory.systemTemp.path}/baolive_updates';
    final dir = Directory(dirPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final targetPath = '$dirPath/biliLive-monitor-${release.version}.apk';

    Object? lastError;
    for (var i = 0; i < _downloadMirrors.length; i++) {
      final prefix = _downloadMirrors[i];
      final candidateUrl = prefix.isEmpty ? rawUrl : '$prefix$rawUrl';
      try {
        onProgress(0.0, i == 0 ? '正在连接下载源…' : '正在切换加速线路…');
        await _streamDownload(
          url: candidateUrl,
          targetPath: targetPath,
          expectedBytes: release.apkSizeBytes,
          expectedSha256: release.apkSha256,
          onProgress: onProgress,
        );
        return targetPath;
      } catch (e) {
        lastError = e;
      }
    }
    throw Exception('下载失败：${lastError ?? '网络不可达'}');
  }

  Future<void> _streamDownload({
    required String url,
    required String targetPath,
    required int? expectedBytes,
    String? expectedSha256,
    required void Function(double progress, String statusText) onProgress,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    final file = File(targetPath);
    IOSink? sink;
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'biliLive-monitor/$kAppVersion');
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}');
      }

      final total = res.contentLength > 0
          ? res.contentLength
          : (expectedBytes ?? 0);
      sink = file.openWrite();
      var received = 0;
      var lastEmitMs = 0;

      await for (final chunk in res.timeout(const Duration(seconds: 25))) {
        sink.add(chunk);
        received += chunk.length;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastEmitMs >= 120) {
          lastEmitMs = nowMs;
          final ratio = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
          final txt = total > 0
              ? '已下载 ${formatBytes(received)} / ${formatBytes(total)}'
              : '已下载 ${formatBytes(received)}';
          onProgress(ratio, txt);
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (received < 1024 * 1024) {
        throw Exception('安装包体积异常');
      }
      // The mirror is a third party: reject anything whose size differs from
      // the asset size reported by the GitHub Releases API.
      if (expectedBytes != null &&
          expectedBytes > 0 &&
          received != expectedBytes) {
        throw Exception('安装包大小与官方发布不一致');
      }
      // 有官方 SHA-256 时再核一遍：加速线路是第三方，只比大小挡不住"同样体积的替换包"。
      final want = expectedSha256?.trim().toLowerCase();
      if (want != null && want.isNotEmpty) {
        onProgress(0.99, '正在校验安装包…');
        final actual = await _fileSha256(file);
        if (actual == null) {
          throw Exception('安装包校验失败（无法计算哈希）');
        }
        if (actual.toLowerCase() != want) {
          throw Exception('安装包校验失败（SHA-256 不一致）');
        }
      }
      onProgress(1.0, '下载完成');
    } catch (_) {
      await sink?.close();
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> _fileSha256(File file) async {
    try {
      final digest = await sha256.bind(file.openRead()).first;
      return digest.toString();
    } catch (_) {
      return null;
    }
  }
}
