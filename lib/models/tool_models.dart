class ServerFileItem {
  const ServerFileItem({
    required this.name,
    required this.path,
    required this.type,
    this.size,
    this.mtimeMs,
    this.canDelete = false,
    this.fileKind,
  });

  final String name;
  final String path;
  final String type;
  final int? size;
  final int? mtimeMs;
  final bool canDelete;
  final String? fileKind;

  bool get isDirectory => type == 'directory';

  factory ServerFileItem.fromJson(Map<String, dynamic> json) {
    return ServerFileItem(
      name: (json['name'] ?? '').toString(),
      path: (json['path'] ?? '').toString(),
      type: (json['type'] ?? 'file').toString(),
      size: (json['size'] as num?)?.toInt(),
      mtimeMs: (json['mtimeMs'] as num?)?.toInt(),
      canDelete: json['canDelete'] == true,
      fileKind: json['fileKind']?.toString(),
    );
  }
}

class ServerDirectoryListing {
  const ServerDirectoryListing({
    required this.items,
    this.parentPath,
    this.currentPath = '',
    this.rootPath = '',
    this.deleteEnabled = false,
  });

  final List<ServerFileItem> items;
  final String? parentPath;
  final String currentPath;
  final String rootPath;
  final bool deleteEnabled;

  factory ServerDirectoryListing.fromJson(Map<String, dynamic> json) {
    final raw = json['list'];
    return ServerDirectoryListing(
      items: raw is List
          ? raw
                .whereType<Map>()
                .map(
                  (e) => ServerFileItem.fromJson(Map<String, dynamic>.from(e)),
                )
                .toList()
          : const [],
      parentPath: (json['parentPath'] ?? json['parent'])?.toString(),
      currentPath: (json['currentPath'] ?? '').toString(),
      rootPath: (json['rootPath'] ?? '').toString(),
      deleteEnabled: json['deleteEnabled'] == true,
    );
  }
}

class VideoResolution {
  const VideoResolution({required this.value, required this.label});

  final String value;
  final String label;

  factory VideoResolution.fromJson(Map<String, dynamic> json) {
    return VideoResolution(
      value: (json['value'] ?? '').toString(),
      label: (json['label'] ?? json['value'] ?? '').toString(),
    );
  }
}

class VideoPart {
  const VideoPart({
    required this.name,
    required this.partId,
    this.extra,
    this.subtitles,
  });

  final String name;
  final String partId;
  final Map<String, dynamic>? extra;
  final dynamic subtitles;

  factory VideoPart.fromJson(Map<String, dynamic> json) {
    return VideoPart(
      name: (json['name'] ?? json['partId'] ?? '').toString(),
      partId: (json['partId'] ?? '').toString(),
      extra: json['extra'] is Map
          ? Map<String, dynamic>.from(json['extra'] as Map)
          : null,
      subtitles: json['subtitles'],
    );
  }
}

class ParsedVideo {
  const ParsedVideo({
    required this.platform,
    required this.videoId,
    required this.title,
    required this.resolutions,
    required this.parts,
  });

  final String platform;
  final String videoId;
  final String title;
  final List<VideoResolution> resolutions;
  final List<VideoPart> parts;

  factory ParsedVideo.fromJson(Map<String, dynamic> json) {
    List<T> parseList<T>(String key, T Function(Map<String, dynamic>) convert) {
      final raw = json[key];
      return raw is List
          ? raw
                .whereType<Map>()
                .map((e) => convert(Map<String, dynamic>.from(e)))
                .toList()
          : <T>[];
    }

    return ParsedVideo(
      platform: (json['platform'] ?? '').toString(),
      videoId: (json['videoId'] ?? '').toString(),
      title: (json['title'] ?? '未命名视频').toString(),
      resolutions: parseList('resolutions', VideoResolution.fromJson),
      parts: parseList('parts', VideoPart.fromJson),
    );
  }
}

class ToolPreset {
  const ToolPreset({
    required this.id,
    required this.name,
    required this.config,
  });

  final String id;
  final String name;
  final Map<String, dynamic> config;

  factory ToolPreset.fromJson(Map<String, dynamic> json) {
    final rawConfig = json['config'];
    return ToolPreset(
      id: (json['id'] ?? json['value'] ?? '').toString(),
      name: (json['name'] ?? json['label'] ?? '未命名预设').toString(),
      config: rawConfig is Map
          ? Map<String, dynamic>.from(rawConfig)
          : <String, dynamic>{},
    );
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'config': config};
}

class VideoSubscription {
  const VideoSubscription({
    required this.id,
    required this.name,
    required this.platform,
    required this.subId,
    required this.roomId,
    required this.enabled,
    required this.lastRunTime,
    required this.options,
  });

  final int id;
  final String name;
  final String platform;
  final String subId;
  final String roomId;
  final bool enabled;
  final int lastRunTime;
  final Map<String, dynamic> options;

  factory VideoSubscription.fromJson(Map<String, dynamic> json) {
    final rawOptions = json['options'];
    Map<String, dynamic> options = const {};
    if (rawOptions is Map) {
      options = Map<String, dynamic>.from(rawOptions);
    }
    return VideoSubscription(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] ?? '').toString(),
      platform: (json['platform'] ?? '').toString(),
      subId: (json['subId'] ?? '').toString(),
      roomId: (json['roomId'] ?? '').toString(),
      enabled: json['enable'] == true || json['enable'] == 1,
      lastRunTime: (json['lastRunTime'] as num?)?.toInt() ?? 0,
      options: options,
    );
  }
}

String taskIdFromResponse(dynamic response) {
  if (response is Map) {
    return (response['taskId'] ?? response['id'] ?? '').toString();
  }
  return response?.toString() ?? '';
}
