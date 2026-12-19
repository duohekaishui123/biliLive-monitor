import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../models/baolive_models.dart';
import 'app_log.dart';

/// GET 响应的 ETag 缓存条目（正文与校验值一一对应）。
class _EtagEntry {
  const _EtagEntry({required this.etag, required this.body});
  final String etag;
  final String body;
}

/// 把 `/recorder/list` 一页的原文解析成房间列表。
///
/// 必须是顶层函数：`Isolate.run` 里只允许碰当前 isolate 可见的代码，
/// 且闭包捕获的 `text` 是不可变 String，跨 isolate 传输安全。
({List<RecorderItem> items, int? total}) parseRecorderPageText(String text) {
  dynamic raw;
  try {
    raw = jsonDecode(text);
  } catch (_) {
    // 以前这里静默返回空列表：一段被截断、被 gzip 二次压缩、或者干脆是
    // HTML（代理/端口填错）的响应，会被当成“服务端没有房间”，首页就只剩
    // “还没有直播间”。现在抛出，让上层把“响应不是 JSON + 字节数”显示出来。
    throw FormatException('房间列表响应不是 JSON（${text.length} 字节）');
  }
  dynamic payload = raw;
  if (raw is Map && raw.containsKey('payload')) payload = raw['payload'];

  var list = const <dynamic>[];
  int? total;
  if (payload is Map) {
    final data = payload['data'];
    if (data is List) list = data;
    // 服务端把总数放在 `payload.pagination.total`；读 `payload['total']`
    // 一律为 null，早退条件会失效。
    final pagination = payload['pagination'];
    final rawTotal = pagination is Map
        ? pagination['total']
        : (payload['total'] ?? payload['count']);
    if (rawTotal is num) {
      total = rawTotal.toInt();
    } else if (rawTotal is String) {
      total = int.tryParse(rawTotal);
    }
  } else if (payload is List) {
    list = payload;
  }

  final items = <RecorderItem>[];
  for (final item in list) {
    if (item is Map) {
      items.add(RecorderItem.fromJson(Map<String, dynamic>.from(item)));
    }
  }
  return (items: items, total: total);
}

/// 在后台 isolate 里解析 `/recorder/list` 的一页原文。
///
/// 必须是**顶层函数**。之前在实例方法里直接写
/// `Isolate.run(() => parseRecorderPageText(text))`，Dart 会把闭包的上下文
/// 连同 `this` 一起打包进 isolate 消息，而 `BaoLiveApiClient` 持有
/// `HttpClient`（内部有 `_Future`），`_Future` 不允许跨 isolate 发送，于是
/// 每一次刷新都先抛
/// `Illegal argument in isolate message: object is unsendable`
/// 再走降级——1.2.9 及以前没有降级，异常直接把整页列表变成空，
/// 首页就显示“还没有直播间”。放在顶层后，闭包只捕获一个 String 参数，
/// 消息里没有 `this`，isolate 才能真正跑起来。
Future<({List<RecorderItem> items, int? total})> parseRecorderPageInBackground(
  String text,
) {
  return Isolate.run(() => parseRecorderPageText(text));
}

class ApiAuthException implements Exception {
  const ApiAuthException([this.message = '访问密码不对或已失效']);
  final String message;
  @override
  String toString() => message;
}

class ApiEndpointException implements Exception {
  const ApiEndpointException(this.message, {this.statusCode});
  final String message;

  /// HTTP 状态码（本地连接失败/超时时为 null）。调用方可据此区分
  /// “服务端明确拒绝”（400/422）和“接口不可用”（404/超时）。
  final int? statusCode;
  @override
  String toString() => message;
}

/// 批量解析的一条结果，对齐服务端 `batchResolveChannel` 的 `results[i]`：
/// `{url, success, data(完整房间配置), error}`。
class BatchResolveEntry {
  const BatchResolveEntry({
    required this.url,
    required this.success,
    this.config,
    this.error,
  });

  final String url;
  final bool success;
  final Map<String, dynamic>? config;
  final String? error;
}

class VersionCheckResult {
  const VersionCheckResult({
    required this.version,
    required this.latencyMs,
    required this.normalizedHost,
  });

  final String version;
  final int latencyMs;
  final String normalizedHost;
}

/// Pure Dart REST client speaking 100% native `renmu123/biliLive-tools` `:18010` protocol.
class BaoLiveApiClient {
  BaoLiveApiClient({this.onUnauthorized});

  final void Function()? onUnauthorized;

  String _baseUrl = '';
  String _passkey = '';

  /// 最近一次 HTTP 往返的状态码/字节数。只用于把“列表为空”这类故障
  /// 写成用户看得懂的一句话（“HTTP 200，612886 字节，total=918”），
  /// 而不是把异常吞掉、界面只显示“还没有直播间”。
  int? lastHttpStatus;
  int? lastHttpBytes;
  String? lastHttpPath;

  /// 本次运行里已经尝试过"补全头像/标题"的房间（成功失败都算）。
  /// 之前每次重连都会重新挑 6 个空白房各打一次上游，同一批房间被反复请求。
  final Set<String> _enrichedIds = <String>{};

