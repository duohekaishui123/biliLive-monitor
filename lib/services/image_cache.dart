import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

import 'app_log.dart';

/// 平台图片（头像 / 封面）的磁盘缓存。
///
/// 之前只有 Flutter 的内存 `ImageCache`：App 一冷启动，900 个房间的头像+封面
/// 全部重下，一次几十 MB 的上行无关、但下行很浪费，弱网下卡片会长时间空白。
/// 现在落盘到 `<临时目录>/baolive_img/<sha1(url)>.img`，总量 20 MB 按最后访问
/// 时间淘汰；URL 里带签名的抖音图片会自然换 key，不会串图。
class BaoImageDiskCache {
  BaoImageDiskCache._();

  static final BaoImageDiskCache instance = BaoImageDiskCache._();

  /// 用户明确表示「不吝惜下行流量，按性能最好的来」：900 多间房的头像 +
  /// 封面（每张 30~120KB）全部落盘大约 100MB 上下，之前 20MB 的额度会
  /// 每轮刷新都淘汰一批、下次又要重下，反而更耗流量、卡片还闪白。
  static const int maxBytes = 256 * 1024 * 1024;
  static const int _trimEveryWrites = 40;

  final Map<String, Uint8List> _memory = <String, Uint8List>{};
  static const int _memoryEntries = 240;

  Directory? _dir;
  Future<Directory?>? _dirFuture;
  int _writes = 0;
  bool _trimming = false;

  Future<Directory?> _cacheDir() {
    return _dirFuture ??= () async {
      try {
        final tmp = await getTemporaryDirectory();
        final dir = Directory(
          '${tmp.path}${Platform.pathSeparator}baolive_img',
        );
        if (!await dir.exists()) await dir.create(recursive: true);
        _dir = dir;
        return dir;
      } catch (e) {
        AppLog.swallow('image', '准备图片缓存目录', e, level: AppLogLevel.debug);
        return null;
      }
    }();
  }

  String _fileName(String url) =>
      '${sha1.convert(url.codeUnits).toString()}.img';

  /// 命中返回字节；未命中返回 null（调用方负责下载并 [put]）。
  Future<Uint8List?> get(String url) async {
    final memo = _memory[url];
    if (memo != null) {
      // 刷新一下 LRU 顺序（Dart Map 保序：删了再插回到末尾）。
      _memory.remove(url);
      _memory[url] = memo;
      return memo;
    }
    final dir = _dir ?? await _cacheDir();
    if (dir == null) return null;
    final file = File('${dir.path}${Platform.pathSeparator}${_fileName(url)}');
    try {
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      // 碰一下 mtime，让 LRU 按"最近使用"而不是"最近写入"淘汰。
      unawaited(file.setLastModified(DateTime.now()).catchError((_) => file));
      _memoize(url, bytes);
      return bytes;
    } catch (e) {
      AppLog.swallow('image', '读取图片缓存', e, level: AppLogLevel.debug);
      return null;
    }
  }

  Future<void> put(String url, Uint8List bytes) async {
    if (bytes.isEmpty) return;
    _memoize(url, bytes);
    final dir = _dir ?? await _cacheDir();
    if (dir == null) return;
    final file = File('${dir.path}${Platform.pathSeparator}${_fileName(url)}');
    try {
      await file.writeAsBytes(bytes, flush: false);
    } catch (e) {
      AppLog.swallow('image', '写入图片缓存', e, level: AppLogLevel.debug);
      return;
    }
    if (++_writes % _trimEveryWrites == 0) unawaited(_trim(dir));
  }

  void _memoize(String url, Uint8List bytes) {
    _memory.remove(url);
    _memory[url] = bytes;
    while (_memory.length > _memoryEntries) {
      _memory.remove(_memory.keys.first);
    }
  }

  /// 超过 [maxBytes] 就按 mtime 从旧到新删，直到回到限额以内。
  Future<void> _trim(Directory dir) async {
    if (_trimming) return;
    _trimming = true;
    try {
      final files = <(File, int, DateTime)>[];
      var total = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        try {
          final stat = await entity.stat();
          total += stat.size;
          files.add((entity, stat.size, stat.modified));
        } catch (_) {
          // 单个文件 stat 失败（正被删/被占用）跳过即可。
        }
      }
      if (total <= maxBytes) return;
      files.sort((a, b) => a.$3.compareTo(b.$3));
      var removed = 0;
      for (final item in files) {
        if (total <= maxBytes) break;
        try {
          await item.$1.delete();
          total -= item.$2;
          removed++;
        } catch (_) {
          // 删不掉就跳过，下次再来。
        }
      }
      if (removed > 0) {
        AppLog.instance.debug('image', '图片缓存超限，淘汰 $removed 个文件');
      }
    } catch (e) {
      AppLog.swallow('image', '整理图片缓存', e, level: AppLogLevel.debug);
    } finally {
      _trimming = false;
    }
  }

  /// 供诊断页/设置页展示（不保证实时）。
  Future<int> currentBytes() async {
    final dir = _dir ?? await _cacheDir();
    if (dir == null) return 0;
    var total = 0;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        try {
          total += (await entity.stat()).size;
        } catch (_) {
          // ignore
        }
      }
    } catch (_) {
      // ignore
    }
    return total;
  }
}

/// 带磁盘缓存的网络图片 Provider（头像 / 封面专用）。
class BaoDiskImageProvider extends ImageProvider<BaoDiskImageProvider> {
  const BaoDiskImageProvider(
    this.url, {
    this.headers = const <String, String>{},
  });

  final String url;
  final Map<String, String> headers;

  @override
  Future<BaoDiskImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<BaoDiskImageProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    BaoDiskImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _load(key, decode),
      scale: 1.0,
      debugLabel: key.url,
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<ImageProvider>('Image provider', this),
      ],
    );
  }

  Future<ui.Codec> _load(
    BaoDiskImageProvider key,
    ImageDecoderCallback decode,
  ) async {
    final cache = BaoImageDiskCache.instance;
    var bytes = await cache.get(key.url);
    if (bytes == null) {
      bytes = await _download(key.url, key.headers);
      if (bytes == null) {
        throw StateError('图片下载失败：${key.url}');
      }
      unawaited(cache.put(key.url, bytes));
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  static Future<Uint8List?> _download(
    String url,
    Map<String, String> headers,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(url));
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final builder = BytesBuilder(copy: false);
      await for (final chunk in res.timeout(const Duration(seconds: 12))) {
        builder.add(chunk);
        // 头像/封面不该超过 4 MB，异常大的响应直接放弃，免得吃掉内存。
        if (builder.length > 4 * 1024 * 1024) return null;
      }
      return builder.takeBytes();
    } catch (e) {
      AppLog.swallow('image', '下载图片 $url', e, level: AppLogLevel.debug);
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 只按 URL 判等：headers 全 App 固定，不需要参与身份（参与反而让哈希不稳定）。
  @override
  bool operator ==(Object other) =>
      other is BaoDiskImageProvider && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
