/// 电脑端全局录制配置（`GET /config` 的 `recorder` 段）的只读镜像。
///
/// 房间配置里「跟随全局」的字段，真正生效的值由服务端
/// `packages/shared/src/recorder/config.ts` 的 `RecorderConfig.get()` 决定：
/// 它按字段 + 平台去全局配置里取值，取不到才回落代码里的默认值。
/// 手机端以前靠本地硬编码猜（抖音接口猜成「随机」、录制器猜成「auto」），
/// 和电脑端实际生效值经常对不上，所以这里把那张表逐条照抄一份。
class GlobalRecorderDefaults {
  const GlobalRecorderDefaults(this.recorder);

  const GlobalRecorderDefaults.empty() : recorder = const <String, dynamic>{};

  /// `config['recorder']`，包含 quality / segment / recorderType / bilibili /
  /// douyu / huya / douyin / tiktok / xhs 等。
  final Map<String, dynamic> recorder;

  factory GlobalRecorderDefaults.fromAppConfig(Map<String, dynamic> config) {
    final recorder = config['recorder'];
    if (recorder is Map) {
      return GlobalRecorderDefaults(
        recorder.map((key, value) => MapEntry(key.toString(), value)),
      );
    }
    return const GlobalRecorderDefaults.empty();
  }

  bool get isEmpty => recorder.isEmpty;

  /// 点号取深层值，对齐服务端 `get(globalConfig, "douyin.api")`。
  dynamic _deep(String path) {
    dynamic cur = recorder;
    for (final part in path.split('.')) {
      if (cur is! Map) return null;
      cur = cur[part];
    }
    return cur;
  }

  /// 服务端 providerId → 全局配置里的平台段名。
  static String? _platformKey(String providerId) {
    switch (providerId) {
      case 'Bilibili':
        return 'bilibili';
      case 'DouYu':
        return 'douyu';
      case 'HuYa':
        return 'huya';
      case 'DouYin':
        return 'douyin';
      case 'TikTok':
        return 'tiktok';
      case 'XHS':
        return 'xhs';
      default:
        return null;
    }
  }

  /// 字段 [key] 在平台 [providerId] 下「跟随全局」时的真实取值。
  /// 返回 null 表示服务端没有对应全局项（例如抖音的 uid 恒取房间自身）。
  dynamic valueFor(String key, String providerId) {
    if (recorder.isEmpty) return null;
    final platform = _platformKey(providerId);
    dynamic plat(String name) => _deep('$platform.$name');

    switch (key) {
      case 'uid':
        if (providerId == 'Bilibili') return _deep('bilibili.uid');
        if (providerId == 'DouYu') return _deep('douyu.uid');
        return null;
      case 'useM3U8Proxy':
        return _deep('bilibili.useM3U8Proxy');
      case 'formatName':
        if (platform == 'bilibili' ||
            platform == 'huya' ||
            platform == 'douyin' ||
            platform == 'tiktok') {
          return plat('formatName');
        }
        return 'auto';
      case 'quality':
        if (platform != null) {
          final value = plat('quality');
          if (value != null) return value;
        }
        return _deep('quality');
      case 'codecName':
        if (platform == 'bilibili' ||
            platform == 'douyu' ||
            platform == 'tiktok') {
          return plat('codecName');
        }
        return 'auto';
      case 'qualityRetry':
        return _deep('qualityRetry');
      case 'source':
        // 服务端对所有平台都读 douyu.source（config.ts:102）。
        return _deep('douyu.source');
      case 'cookie':
        if (platform == 'douyin' || platform == 'xhs' || platform == 'tiktok') {
          return plat('cookie');
        }
        return null;
      case 'cookieMode':
        if (platform == 'douyin') return plat('cookieMode');
        return null;
      case 'doubleScreen':
        if (platform == 'douyin') return plat('doubleScreen');
        return null;
      case 'proxy':
        if (platform == 'tiktok') return plat('proxy');
        return null;
      case 'api':
        if (platform == 'douyin' ||
            platform == 'huya' ||
            platform == 'douyu' ||
            platform == 'tiktok') {
          return plat('api');
        }
        return 'auto';
      case 'customHost':
        if (platform == 'bilibili') return plat('customHost');
        return null;
      case 'segmentOnTitleChange':
        if (platform == 'bilibili') return plat('segmentOnTitleChange');
        return false;
      default:
        return _deep(key);
    }
  }
}
