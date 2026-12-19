import 'dart:io';

import '../models/tool_models.dart';
import 'api_client.dart';

/// Feature APIs exposed by biliLive-tools' HTTP server. Processing always runs
/// on the server; the Android app only supplies paths, presets and options.
class BaoLiveToolsApi {
  const BaoLiveToolsApi(this._client);

  final BaoLiveApiClient _client;

  /// 底层的通用客户端（部分页面需要走 `/recorder/*`、`/sync/*` 这类非工具接口）。
  BaoLiveApiClient get client => _client;

  // 以下四个转发给底层客户端：投稿模板渲染、投稿参数预校验、二进制重置、
  // B 站 key 校验，实现都在 `api_client.dart`，这里只是让工具页不用直接摸 client。

  Future<String?> formatUploadField({
    required String kind,
    required Map<String, dynamic> payload,
  }) => _client.formatUploadField(kind: kind, payload: payload);

  Future<String?> validateUploadParams(Map<String, dynamic> payload) =>
      _client.validateUploadParams(payload);

  Future<String?> resetBinary(String type) => _client.resetBinary(type);

  Future<Map<String, dynamic>?> verifyBiliKey(String key) =>
      _client.verifyBiliKey(key);

  static const longOperationTimeout = Duration(hours: 6);
  static const aiOperationTimeout = Duration(minutes: 30);

  Map<String, String> get authHeaders => _client.authHeaders;

  Future<String> resolveVideoPlaybackUrl(String videoPath) async {
    final data = await _client.request(
      'POST',
      '/common/applyVideoId',
      jsonBody: {'videoPath': videoPath},
      timeout: const Duration(seconds: 30),
    );
    if (data is Map && data['videoId'] != null) {
      return '${_client.baseUrl}/common/video/${data['videoId']}';
    }
    throw const ApiEndpointException('无法创建视频预览地址');
  }

  Future<ServerDirectoryListing> browseServer(
    String path, {
    List<String> extensions = const [],
    bool directoriesOnly = false,
  }) async {
    final data = await _client.request(
      'GET',
      '/common/files',
      query: {
        'path': path.isEmpty ? '/' : path,
        if (extensions.isNotEmpty) 'exts': extensions.join('|'),
        if (directoriesOnly) 'type': 'directory',
      },
      timeout: const Duration(seconds: 30),
    );
    if (data is Map) {
      return ServerDirectoryListing.fromJson(Map<String, dynamic>.from(data));
    }
    throw const ApiEndpointException('文件列表响应格式异常');
  }

  Future<ServerDirectoryListing> browseRecordings([String? path]) async {
    final data = await _client.request(
      'GET',
      '/files/list',
      query: {if (path?.isNotEmpty == true) 'path': path!},
      timeout: const Duration(seconds: 30),
    );
    if (data is Map) {
      return ServerDirectoryListing.fromJson(Map<String, dynamic>.from(data));
    }
    throw const ApiEndpointException('录制目录响应格式异常');
  }

  Future<({String fileId, String fileName, String fileKind})> prepareDownload(
    String path,
  ) async {
    final data = await _client.request(
      'POST',
      '/files/download',
      jsonBody: {'path': path},
    );
    if (data is Map) {
      return (
        fileId: (data['fileId'] ?? '').toString(),
        fileName: (data['fileName'] ?? 'download').toString(),
        fileKind: (data['fileKind'] ?? '').toString(),
      );
    }
    throw const ApiEndpointException('无法准备文件下载');
  }

  Future<void> downloadRecording(
    File destination,
    String serverPath, {
    void Function(int received, int total)? onProgress,
  }) async {
    final prepared = await prepareDownload(serverPath);
    if (prepared.fileId.isEmpty) {
      throw const ApiEndpointException('服务端未返回下载文件 ID');
    }
    await _client.downloadToFile(
      '/assets/download/${prepared.fileId}',
      destination,
      onProgress: onProgress,
    );
  }

  Future<void> deleteRecording(String path) async {
    await _client.request('POST', '/files/delete', jsonBody: {'path': path});
  }

  Future<String> joinServerPath(String directory, String name) async {
    final data = await _client.request(
      'POST',
      '/files/join',
      jsonBody: {'dir': directory, 'name': name},
    );
    return data?.toString() ?? '';
  }