  /// GET 响应的弱 ETag 缓存（key 为含 query 的 path）。单个响应最多 4MB，
  /// 总量上限 8MB，超了清空重建——只是省流量的加速层，丢了不影响正确性。
  final Map<String, _EtagEntry> _etagCache = <String, _EtagEntry>{};
  static const int _maxEtagBody = 4 * 1024 * 1024;
  static const int _maxEtagTotal = 8 * 1024 * 1024;

  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8);

  String get baseUrl => _baseUrl;
  String get passkey => _passkey;
  Map<String, String> get authHeaders => {
    if (_passkey.isNotEmpty) 'Authorization': _passkey,
  };
  bool get isConfigured => _baseUrl.isNotEmpty && _passkey.isNotEmpty;

  void configure({required String baseUrl, required String passkey}) {
    final next = normalizeHost(baseUrl);
    final nextKey = passkey.trim();
    // 换服务器或换密钥后旧 ETag 不再代表「同一份资源」，必须作废，
    // 否则 A 机器的 304 会把 B 机器的列表顶掉。
    if (next != _baseUrl || nextKey != _passkey) {
      _etagCache.clear();
      _enrichedIds.clear();
    }
    _baseUrl = next;
    _passkey = nextKey;
  }

  void _storeEtag(String key, String etag, String body) {
    var total = 0;
    for (final entry in _etagCache.values) {
      total += entry.body.length;
    }
    if (total + body.length > _maxEtagTotal) _etagCache.clear();
    _etagCache[key] = _EtagEntry(etag: etag, body: body);
  }

  static String normalizeHost(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      s = 'http://$s';
    }
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    // Bare IPv4 without a port: biliLive-tools listens on 18010 by default.
    final m = RegExp(r'^http://(\d{1,3}(?:\.\d{1,3}){3})(/.*)?$').firstMatch(s);
    if (m != null) {
      s = 'http://${m.group(1)}:18010${m.group(2) ?? ''}';
    }
    return s;
  }

  /// Grey hint shown after what the user typed (":18010" for a bare IPv4).
  static String portHintFor(String raw) {
    final t = raw.trim();
    if (t.startsWith('https://')) return '';
    final s = t.replaceFirst('http://', '');
    return RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$').hasMatch(s) ? ':18010' : '';
  }

  /// Exact replica of `Login/index.vue` `commonApi.versionTest(api, key)`.
  Future<VersionCheckResult> testConnection({
    required String hostInput,
    required String keyInput,
  }) async {
    final normalized = normalizeHost(hostInput);
    final key = keyInput.trim();
    if (normalized.isEmpty || key.isEmpty) {
      throw const ApiEndpointException('请填写地址和访问密码');
    }

    final uri = Uri.tryParse('$normalized/common/version');
    if (uri == null || !uri.hasAuthority) {
      throw const ApiEndpointException('服务器地址格式有误');
    }

    final sw = Stopwatch()..start();
    try {
      final req = await _http.getUrl(uri);
      req.headers.set('Authorization', key);
      req.headers.set('Accept', 'application/json, text/plain, */*');
      final res = await req.close().timeout(const Duration(seconds: 8));
      // `close()` only covers the response headers: a stalled body needs its
      // own timeout or the whole login flow hangs forever.
      final body = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 8));
      sw.stop();

      if (res.statusCode == 401 || res.statusCode == 403) {
        throw const ApiAuthException('访问密码不对');
      }
      if (body.contains('id="app"') || body.contains('<!DOCTYPE html')) {
        throw const ApiEndpointException('请填写 18010 接口地址，勿填 3000 网页端口');
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw ApiEndpointException('服务器返回异常 (${res.statusCode})');
      }

      var ver = body.trim();
      if (ver.startsWith('"') && ver.endsWith('"') && ver.length >= 2) {
        ver = ver.substring(1, ver.length - 1);
      }
      return VersionCheckResult(
        version: ver.isEmpty ? 'unknown' : ver,
        latencyMs: sw.elapsedMilliseconds.clamp(1, 9999),
        normalizedHost: normalized,
      );
    } on ApiAuthException {
      rethrow;
    } on ApiEndpointException {
      rethrow;
    } on TimeoutException {
      throw const ApiEndpointException('连接超时');
    } catch (_) {
      throw const ApiEndpointException('无法连接服务器');
    }
  }

  Future<dynamic> request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? jsonBody,
    bool suppressAuthRedirect = false,
    Duration timeout = const Duration(seconds: 12),
  }) {
    return _request(
      method,
      path,
      query: query,
      jsonBody: jsonBody,
      suppressAuthRedirect: suppressAuthRedirect,
      timeout: timeout,
    );
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? jsonBody,
    bool suppressAuthRedirect = false,
    Duration timeout = const Duration(seconds: 12),
    bool returnText = false,
  }) async {
    if (_baseUrl.isEmpty) {
      throw const ApiEndpointException('未配置服务器地址');
    }
    var uri = Uri.parse('$_baseUrl$path');
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: query);
    }

    final loggedPath = (query == null || query.isEmpty)
        ? path
        : '$path?${query.entries.map((e) => '${e.key}=${e.value}').join('&')}';
    final sw = Stopwatch()..start();

    try {
      final req = await _http.openUrl(method, uri);
      if (_passkey.isNotEmpty) {
        req.headers.set('Authorization', _passkey);
      }
      req.headers.set('Accept', 'application/json, text/plain, */*');

      // 条件请求：`/recorder/list` 空闲时内容一个字节都不变，但 25 秒一次
      // 全量 597KB 仍要走完链路（实测移动网络下约 2GB/天）。Express 默认对
      // JSON 响应带弱 ETag，这里回传 If-None-Match，304 便只有响应头。
      final etagKey = method == 'GET' ? loggedPath : null;
      final cachedEtag = etagKey == null ? null : _etagCache[etagKey];
      if (cachedEtag != null) {
        req.headers.set('If-None-Match', cachedEtag.etag);
      }

      if (jsonBody != null) {
        final encoded = utf8.encode(jsonEncode(jsonBody));
        req.headers.contentType = ContentType.json;
        req.contentLength = encoded.length;
        req.add(encoded);
      }

      final res = await req.close().timeout(timeout);
      // Without this, a server that sends headers then stalls the body leaves
      // `refreshAll` awaiting forever (`_refreshing` stuck on true).
      final text = await res.transform(utf8.decoder).join().timeout(timeout);

      // 记下这一跳的原始事实，故障时能直接说清楚“请求到了、回了什么”。
      lastHttpStatus = res.statusCode;
      lastHttpBytes = text.length;
      lastHttpPath = loggedPath;

      AppLog.instance.http(
        method: method,
        path: loggedPath,
        status: res.statusCode,
        elapsedMs: sw.elapsedMilliseconds,
        bytes: text.length,
        note: res.statusCode >= 400 && text.isNotEmpty && text.length <= 160
            ? text.trim().replaceAll('\n', ' ')
            : null,
      );

      if (res.statusCode == 304 && cachedEtag != null) {
        // 304 没有正文：直接复用上次的原文，避免再走一遍 jsonDecode。
        if (returnText) return cachedEtag.body;
        try {
          return jsonDecode(cachedEtag.body);
        } catch (_) {
          return cachedEtag.body;
        }
      }

      if (res.statusCode == 401 || res.statusCode == 403) {
        if (!suppressAuthRedirect) onUnauthorized?.call();
        throw const ApiAuthException();
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw ApiEndpointException(
          text.isNotEmpty && text.length < 120
              ? text
              : '请求失败 (${res.statusCode})',
          statusCode: res.statusCode,
        );
      }
      if (etagKey != null && res.statusCode == 200) {
        final etag = res.headers.value('etag');
        if (etag != null && etag.isNotEmpty && text.length <= _maxEtagBody) {
          _storeEtag(etagKey, etag, text);
        }
      }
      if (text.trim().isEmpty) return null;
      if (returnText) return text;
      try {
        return jsonDecode(text);
      } catch (_) {
        return text.trim();
      }
    } on ApiAuthException {
      rethrow;
    } on ApiEndpointException {
      rethrow;
    } on TimeoutException {
      AppLog.instance.error(
        'http',
        '$method $loggedPath 超时 (${sw.elapsedMilliseconds}ms)',
      );
      rethrow;
    } catch (e) {
      AppLog.instance.error(
        'http',
        '$method $loggedPath 失败 (${sw.elapsedMilliseconds}ms)',
        e,
      );
      rethrow;
    }
  }

  /// Streams a server asset to a local file without buffering a whole video in
  /// memory. The response-header timeout is finite; the body is intentionally
  /// allowed to run for large recordings.
  ///
  /// Downloads are resumable: the first attempt writes `<name>.part`, and a
  /// retry sends `Range: bytes=<already>-` so a 2 GB recording that dies at 90%
  /// no longer restarts from zero (`videoFile.ts` answers 206 correctly).
  /// The finished byte count is compared with the server's Content-Length, so a
  /// silently truncated file never gets renamed into place.
  Future<void> downloadToFile(
    String path,
    File destination, {
    Map<String, String>? query,
    void Function(int received, int total)? onProgress,
  }) async {
    if (_baseUrl.isEmpty) {
      throw const ApiEndpointException('未配置服务器地址');
    }
    var uri = Uri.parse('$_baseUrl$path');
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: query);
    }

    await destination.parent.create(recursive: true);
    // 顺手清掉这个目录里超过 3 天的 `.part`：正常完成的下载会被 rename 走，
    // 留下的都是放弃的任务，长期不清理会越攒越大。
    await pruneStalePartFiles(destination.parent);
    final partial = File('${destination.path}.part');
    var resumeFrom = 0;
    if (await partial.exists()) {
      resumeFrom = await partial.length();
    }

    final sw = Stopwatch()..start();
    final req = await _http.getUrl(uri);
    if (_passkey.isNotEmpty) req.headers.set('Authorization', _passkey);
    if (resumeFrom > 0) {
      req.headers.set('Range', 'bytes=$resumeFrom-');
    }

    HttpClientResponse res;
    try {
      res = await req.close().timeout(const Duration(seconds: 30));
    } catch (e) {
      AppLog.instance.error('download', '连接失败 $path', e);
      rethrow;
    }

    // 416 means the partial file already covers the whole resource.
    if (res.statusCode == 416 && resumeFrom > 0) {
      await res.drain<void>();
      await _commitDownload(partial, destination);
      AppLog.instance.info('download', '已存在完整分片，直接落盘 ${destination.path}');
      return;
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      onUnauthorized?.call();
      await res.drain<void>();
      AppLog.instance.error('download', '鉴权失败 $path -> ${res.statusCode}');
      throw const ApiAuthException();
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final text = await res.transform(utf8.decoder).join();
      AppLog.instance.error(
        'download',
        '下载失败 $path -> ${res.statusCode}',
        text,
      );
      throw ApiEndpointException(
        text.isNotEmpty && text.length < 180
            ? text
            : '下载失败 (${res.statusCode})',
      );
    }

    final append = res.statusCode == 206 && resumeFrom > 0;
    final sink = partial.openWrite(
      mode: append ? FileMode.append : FileMode.write,
    );
    var received = append ? resumeFrom : 0;
    final bodyBytes = res.contentLength;
    final total = bodyBytes > 0 ? received + bodyBytes : -1;

    try {
      await for (final chunk in res) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
    } on FileSystemException catch (e) {
      await _closeQuietly(sink);
      // Keep `.part` so the next attempt resumes instead of restarting.
      final isFull = e.osError?.errorCode == 28; // ENOSPC
      AppLog.instance.error(
        'download',
        isFull ? '本地空间不足，已保留断点 $path' : '写入失败 $path',
        e,
      );
      throw ApiEndpointException(isFull ? '本地存储空间不足，已保留断点，清理后可续传' : '写入文件失败');
    } catch (e) {
      await _closeQuietly(sink);
      AppLog.instance.error('download', '传输中断 $path（已保留断点）', e);
      rethrow;
    }

    if (total > 0 && received != total) {
      AppLog.instance.error(
        'download',
        '字节数不符 $path：收到 $received / 期望 $total（已保留断点）',
      );
      throw ApiEndpointException('下载不完整（$received/$total 字节），可重试续传');
    }

    await _commitDownload(partial, destination);
    AppLog.instance.http(
      method: 'GET',
      path: path,
      status: res.statusCode,
      elapsedMs: sw.elapsedMilliseconds,
      bytes: received,
      note: append ? '续传自 $resumeFrom' : null,
    );
  }

  Future<void> _closeQuietly(IOSink sink) async {
    try {
      await sink.flush();
    } catch (e) {
      AppLog.swallow('download', '冲刷下载流', e, level: AppLogLevel.debug);
    }
    try {
      await sink.close();
    } catch (e) {
      AppLog.swallow('download', '关闭下载流', e, level: AppLogLevel.debug);
    }
  }

  /// Moves the finished `.part` over the destination only once nothing else can
  /// fail, so a crash never leaves a half-written file at the real path.
  Future<void> _commitDownload(File partial, File destination) async {
    if (await destination.exists()) {
      await destination.delete();
    }
    await partial.rename(destination.path);
  }

  /// Native multipart upload used by configuration import and cover upload.
  Future<dynamic> uploadFile(
    String path,
    String filePath, {
    String field = 'file',
    Duration timeout = const Duration(minutes: 2),
  }) async {
    if (_baseUrl.isEmpty) {
      throw const ApiEndpointException('未配置服务器地址');
    }
    final file = File(filePath);
    if (!await file.exists()) {
      throw const ApiEndpointException('所选文件不存在');
    }
    final bytes = await file.readAsBytes();
    final boundary = 'baolive-${DateTime.now().microsecondsSinceEpoch}';
    final name = file.uri.pathSegments.isEmpty
        ? 'upload.bin'
        : file.uri.pathSegments.last;
    final body = BytesBuilder(copy: false)
      ..add(utf8.encode('--$boundary\r\n'))
      ..add(
        utf8.encode(
          'Content-Disposition: form-data; name="$field"; filename="$name"\r\n'
          'Content-Type: application/octet-stream\r\n\r\n',
        ),
      )
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));

    final req = await _http.openUrl('POST', Uri.parse('$_baseUrl$path'));
    if (_passkey.isNotEmpty) req.headers.set('Authorization', _passkey);
    req.headers.set('Content-Type', 'multipart/form-data; boundary=$boundary');
    req.contentLength = body.length;
    req.add(body.takeBytes());
    final res = await req.close().timeout(timeout);
    final text = await res.transform(utf8.decoder).join().timeout(timeout);
    if (res.statusCode == 401 || res.statusCode == 403) {
      onUnauthorized?.call();
      throw const ApiAuthException();
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiEndpointException(
        text.isNotEmpty && text.length < 180
            ? text
            : '上传失败 (${res.statusCode})',
      );
    }
    if (text.trim().isEmpty) return null;
    try {
      return jsonDecode(text);
    } catch (_) {
      return text.trim();
    }
  }

  // ---------------------------------------------------------------------------
  // Common & Health Endpoints
  // ---------------------------------------------------------------------------

  Future<(String, int)> pingVersion() async {
    final sw = Stopwatch()..start();
    final data = await _request('GET', '/common/version');
    sw.stop();
    return (data?.toString() ?? '', sw.elapsedMilliseconds.clamp(1, 9999));
  }

  Future<DiskSpaceInfo?> getDiskSpace() async {
    final data = await _request('GET', '/common/diskSpace');
    if (data is Map<String, dynamic>) {
      return DiskSpaceInfo.fromJson(data);
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> testWebhook() async {
    final data = await _request('POST', '/common/testWebhook');
    if (data is List) {
      return data.whereType<Map<String, dynamic>>().toList();
    }
    return const [];
  }

  Future<void> handleWebhook(List<String> ids) async {
    await _request(
      'POST',
      '/common/handleWebhook',
      jsonBody: {
        'data': ids.map((id) => {'id': id}).toList(),
      },
    );
  }

  Future<String?> whyUploadFailed(String roomId) async {
    final data = await _request(
      'GET',
      '/common/whyUploadFailed',
      query: {'roomId': roomId},
    );
    if (data == null) return null;
    if (data is Map) {
      return (data['reason'] ?? data['message'] ?? data.toString()).toString();
    }
    final s = data.toString().trim();
    return s.isEmpty ? null : s;
  }

  // ---------------------------------------------------------------------------
  // Recorder Endpoints (`/recorder/*` wraps response in `{ payload: ... }`)
  // ---------------------------------------------------------------------------

  dynamic _unwrapPayload(dynamic raw) {
    if (raw is Map<String, dynamic> && raw.containsKey('payload')) {
      return raw['payload'];
    }
    return raw;
  }

  Future<List<RecorderItem>> getRecorders({bool enrichMissing = false}) async {
    // `/recorder/list` is paginated: reading only page 1 silently dropped every
    // room past the 100th. Walk the pages until the server stops returning a
    // full page (with an id-based guard in case the server ignores `page`).
    // Pull a whole page in one round trip: 900+ rooms at pageSize=100 meant ten
    // serial requests per 12 s tick (measured 711 ms), while one pageSize=1000
    // call returns the same payload in ~69 ms.
    const pageSize = 1000;
    final items = <RecorderItem>[];
    final seenIds = <String>{};
    int? serverTotal;
    for (var page = 1; page <= 20; page++) {
      final rawText = await _request(
        'GET',
        '/recorder/list',
        query: {'page': '$page', 'pageSize': '$pageSize'},
        // 一页 917 间实测 612KB：弱网/移动网络下 12s 默认超时会把整页丢掉，
        // 首页就会显示“还没有直播间”。列表给足 40s。
        timeout: const Duration(seconds: 40),
        // 原文交给 isolate 解析：900 个房间的 jsonDecode + fromJson 放在
        // 主 isolate 上会顶掉一两帧（实测首屏 200ms+），而这段纯 CPU 活
        // 正好适合后台跑。
        returnText: true,
      );
      final text = rawText is String ? rawText : '';
      ({List<RecorderItem> items, int? total}) parsed;
      if (text.isEmpty) {
        parsed = (items: const <RecorderItem>[], total: null);
      } else {
        try {
          parsed = await parseRecorderPageInBackground(text);
        } catch (e) {
          // 低内存机型上 spawn isolate 可能直接失败，之前会连带整页列表
          // 变空（表现就是“直播间全没了”）。这里降级到主 isolate 解析：
          // 600KB 大约 200ms，宁可掉几帧，也不能让房间消失。
          AppLog.swallow(
            'list',
            '后台解析失败，回退主 isolate',
            e,
            level: AppLogLevel.warn,
          );
          parsed = parseRecorderPageText(text);
        }
      }
      final batch = parsed.items;
      final total = parsed.total;
      if (total != null) serverTotal = total;
      final fresh = batch.where((r) => seenIds.add(r.id)).toList();
      items.addAll(fresh);
      if (batch.length < pageSize || fresh.isEmpty) break;
      if (total != null && items.length >= total) break;
    }

    // 一条房间都没解析出来时，只有 `total=0` 才算“服务端真的没有房间”；
    // 其它情况（total 未知＝响应结构不对/被截断，total>0＝解析丢了数据）
    // 都必须抛出去，让界面显示“读取失败 + 具体哪一步”，而不是骗用户说
    // “还没有直播间”。旧逻辑对这两种情况一律静默返回空列表，房间就“全没了”。
    if (items.isEmpty && serverTotal != 0) {
      final status = lastHttpStatus ?? '无响应';
      final bytes = lastHttpBytes ?? 0;
      final totalText = serverTotal == null ? '未取到' : '$serverTotal';
      throw ApiEndpointException(
        '未解析到房间（HTTP $status，$bytes 字节，服务端 total=$totalText）',
      );
    }

    // `/recorder/manager/live-info` 在 biliLive-tools 上没有缓存：电脑端
    // `services/recorder.ts` 的 getLiveInfo 会用 `Promise.all` 把所有入参房间
    // 同时向上游（抖音/B站）真实请求一遍，既不节流也不复用监控结果。
    // 以前这里整批调用，等于在电脑端监控之外又打一记“全房间并发脉冲”，
    // 两边撞在一起时一批房间会同时被平台风控（例如抖音 status_code 444）。
    // 现在只读 `/recorder/list` 的服务端内存快照（已含 living/owner/封面），
    // 仅首次连上时逐个补齐少量“空白”房间，且每次之间留间隔，不做批量请求。
    if (enrichMissing && items.isNotEmpty) {
      const maxEnrich = 6;
      final need = items
          .where(
            (r) =>
                !_enrichedIds.contains(r.id) &&
                r.avatarUrl == null &&
                r.coverUrl == null &&
                r.roomTitle.isEmpty,
          )
          .take(maxEnrich)
          .toList();
      for (final r in need) {
        _enrichedIds.add(r.id);
        try {
          final info = await refreshLiveInfo(r.id);
          final idx = items.indexOf(r);
          if (info != null && idx >= 0) {
            final owner = (info['owner'] ?? '').toString().trim();
            final title = (info['title'] ?? '').toString().trim();
            final rawAvatar = (info['avatar'] ?? '').toString().trim();
            final rawCover = (info['cover'] ?? '').toString().trim();
            items[idx] = r.copyWith(
              ownerName: (r.ownerName.startsWith('直播间 ') && owner.isNotEmpty)
                  ? owner
                  : null,
              roomTitle: r.roomTitle.isEmpty && title.isNotEmpty ? title : null,
              living: info['living'] == true ? true : null,
              avatarUrl: rawAvatar.startsWith('http') ? rawAvatar : null,
              coverUrl: rawCover.startsWith('http') ? rawCover : null,
            );
          }
        } catch (e) {
          // 单房补全失败不影响整页列表，但要能在客户端日志里看到是哪一间。
          AppLog.swallow(
            'list',
            '补全房间 ${r.id} 的头像/标题',
            e,
            level: AppLogLevel.debug,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
    }
    return items;
  }

  /// 清理 [dir] 里超过 [maxAge] 的 `.part` 断点文件，返回删掉的数量。
  static Future<int> pruneStalePartFiles(
    Directory dir, {
    Duration maxAge = const Duration(days: 3),
  }) async {
    var removed = 0;
    try {
      if (!await dir.exists()) return 0;
      final cutoff = DateTime.now().subtract(maxAge);
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File || !entity.path.endsWith('.part')) continue;
        try {
          final stat = await entity.stat();
          if (stat.modified.isAfter(cutoff)) continue;
          await entity.delete();
          removed++;
        } catch (e) {
          AppLog.swallow(
            'download',
            '清理断点文件 ${entity.path}',
            e,
            level: AppLogLevel.debug,
          );
        }
      }
    } catch (e) {
      AppLog.swallow(
        'download',
        '扫描断点目录 ${dir.path}',
        e,
        level: AppLogLevel.debug,
      );
    }
    if (removed > 0) {
      AppLog.instance.info('download', '清理了 $removed 个过期断点文件');
    }
    return removed;
  }

  Future<Map<String, dynamic>> getRecorderConfig(String id) async {
    final raw = await _request('GET', '/recorder/$id');
    final payload = _unwrapPayload(raw);
    if (payload is Map<String, dynamic>) return payload;
    return const {};
  }

  /// 桌面端完整配置（`GET /config`），用于读取 `recorder` 全局录制配置，
  /// 让房间设置里「全局」跟随的字段展示真实生效值，并与电脑端保持一致。
  Future<Map<String, dynamic>> getAppConfig() async {
    final raw = await _request('GET', '/config');
    if (raw is Map<String, dynamic>) return raw;
    return const {};
  }

  Future<void> startRecord(String id) async {
    await _request('POST', '/recorder/$id/start', jsonBody: {'id': id});
  }

  /// 停止录制（`POST /recorder/:id/stop`）。
  ///
  /// 电脑端卡片上的「停止录制」就是打这个接口。手机端曾经把开始/停止入口
  /// 整个删掉，导致用户在自动录制出错时没法手动收尾，现在按电脑端行为补回。
  Future<void> stopRecord(String id) async {
    await _request('POST', '/recorder/$id/stop', jsonBody: {'id': id});
  }

  /// 解析直播间链接 → 添加房间所需的**完整配置**
  /// （`GET /recorder/manager/resolve`）。
  ///
  /// 电脑端添加弹窗走的就是这条：服务端返回一份 `defaultRecordConfig`
  /// 补齐后的全量配置，含 providerId / channelId / remarks / uid /
  /// extra.avatar。手机端从这里起步，字段和电脑端添加出来的一模一样。
  Future<Map<String, dynamic>?> resolveRecorderConfig(String url) async {
    final raw = await _request(
      'GET',
      '/recorder/manager/resolve',
      query: {'url': url},
    );
    final payload = _unwrapPayload(raw);
    if (payload is Map<String, dynamic>) {
      final channelId = (payload['channelId'] ?? '').toString().trim();
      if (channelId.isEmpty) return null;
      return payload;
    }
    return null;
  }

  /// 批量解析直播间链接（`POST /recorder/manager/batchResolveChannel`）。
  ///
  /// 服务端逐条调用 `resolve()`，**每条最多 20 个**，返回
  /// `{results: [{url, success, data(完整配置), error}], successCount, failedCount}`。
  /// 电脑端「批量添加」就是拿 `data` 直接 add，不再二次解析。
  Future<List<BatchResolveEntry>> batchResolveRecorderConfigs(
    List<String> urls,
  ) async {
    if (urls.isEmpty) return const <BatchResolveEntry>[];
    final raw = await _request(
      'POST',
      '/recorder/manager/batchResolveChannel',
      jsonBody: {'channelURLs': urls},
    );
    final payload = _unwrapPayload(raw);
    final results = payload is Map<String, dynamic> ? payload['results'] : null;
    if (results is! List) return const <BatchResolveEntry>[];
    final out = <BatchResolveEntry>[];
    for (final item in results) {
      if (item is! Map) continue;
      final map = item.map((k, v) => MapEntry(k.toString(), v));
      final data = map['data'];
      out.add(
        BatchResolveEntry(
          url: (map['url'] ?? '').toString(),
          success: map['success'] == true && data is Map,
          config: data is Map
              ? data.map((k, v) => MapEntry(k.toString(), v))
              : null,
          error: map['error']?.toString(),
        ),
      );
    }
    return out;
  }

  /// 单房间的**内存快照**（`GET /recorder/:id/info`）。
  ///
  /// 和 `refreshLiveInfo` 的区别很关键：`manager/live-info` 会向上游平台真的
  /// 发一次请求（且不带 `api`，恒走 web），而这条只是把服务端 `recorderToClient`
  /// 里的现值读出来，毫秒级、零上游请求。卡片上的「刷新」应当走这里。
  Future<Map<String, dynamic>?> getRecorderInfoLite(String id) async {
    final raw = await _request('GET', '/recorder/$id/info');
    final payload = _unwrapPayload(raw);
    if (payload is Map<String, dynamic>) return payload;
    return null;
  }

  /// 切割当前录制文件（仅录播姬 / mesio 引擎支持）。
  Future<void> cutRecord(String id) async {
    await _request('POST', '/recorder/$id/cut', jsonBody: {'id': id});
  }

  /// 更新房间配置（`PUT /recorder/:id`）。
  ///
  /// 电脑端房间设置面板改任何一项走的就是这条；服务端只 pick 白名单字段
  /// （remarks / disableAutoCheck / onlyAudio / quality / videoFormat /
  /// convert2Mp4 / sendToWebhook / weight / liveStartNotification …），
  /// 白名单外的 key 会被静默忽略，不会报错。
  Future<Map<String, dynamic>> updateRecorder(
    String id,
    Map<String, dynamic> patch,
  ) async {
    if (patch.isEmpty) return const {};
    final raw = await _request('PUT', '/recorder/$id', jsonBody: patch);
    final payload = _unwrapPayload(raw);
    if (payload is Map<String, dynamic>) return payload;
    return const {};
  }

  /// 删除直播间，`removeHistory` 为 `true` 时同时删除录制历史。
  Future<void> removeRecorder(String id, {bool removeHistory = false}) async {
    await _request(
      'DELETE',
      '/recorder/$id',
      query: {'removeHistory': '$removeHistory'},
    );
  }

  /// 最近录制文件所在目录（服务器本机路径）。
  Future<String?> getRecentRecordFolder(String id) async {
    final raw = await _request('GET', '/recorder/$id/recent-record-folder');
    final payload = _unwrapPayload(raw);
    if (payload is String) {
      final text = payload.trim();
      return text.isEmpty ? null : text;
    }
    if (payload is Map) {
      // 服务端返回 `{ folderPath: "..." }`。
      final text =
          (payload['folderPath'] ?? payload['path'] ?? payload['folder'] ?? '')
              .toString()
              .trim();
      return text.isEmpty ? null : text;
    }
    return null;
  }

  /// 写入直播间配置：在服务端全量配置上覆盖 [patch] 后整体 PUT，
  /// 避免丢字段（服务端 PUT 为覆盖式）。
  ///
  /// 注意：房间级的值只有在 `noGlobalFollowFields` 里出现该字段时才会生效，
  /// 仅改开关类字段时同样要把对应 key 一起提交。
  Future<void> updateRecorderConfig(
    String id,
    Map<String, dynamic> patch,
  ) async {
    final current = Map<String, dynamic>.from(await getRecorderConfig(id));
    current['id'] = id;
    current.addAll(patch);
    await _request('PUT', '/recorder/$id', jsonBody: current);
  }

  /// 整体写入直播间配置（对齐桌面端 `recorderApi.update(id, { id, ...config })`）。
  ///
  /// [body] 由调用方组装，须包含 `noGlobalFollowFields`，否则服务端会继续
  /// 按全局配置取值——这正是“安卓端改了、电脑端没反应”的根因。
  Future<void> putRecorderConfig(String id, Map<String, dynamic> body) async {
    final payload = Map<String, dynamic>.from(body)..['id'] = id;
    await _request('PUT', '/recorder/$id', jsonBody: payload);
  }

  /// 强制刷新单个直播间的直播信息（是否开播、标题、封面等）。
  Future<Map<String, dynamic>?> refreshLiveInfo(String id) async {
    final raw = await _request(
      'POST',
      '/recorder/manager/live-info',
      jsonBody: {
        'ids': [id],
        'forceRequest': true,
      },
    );
    final payload = _unwrapPayload(raw);
    if (payload is List && payload.isNotEmpty) {
      final first = payload.first;
      if (first is Map<String, dynamic>) return first;
    }
    return null;
  }

  Future<void> updateRecorderSettings({
    required String id,
    bool? autoRecord,
    bool? onlyAudio,
    bool? startNotify,
    bool? endNotify,
  }) async {
    final current = Map<String, dynamic>.from(await getRecorderConfig(id));
    current['id'] = id;
    if (autoRecord != null) {
      current['disableAutoCheck'] = !autoRecord;
    }
    if (onlyAudio != null) {
      current['onlyAudio'] = onlyAudio;
    }
    // Only touch the switch the user actually changed: writing one shared
    // `notifyEnabled` used to clobber the server-side 下播提醒 setting.
    if (startNotify != null) {
      current['liveStartNotification'] = startNotify;
    }
    if (endNotify != null) {
      current['liveEndNotification'] = endNotify;
    }
    await _request('PUT', '/recorder/$id', jsonBody: current);
  }

  Future<String?> getLiveStreamUrl(String id) async {
    final raw = await _request('POST', '/recorder/$id/stream');
    final payload = _unwrapPayload(raw);
    if (payload is Map<String, dynamic>) {
      final u = payload['url']?.toString();
      if (u != null && u.isNotEmpty) {
        if (u.startsWith('http://') || u.startsWith('https://')) return u;
        return '$_baseUrl${u.startsWith('/') ? '' : '/'}$u';
      }
    }
    return null;
  }

  Future<ResolvedChannel?> resolveChannel(String url) async {
    final raw = await _request(
      'GET',
      '/recorder/manager/resolve-channel',
      query: {'url': url},
    );
    final payload = _unwrapPayload(raw);
    if (payload is Map<String, dynamic> &&
        (payload['channelId']?.toString().isNotEmpty ?? false)) {
      return ResolvedChannel.fromJson(payload, url);
    }
    return null;
  }

  /// 添加直播间。
  ///
  /// [config] 是**完整**房间配置：由 `resolveRecorderConfig()` 从电脑端
  /// `/recorder/manager/resolve` 拿到的全量对象，加上用户改过的字段和
  /// `noGlobalFollowFields`。电脑端 addModal 提交的就是这一份，所以两端
  /// 添加出来的房间字段完全一致（含 extra.avatar / extra.createTimestamp）。
  /// 由平台 + 房间号拼出直播间地址，供补全配置时再要一次 resolve。
  static String? liveUrlFor(String providerId, String channelId) {
    final pid = providerId.toLowerCase();
    final id = channelId.trim();
    if (id.isEmpty) return null;
    if (pid.contains('douyin')) return 'https://live.douyin.com/$id';
    if (pid.contains('bili')) return 'https://live.bilibili.com/$id';
    if (pid.contains('douyu')) return 'https://www.douyu.com/$id';
    if (pid.contains('huya')) return 'https://www.huya.com/$id';
    if (pid.contains('tiktok')) return 'https://www.tiktok.com/@$id/live';
    return null;
  }

  Future<void> addRecorder(Map<String, dynamic> config) async {
    final body = Map<String, dynamic>.from(config)
      ..remove('id')
      ..remove('liveInfo')
      ..remove('recordHandle')
      ..remove('state')
      ..remove('usedSource')
      ..remove('usedStream')
      ..remove('tempStopIntervalCheck');

    var extraMap = <String, dynamic>{};
    final rawExtra = body['extra'];
    if (rawExtra is Map) {
      extraMap = rawExtra.map((k, v) => MapEntry(k.toString(), v));
    }

    // 提交阶段**不再联网补字段**：`/recorder/manager/resolve` 在解析阶段
    // 就返回了电脑端 addModal 用的同一份 39 项配置（含 api / extra.avatar），
    // 由 `quick_add_sheet._resolveUrl` 负责取全并当场重试，所以这里只做
    // 纯本地兜底，保证 body 一定带 api —— 抖音的 api 在服务端是按「跟随
    // 全局」取的（`RecorderConfig.get()`），缺了就会走全局 douyin.api=mobile，
    // 而未开播时 mobile 接口不返回 owner/avatar/title，卡片会没有头像。
    final pidForApi = (body['providerId'] ?? '').toString().toLowerCase();
    final isDy = pidForApi.contains('douyin') || pidForApi == 'tiktok';
    final noAvatar = (extraMap['avatar']?.toString().trim() ?? '').isEmpty;
    if (isDy && (!body.containsKey('api') || noAvatar)) {
      final rawFollow = body['noGlobalFollowFields'];
      final follow = rawFollow is List
          ? rawFollow.map((e) => e.toString()).toList()
          : <String>[];
      if (!follow.contains('api')) follow.add('api');
      body['noGlobalFollowFields'] = follow;
      if (!body.containsKey('api')) body['api'] = 'web';
    }

    extraMap.putIfAbsent(
      'createTimestamp',
      () => DateTime.now().millisecondsSinceEpoch,
    );
    extraMap.putIfAbsent('owner', () => (body['remarks'] ?? '').toString());
    body['extra'] = extraMap;
    await _request('POST', '/recorder/add', jsonBody: body);
  }

  // ---------------------------------------------------------------------------
  // Record History & Server VOD Playback
  // ---------------------------------------------------------------------------

  Future<List<RecordHistoryEntry>> getRecordHistory({
    required String channelId,
    required String providerId,
  }) async {
    final data = await _request(
      'GET',
      '/record-history/list',
      query: {
        'room_id': channelId,
        'platform': providerId,
        'page': '1',
        'pageSize': '20',
      },
    );
    if (data is Map<String, dynamic> && data['data'] is List) {
      return (data['data'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(RecordHistoryEntry.fromJson)
          .toList();
    }
    return const [];
  }

  Future<String?> resolveVodPlayUrl(RecordHistoryEntry entry) async {
    if (entry.videoFilePath != null && entry.videoFilePath!.isNotEmpty) {
      final applied = await _request(
        'POST',
        '/common/applyVideoId',
        jsonBody: {'videoPath': entry.videoFilePath},
      );
      if (applied is Map<String, dynamic>) {
        final vid = applied['videoId']?.toString();
        if (vid != null && vid.isNotEmpty) {
          return '$_baseUrl/common/video/$vid';
        }
      }
    }
    if (entry.id > 0) {
      final info = await _request('GET', '/record-history/file/${entry.id}');
      if (info is Map<String, dynamic>) {
        final fid = info['videoFileId']?.toString();
        if (fid != null && fid.isNotEmpty) {
          return '$_baseUrl/assets/download/$fid';
        }
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Task Queue Endpoints (`/task/*`)
  // ---------------------------------------------------------------------------

  Future<List<QueueTaskItem>> getTasks() async {
    final data = await _request('GET', '/task');
    if (data is Map<String, dynamic> && data['list'] is List) {
      final raw = (data['list'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(QueueTaskItem.fromJson)
          .toList();
      return QueueTaskItem.groupByPid(raw);
    }
    return const [];
  }

  Future<void> pauseTask(String taskId) async {
    await _request('POST', '/task/$taskId/pause');
  }

  Future<void> resumeTask(String taskId) async {
    await _request('POST', '/task/$taskId/resume');
  }

  Future<void> startTask(String taskId) async {
    await _request('POST', '/task/$taskId/start');
  }

  Future<void> restartTask(String taskId) async {
    await _request('POST', '/task/$taskId/restart');
  }

  Future<void> cancelTask(QueueTaskItem item) async {
    if (item.type == 'ffmpeg') {
      await _request('POST', '/task/${item.taskId}/interrupt');
    } else {
      await _request('POST', '/task/${item.taskId}/kill');
    }
  }

  Future<void> removeTasksBatch(List<String> ids) async {
    if (ids.isEmpty) return;
    await _request('POST', '/task/removeBatch', jsonBody: {'ids': ids});
  }

  Future<void> removeTaskFile(String taskId) async {
    await _request('POST', '/task/$taskId/removeFile');
  }

  /// 为 B站投稿任务追加一个分P视频（对齐 `POST /task/addExtraVideoTask`）。
  Future<void> addExtraVideoTask(
    String taskId, {
    required String filePath,
    required String partName,
  }) async {
    await _request(
      'POST',
      '/task/addExtraVideoTask',
      jsonBody: {'taskId': taskId, 'filePath': filePath, 'partName': partName},
    );
  }

  /// 修改 B站分P名称（对齐 `POST /task/editVideoPartName`）。
  Future<void> editVideoPartName(String taskId, String partName) async {
    await _request(
      'POST',
      '/task/editVideoPartName',
      jsonBody: {'taskId': taskId, 'partName': partName},
    );
  }

  // ---------------------------------------------------------------------------
  // Platform Accounts & One-Tap / QR Login (`/user/*`, `/bili/*`, `/douyu/*`)
  // ---------------------------------------------------------------------------

  Future<List<PlatformUser>> getBiliUsers() async {
    final data = await _request('GET', '/user/list');
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(PlatformUser.fromBiliJson)
          .toList();
    }
    return const [];
  }

  Future<List<PlatformUser>> getDouyuUsers() async {
    try {
      final data = await _request('GET', '/douyu/user/list');
      if (data is List) {
        return data
            .whereType<Map<String, dynamic>>()
            .map(PlatformUser.fromDouyuJson)
            .toList();
      }
    } catch (_) {
      // Older server versions without Douyu module return empty list gracefully.
    }
    return const [];
  }

  Future<({String id, String url})> startBiliLogin() async {
    final data = await _request('POST', '/bili/login');
    if (data is Map<String, dynamic>) {
      return (
        id: (data['id'] ?? '').toString(),
        url: (data['url'] ?? '').toString(),
      );
    }
    throw const ApiEndpointException('无法获取 B站授权地址');
  }

  Future<({String status, String? failReason, String? message})> pollBiliLogin(
    String id,
  ) async {
    final data = await _request('GET', '/bili/login/poll', query: {'id': id});
    if (data is Map<String, dynamic>) {
      return (
        status: (data['status'] ?? 'scan').toString(),
        failReason: data['failReason']?.toString(),
        message: data['res']?.toString(),
      );
    }
    return (status: 'scan', failReason: null, message: null);
  }

  Future<void> cancelBiliLogin(String id) async {
    if (id.isEmpty) return;
    try {
      await _request('POST', '/bili/login/cancel', jsonBody: {'id': id});
    } catch (e) {
      // 取消登录本来就是收尾操作，失败只留痕不打断 UI。
      AppLog.swallow('login', '取消 B 站扫码登录', e, level: AppLogLevel.debug);
    }
  }

  Future<void> refreshDouyuUser(int uid) async {
    await _request('POST', '/douyu/user/update_auth', jsonBody: {'uid': uid});
  }

  Future<({String id, String url})> startDouyuLogin() async {
    final data = await _request('POST', '/douyu/login');
    if (data is Map<String, dynamic>) {
      return (
        id: (data['id'] ?? '').toString(),
        url: (data['url'] ?? '').toString(),
      );
    }
    throw const ApiEndpointException('无法获取斗鱼扫码地址');
  }

  Future<({String status, String? failReason})> pollDouyuLogin(
    String id,
  ) async {
    final data = await _request('GET', '/douyu/login/poll', query: {'id': id});
    if (data is Map<String, dynamic>) {
      return (
        status: (data['status'] ?? 'scan').toString(),
        failReason: data['failReason']?.toString(),
      );
    }
    return (status: 'scan', failReason: null);
  }

  Future<void> cancelDouyuLogin(String id) async {
    if (id.isEmpty) return;
    try {
      await _request('POST', '/douyu/login/cancel', jsonBody: {'id': id});
    } catch (e) {
      AppLog.swallow('login', '取消斗鱼扫码登录', e, level: AppLogLevel.debug);
    }
  }

  Future<void> deleteDouyuUser(int uid) async {
    await _request('POST', '/douyu/user/delete', jsonBody: {'uid': uid});
  }

  // ---------------------------------------------------------------------------
  // Capability parity with the desktop UI
  // ---------------------------------------------------------------------------

  /// 服务端进程启动时间（`GET /common/appStartTime`，毫秒时间戳）。
  /// 诊断页用它判断「上次重启是什么时候」，改完配置要不要重启一眼就知道。
  Future<DateTime?> getServerStartTime() async {
    final raw = await _request('GET', '/common/appStartTime');
    final value = _unwrapPayload(raw);
    final ms = value is num
        ? value.toInt()
        : int.tryParse(value?.toString() ?? '');
    if (ms == null || ms <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// 校验 B 站开放平台 key（`POST /config/verifyBiliKey`）。
  Future<Map<String, dynamic>?> verifyBiliKey(String key) async {
    final raw = await _request(
      'POST',
      '/config/verifyBiliKey',
      jsonBody: {'key': key},
    );
    final payload = _unwrapPayload(raw);
    if (payload is Map<String, dynamic>) return payload;
    return null;
  }

  /// 重置 ffmpeg / ffprobe 等二进制（`POST /config/reset-bin`，body 是 `type` 不是 `key`）。
  /// 服务端只返回内置默认路径、不会自己写配置，所以要由调用方填回 `ffmpegPath` 等键。
  Future<String?> resetBinary(String type) async {
    final raw = await _request(
      'POST',
      '/config/reset-bin',
      jsonBody: {'type': type},
    );
    final value = _unwrapPayload(raw);
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  /// 删除 B 站账号（`POST /user/delete`）。斗鱼侧早就接通了，B 站一直缺这条。
  Future<void> deleteBiliUser(int uid) async {
    await _request('POST', '/user/delete', jsonBody: {'uid': uid});
  }

  /// 刷新 B 站账号的 cookie（`POST /user/update_auth`）。
  Future<void> updateBiliUserAuth(int uid) async {
    await _request('POST', '/user/update_auth', jsonBody: {'uid': uid});
  }

  // ---- 网盘授权（电脑端「文件同步」里那套登录流程） ----

  /// 夸克扫码：第一步拿到二维码里的授权链接。
  Future<Map<String, dynamic>?> quarkAuthStart() async {
    final raw = await _request('POST', '/sync/quarkAuthStart');
    final payload = _unwrapPayload(raw);
    if (payload is Map<String, dynamic>) return payload;
    return null;
  }

  /// 夸克扫码：轮询授权结果。服务端拿到令牌后会自己写进 `sync.quark.auth`。
  Future<Map<String, dynamic>?> quarkAuthPoll({
    required String pageCode,
    required String clientDeviceId,
  }) async {
    final raw = await _request(
      'POST',
      '/sync/quarkAuthPoll',
      jsonBody: {'pageCode': pageCode, 'clientDeviceId': clientDeviceId},
    );
    final payload = _unwrapPayload(raw);
    if (payload is Map<String, dynamic>) return payload;
    return null;
  }

  Future<bool> quarkCheck() async {
    final raw = await _request('POST', '/sync/quarkCheck');
    final payload = _unwrapPayload(raw);
    return payload is Map<String, dynamic> && payload['valid'] == true;
  }

  /// 百度网盘登录：需要电脑端百度网盘客户端的 cookie。
  Future<String?> baiduPCSLogin({
    required String cookie,
    String execPath = '',
  }) async {
    final raw = await _request(
      'POST',
      '/sync/baiduPCSLogin',
      jsonBody: {'cookie': cookie, 'execPath': execPath},
    );
    return raw?.toString();
  }

  /// 123 网盘登录：用开放平台的 clientId / clientSecret。
  Future<String?> pan123Login({
    required String clientId,
    required String clientSecret,
  }) async {
    final raw = await _request(
      'POST',
      '/sync/pan123Login',
      jsonBody: {'clientId': clientId, 'clientSecret': clientSecret},
    );
    return raw?.toString();
  }

  /// 阿里云盘登录：`type` 取 `getUrl` / `confirm` / `cancel`。
  Future<String?> aliyunpanLogin({
    String execPath = '',
    String type = 'getUrl',
  }) async {
    final raw = await _request(
      'GET',
      '/sync/aliyunpanLogin',
      query: {'execPath': execPath, 'type': type},
    );
    return raw?.toString();
  }

  // ---- 投稿：电脑端 Upload 面板依赖的模板与校验 ----

  /// 标题 / 简介 / 分P / 合集标题的模板格式化。
  Future<String?> formatUploadField({
    required String kind,
    required Map<String, dynamic> payload,
  }) async {
    const allowed = {
      'title': '/bili/formatTitle',
      'desc': '/bili/formatDesc',
      'part': '/bili/formatPartTitle',
      'season': '/bili/formatSeasonTitle',
    };
    final path = allowed[kind];
    if (path == null) return null;
    final raw = await _request('POST', path, jsonBody: payload);
    final value = _unwrapPayload(raw);
    if (value is Map<String, dynamic>) {
      return (value['title'] ?? value['desc'] ?? value['data'] ?? '')
          .toString();
    }
    return value?.toString();
  }

  /// 投稿参数预校验（`POST /bili/validUploadParams`），返回错误列表。
  Future<String?> validateUploadParams(Map<String, dynamic> payload) async {
    final raw = await _request(
      'POST',
      '/bili/validUploadParams',
      jsonBody: payload,
    );
    final value = _unwrapPayload(raw);
    if (value is Map<String, dynamic>) {
      final msg = value['message'] ?? value['error'];
      return msg?.toString();
    }
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return null;
  }

  /// 合集列表（`GET /bili/seasons`）。
  Future<List<Map<String, dynamic>>> getBiliSeasons({int page = 1}) async {
    final raw = await _request(
      'GET',
      '/bili/seasons',
      query: {'page': '$page'},
    );
    final value = _unwrapPayload(raw);
    final list = value is Map<String, dynamic> ? value['seasons'] : value;
    if (list is List) {
      return list.whereType<Map<String, dynamic>>().toList();
    }
    return const <Map<String, dynamic>>[];
  }

  Uri buildDanmaSseUri(String recorderId) {
    return Uri.parse(
      '$_baseUrl/sse/recorder/danma',
    ).replace(queryParameters: {'auth': _passkey, 'id': recorderId});
  }

  Uri buildRunningTaskSseUri() {
    return Uri.parse(
      '$_baseUrl/sse/task/runningNum',
    ).replace(queryParameters: {'auth': _passkey});
  }
}