  Future<({String name, String path})> uploadCover(String localPath) async {
    final data = await _client.uploadFile('/files/cover/upload', localPath);
    if (data is Map) {
      return (
        name: (data['name'] ?? '').toString(),
        path: (data['path'] ?? '').toString(),
      );
    }
    throw const ApiEndpointException('封面上传响应格式异常');
  }

  Future<List<ToolPreset>> getPresets(String kind) async {
    final data = await _client.request('GET', '/preset/$kind');
    if (data is List) {
      return data
          .whereType<Map>()
          .map((e) => ToolPreset.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    return const [];
  }

  Future<ToolPreset> getPreset(String kind, String id) async {
    final data = await _client.request('GET', '/preset/$kind/$id');
    if (data is Map) {
      return ToolPreset.fromJson(Map<String, dynamic>.from(data));
    }
    throw const ApiEndpointException('预设不存在');
  }

  Future<List<ToolPreset>> getFfmpegOptions() async {
    final data = await _client.request('GET', '/preset/ffmpeg/options');
    if (data is! List) return const [];
    final result = <ToolPreset>[];
    for (final group in data.whereType<Map>()) {
      final children = group['children'];
      if (children is List) {
        result.addAll(
          children.whereType<Map>().map(
            (e) => ToolPreset.fromJson(Map<String, dynamic>.from(e)),
          ),
        );
      }
    }
    return result;
  }

  Future<void> savePreset(
    String kind,
    ToolPreset preset, {
    bool isNew = false,
  }) async {
    await _client.request(
      isNew ? 'POST' : 'PUT',
      isNew ? '/preset/$kind' : '/preset/$kind/${preset.id}',
      jsonBody: preset.toJson(),
    );
  }

  Future<void> deletePreset(String kind, String id) async {
    await _client.request('DELETE', '/preset/$kind/$id');
  }

  Future<ParsedVideo> parseVideo(String url) async {
    final data = await _client.request(
      'POST',
      '/video/parse',
      jsonBody: {'url': url},
      timeout: const Duration(minutes: 2),
    );
    if (data is Map) {
      return ParsedVideo.fromJson(Map<String, dynamic>.from(data));
    }
    throw const ApiEndpointException('视频解析响应格式异常');
  }

  Future<void> downloadVideo(Map<String, dynamic> options) async {
    await _client.request(
      'POST',
      '/video/download',
      jsonBody: options,
      timeout: longOperationTimeout,
    );
  }

  Future<String> convertXml2Ass({
    required String input,
    required String output,
    required Map<String, dynamic> preset,
    required Map<String, dynamic> options,
  }) async {
    final data = await _client.request(
      'POST',
      '/task/convertXml2Ass',
      jsonBody: {
        'input': input,
        'output': output,
        'preset': preset,
        'options': options,
      },
    );
    return taskIdFromResponse(data);
  }

  Future<({List<String> warnings, List<String> errors})> checkMergeVideos(
    List<String> inputs,
  ) async {
    final data = await _client.request(
      'POST',
      '/task/checkMergeVideos',
      jsonBody: {'inputVideos': inputs},
      timeout: const Duration(minutes: 2),
    );
    if (data is Map) {
      List<String> strings(String key) => data[key] is List
          ? (data[key] as List).map((e) => e.toString()).toList()
          : const [];
      return (warnings: strings('warnings'), errors: strings('errors'));
    }
    return (warnings: const <String>[], errors: const <String>[]);
  }

  Future<String> mergeVideos({
    required List<String> inputs,
    String? output,
    required bool saveOriginPath,
    required bool keepFirstVideoMeta,
  }) async {
    final data = await _client.request(
      'POST',
      '/task/mergeVideo',
      jsonBody: {
        'inputVideos': inputs,
        'options': {
          if (output?.isNotEmpty == true) 'output': output,
          'saveOriginPath': saveOriginPath,
          'keepFirstVideoMeta': keepFirstVideoMeta,
        },
      },
    );
    return taskIdFromResponse(data);
  }

  Future<void> mergeXml({
    required List<Map<String, String>> inputFiles,
    String? output,
    required bool saveOriginPath,
  }) async {
    await _client.request(
      'POST',
      '/danma/mergeXml',
      jsonBody: {
        'inputFiles': inputFiles,
        'options': {
          if (output?.isNotEmpty == true) 'output': output,
          'saveOriginPath': saveOriginPath,
          'saveMeta': true,
        },
      },
      timeout: const Duration(minutes: 10),
    );
  }

  Future<String> transcode({
    required String input,
    required String outputName,
    required Map<String, dynamic> ffmpegOptions,
    required Map<String, dynamic> options,
  }) async {
    final data = await _client.request(
      'POST',
      '/task/transcode',
      jsonBody: {
        'input': input,
        'outputName': outputName,
        'ffmpegOptions': ffmpegOptions,
        'options': options,
      },
    );
    return taskIdFromResponse(data);
  }

  Future<String> burn({
    required String videoPath,
    required String subtitlePath,
    required String output,
    required Map<String, dynamic> danmaOptions,
    required Map<String, dynamic> ffmpegOptions,
    required bool hotProgress,
    required Map<String, dynamic> options,
  }) async {
    final data = await _client.request(
      'POST',
      '/task/burn',
      jsonBody: {
        'files': {'videoFilePath': videoPath, 'subtitleFilePath': subtitlePath},
        'output': output,
        'options': {
          'danmaOptions': danmaOptions,
          'ffmpegOptions': ffmpegOptions,
          'hotProgressOptions': {
            'interval': 30,
            'height': 60,
            'color': '#666666',
            'fillColor': '#f48924',
          },
          'hasHotProgress': hotProgress,
          ...options,
        },
      },
    );
    return taskIdFromResponse(data);
  }

  Future<String> repairFlv({
    required String input,
    required String output,
    required String type,
    required Map<String, dynamic> options,
  }) async {
    final data = await _client.request(
      'POST',
      '/task/flvRepair',
      jsonBody: {
        'input': input,
        'output': output,
        'options': {'type': type, ...options},
      },
    );
    return taskIdFromResponse(data);
  }

  Future<String> cutVideo({
    required String videoPath,
    String? subtitlePath,
    String? srtContent,
    required String output,
    required Map<String, dynamic> ffmpegOptions,
    required Map<String, dynamic> options,
  }) async {
    final data = await _client.request(
      'POST',
      '/task/cut',
      jsonBody: {
        'files': {
          'videoFilePath': videoPath,
          if (subtitlePath?.isNotEmpty == true) 'assFilePath': subtitlePath,
          if (srtContent?.isNotEmpty == true) 'srtContent': srtContent,
        },
        'output': output,
        'ffmpegOptions': ffmpegOptions,
        'options': options,
      },
    );
    return taskIdFromResponse(data);
  }

  Future<void> cutSubtitle(Map<String, dynamic> data) async {
    await _client.request('POST', '/task/cutSubtitle', jsonBody: data);
  }

  Future<Map<String, dynamic>> readVideoMeta(String path) async {
    return _mapResponse(
      await _client.request(
        'POST',
        '/task/videoMeta',
        jsonBody: {'file': path},
        timeout: const Duration(minutes: 1),
      ),
    );
  }

  Future<String> uploadBili({
    required int uid,
    int? vid,
    required List<Map<String, dynamic>> videos,
    required Map<String, dynamic> config,
    required bool removeOriginAfterUploadCheck,
  }) async {
    final data = await _client.request(
      'POST',
      '/bili/upload',
      jsonBody: {
        'uid': uid,
        if (vid != null) 'vid': vid,
        'videos': videos,
        'config': config,
        'options': {
          'removeOriginAfterUploadCheck': removeOriginAfterUploadCheck,
        },
      },
    );
    return taskIdFromResponse(data);
  }

  Future<Map<String, dynamic>> getBiliArchives({
    required int uid,
    int page = 1,
    String keyword = '',
  }) async {
    return _mapResponse(
      await _client.request(
        'GET',
        '/bili/archives',
        query: {
          'uid': '$uid',
          'pn': '$page',
          'ps': '20',
          if (keyword.isNotEmpty) 'keyword': keyword,
        },
        timeout: const Duration(seconds: 30),
      ),
    );
  }

  Future<Map<String, dynamic>> getBiliArchiveDetail(
    String bvid,
    int uid,
  ) async {
    return _mapResponse(
      await _client.request(
        'GET',
        '/bili/user/archive/$bvid',
        query: {'uid': '$uid'},
      ),
    );
  }

  Future<dynamic> checkBiliTag(String tag, int uid) => _client.request(
    'POST',
    '/bili/checkTag',
    jsonBody: {'tag': tag, 'uid': uid},
  );

  Future<String> syncFile({
    required String file,
    required String type,
    required String targetPath,
    required bool removeOrigin,
    String aliyunpanDriveType = 'backup',
  }) async {
    final data = await _client.request(
      'POST',
      '/sync/sync',
      jsonBody: {
        'file': file,
        'type': type,
        'targetPath': targetPath,
        'options': {'removeOrigin': removeOrigin},
        'aliyunpanDriveType': aliyunpanDriveType,
      },
    );
    return taskIdFromResponse(data);
  }

  Future<bool> checkSyncLogin(String type) async {
    final data = await _client.request(
      'GET',
      '/sync/isLogin',
      query: {'type': type},
      timeout: const Duration(seconds: 30),
    );
    return data == true || data?.toString() == 'true';
  }

  Future<void> testSyncUpload({
    required String type,
    required String targetPath,
  }) async {
    await _client.request(
      'POST',
      '/sync/uploadTest',
      jsonBody: {'type': type, 'remoteFolder': targetPath},
      timeout: const Duration(minutes: 5),
    );
  }

  Future<Map<String, dynamic>> getConfig() async {
    return _mapResponse(await _client.request('GET', '/config'));
  }

  Future<void> saveConfig(Map<String, dynamic> config) async {
    await _client.request('POST', '/config', jsonBody: config);
  }

  /// 只改一个配置项（`POST /config/set`），避免为了一个路径把整份
  /// ~0.9 MB 的配置回传一遍。服务端要求 value 非空，空串/0 请走 [saveConfig]。
  Future<void> setConfigValue(String key, Object value) async {
    await _client.request(
      'POST',
      '/config/set',
      jsonBody: {'key': key, 'value': value},
    );
  }

  Future<void> importConfig(String localPath) async {
    await _client.uploadFile(
      '/config/import',
      localPath,
      timeout: const Duration(minutes: 5),
    );
  }

  Future<void> exportConfig(File destination) async {
    await _client.downloadToFile('/config/export', destination);
  }

  Future<void> testNotification({
    required String title,
    required String body,
    String? notifyType,
  }) async {
    await _client.request(
      'POST',
      '/config/notifyTest',
      jsonBody: {
        'title': title,
        'desp': body,
        'options': const {},
        if (notifyType?.isNotEmpty == true) 'notifyType': notifyType,
      },
      timeout: const Duration(seconds: 30),
    );
  }

  Future<Map<String, dynamic>> recognizeSong({
    required String file,
    required double startTime,
    required double endTime,
    required bool lyrics,
  }) async {
    return _mapResponse(
      await _client.request(
        'POST',
        '/ai/song-recognize',
        jsonBody: {
          'file': file,
          'startTime': startTime,
          'endTime': endTime,
          'mode': lyrics ? 'lyrics' : 'name',
        },
        timeout: aiOperationTimeout,
      ),
    );
  }

  Future<String> recognizeSubtitle({
    required String file,
    String? modelId,
    double? startTime,
    double? endTime,
    double? offset,
    bool song = false,
  }) async {
    final data = await _client.request(
      'POST',
      '/ai/subtitle',
      jsonBody: {
        'file': file,
        if (modelId?.isNotEmpty == true) 'modelId': modelId,
        if (startTime != null) 'startTime': startTime,
        if (endTime != null) 'endTime': endTime,
        if (offset != null) 'offset': offset,
        'song': song,
      },
      timeout: aiOperationTimeout,
    );
    if (data is Map) return (data['srt'] ?? '').toString();
    return '';
  }

  Future<List<String>> getOllamaModels(String baseUrl) async {
    final data = await _client.request(
      'GET',
      '/llm/ollama/modelList',
      query: {'baseUrl': baseUrl},
      timeout: const Duration(seconds: 30),
    );
    return data is List ? data.map((e) => e.toString()).toList() : const [];
  }

  Future<String> translateSubtitle(String input, String output) async {
    final data = await _client.request(
      'POST',
      '/llm/translate',
      jsonBody: {'input': input, 'output': output},
      timeout: longOperationTimeout,
    );
    return data?.toString() ?? '';
  }

  Future<List<VideoSubscription>> getVideoSubscriptions() async {
    final data = await _client.request('GET', '/video/sub/list');
    return data is List
        ? data
              .whereType<Map>()
              .map(
                (e) => VideoSubscription.fromJson(Map<String, dynamic>.from(e)),
              )
              .toList()
        : const [];
  }

  Future<Map<String, dynamic>> parseVideoSubscription(String url) async {
    return _mapResponse(
      await _client.request(
        'POST',
        '/video/sub/parse',
        jsonBody: {'url': url},
        timeout: const Duration(seconds: 30),
      ),
    );
  }

  Future<void> saveVideoSubscription(
    Map<String, dynamic> data, {
    required bool isNew,
  }) async {
    await _client.request(
      'POST',
      isNew ? '/video/sub/add' : '/video/sub/update',
      jsonBody: data,
    );
  }

  Future<void> removeVideoSubscription(int id) async {
    await _client.request('POST', '/video/sub/remove', jsonBody: {'id': id});
  }

  Future<dynamic> checkVideoSubscription(int id) => _client.request(
    'POST',
    '/video/sub/check',
    jsonBody: {'id': id},
    timeout: longOperationTimeout,
  );

  Future<List<Map<String, dynamic>>> getDouyuVideos(
    String subId, {
    int page = 1,
  }) async {
    final data = await _client.request(
      'GET',
      '/video/douyu/videoList',
      query: {'subId': subId, 'page': '$page', 'limit': '20'},
      timeout: const Duration(seconds: 30),
    );
    return data is List
        ? data
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : const [];
  }

  // 删除房间统一走 `BaoLiveController.api.removeRecorder`（api_client.dart），
  // 这里不再重复一份 DELETE /recorder/:id 的实现。

  Future<void> cutRecorder(String id) async {
    await _client.request('POST', '/recorder/$id/cut');
  }

  Future<void> batchRecord(List<String> ids, {required bool start}) async {
    await _client.request(
      'POST',
      '/recorder/manager/batch_${start ? 'start' : 'stop'}_record',
      jsonBody: {'ids': ids},
    );
  }

  Future<Map<String, dynamic>> getRecordHistoryPage({
    required String channelId,
    required String providerId,
    String? liveId,
    int page = 1,
    int pageSize = 20,
    int? startTimeMs,
    int? endTimeMs,
  }) async {
    return _mapResponse(
      await _client.request(
        'GET',
        '/record-history/list',
        query: {
          'room_id': channelId,
          'platform': providerId,
          if (liveId?.isNotEmpty == true) 'liveId': liveId!,
          'page': '$page',
          'pageSize': '$pageSize',
          if (startTimeMs != null) 'startTime': '$startTimeMs',
          if (endTimeMs != null) 'endTime': '$endTimeMs',
        },
        timeout: const Duration(seconds: 30),
      ),
    );
  }

  Future<Map<String, dynamic>> getRecordFileInfo(int id) async {
    return _mapResponse(
      await _client.request('GET', '/record-history/file/$id'),
    );
  }

  Future<void> deleteRecordHistory(int id) async {
    await _client.request('DELETE', '/record-history/$id');
  }

  Future<String?> resolveRecordPlaybackUrl(int id) async {
    final info = await getRecordFileInfo(id);
    final path = (info['videoFilePath'] ?? '').toString();
    if (path.isNotEmpty) return resolveVideoPlaybackUrl(path);
    final fileId = (info['videoFileId'] ?? '').toString();
    if (fileId.isNotEmpty) return '${_client.baseUrl}/assets/download/$fileId';
    return null;
  }

  Future<void> downloadRecordHistory(
    File destination,
    int id, {
    void Function(int received, int total)? onProgress,
  }) async {
    final info = await getRecordFileInfo(id);
    final fileId = (info['videoFileId'] ?? '').toString();
    if (fileId.isNotEmpty) {
      await _client.downloadToFile(
        '/assets/download/$fileId',
        destination,
        onProgress: onProgress,
      );
      return;
    }
    final path = (info['videoFilePath'] ?? '').toString();
    if (path.isEmpty) {
      throw const ApiEndpointException('该记录没有可下载的视频文件');
    }
    await downloadRecording(destination, path, onProgress: onProgress);
  }

  Future<Map<String, dynamic>> getStreamerDetail(
    String recorderId, {
    int page = 1,
    int pageSize = 10,
  }) async {
    final data = await _client.request(
      'GET',
      '/recorder/detail',
      query: {
        'recorderId': recorderId,
        'page': '$page',
        'pageSize': '$pageSize',
      },
      timeout: const Duration(seconds: 30),
    );
    if (data is Map && data['payload'] is Map) {
      return Map<String, dynamic>.from(data['payload'] as Map);
    }
    throw const ApiEndpointException('主播详情响应格式异常');
  }

  Future<List<int>> getRecordCalendar({
    required String recorderId,
    required int startTimeMs,
    required int endTimeMs,
  }) async {
    final data = await _client.request(
      'GET',
      '/recorder/calendar',
      query: {
        'recorderId': recorderId,
        'startTime': '$startTimeMs',
        'endTime': '$endTimeMs',
      },
      timeout: const Duration(seconds: 30),
    );
    if (data is Map && data['payload'] is List) {
      return (data['payload'] as List)
          .whereType<num>()
          .map((e) => e.toInt())
          .toList();
    }
    throw const ApiEndpointException('录制日历响应格式异常');
  }

  Future<List<Map<String, dynamic>>> getRecentRecordClips({
    required String channelId,
    required String providerId,
  }) async {
    final data = await _client.request(
      'GET',
      '/record-history/recent-clips',
      query: {'room_id': channelId, 'platform': providerId},
      timeout: const Duration(seconds: 30),
    );
    final list = data is Map ? data['data'] : null;
    return list is List
        ? list
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : const [];
  }

  Future<void> startRecorder(String id) async {
    await _client.request('POST', '/recorder/$id/start', jsonBody: {'id': id});
  }

  Future<void> stopRecorder(String id) async {
    await _client.request('POST', '/recorder/$id/stop', jsonBody: {'id': id});
  }

  Future<Map<String, dynamic>> parseMediaMetadata({
    String? videoPath,
    String? danmaPath,
  }) async {
    return _mapResponse(
      await _client.request(
        'POST',
        '/common/parse-video-metadata',
        jsonBody: {
          if (videoPath?.isNotEmpty == true) 'videoFilePath': videoPath,
          if (danmaPath?.isNotEmpty == true) 'danmaFilePath': danmaPath,
        },
      ),
    );
  }

  Future<String> readDanma(String path) async {
    final data = await _client.request(
      'POST',
      '/common/readDanma',
      jsonBody: {'filepath': path},
      timeout: const Duration(minutes: 1),
    );
    return data?.toString() ?? '';
  }

  Future<List<Map<String, dynamic>>> parseDanmaPreview(String path) async {
    final data = await _client.request(
      'POST',
      '/danma/parseForArtPlayer',
      jsonBody: {'filepath': path},
      timeout: const Duration(minutes: 2),
    );
    return data is List
        ? data
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : const [];
  }

  Future<dynamic> getHotProgress(String path) => _client.request(
    'POST',
    '/common/genTimeData',
    jsonBody: {'filepath': path},
    timeout: const Duration(minutes: 2),
  );

  Future<Map<String, dynamic>> getStatistics() async {
    return _mapResponse(await _client.request('GET', '/common/statistics'));
  }

  Future<String> getServerLog() async {
    final data = await _client.request(
      'GET',
      '/common/getLogContent',
      timeout: const Duration(minutes: 1),
    );
    return data?.toString() ?? '';
  }

  Future<void> exportServerLog(File destination) async {
    await _client.downloadToFile('/common/exportLogs', destination);
  }

  Future<Map<String, dynamic>> testVirtualRecord(
    Map<String, dynamic> config,
    String folderPath, {
    int? startTime,
  }) async {
    return _mapResponse(
      await _client.request(
        'POST',
        '/task/testVirtualRecord',
        jsonBody: {
          'config': config,
          'folderPath': folderPath,
          if (startTime != null) 'startTime': startTime,
        },
        timeout: const Duration(minutes: 2),
      ),
    );
  }

  Future<Map<String, dynamic>> executeVirtualRecord(
    Map<String, dynamic> config,
    String folderPath, {
    int? startTime,
  }) async {
    return _mapResponse(
      await _client.request(
        'POST',
        '/task/executeVirtualRecord',
        jsonBody: {
          'config': config,
          'folderPath': folderPath,
          if (startTime != null) 'startTime': startTime,
        },
        timeout: const Duration(minutes: 2),
      ),
    );
  }

  Map<String, dynamic> _mapResponse(dynamic data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    return {'value': data};
  }
}
