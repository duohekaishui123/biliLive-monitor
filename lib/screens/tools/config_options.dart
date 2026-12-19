import '../recorder_options.dart';

/// 服务端配置里「电脑端是下拉选择」的字段，与电脑端设置页保持一致。
///
/// 键是配置的完整路径（`a.b.c`），值是同一份选项文案与取值。
List<ConfigOption>? configSelectOptions(String path) {
  switch (path) {
    case 'logLevel':
      return const [
        ('调试（debug）', 'debug'),
        ('信息（info）', 'info'),
        ('警告（warn）', 'warn'),
        ('错误（error）', 'error'),
      ];
    case 'theme':
      return const [
        ('跟随系统（system）', 'system'),
        ('浅色（light）', 'light'),
        ('深色（dark）', 'dark'),
      ];
    case 'biliUploadFileNameType':
      return const [
        ('每次询问（ask）', 'ask'),
        ('使用预设（preset）', 'preset'),
        ('保持原名（origin）', 'origin'),
      ];
    case 'notification.setting.type':
      return const [
        ('服务端（server）', 'server'),
        ('邮件（mail）', 'mail'),
        ('Telegram（tg）', 'tg'),
        ('ntfy', 'ntfy'),
        ('AllInOne', 'allInOne'),
        ('自定义 HTTP（customHttp）', 'customHttp'),
      ];
    case 'notification.setting.customHttp.method':
      return const [('GET', 'GET'), ('POST', 'POST'), ('PUT', 'PUT')];
    case 'tool.fileSync.syncType':
      return const [
        ('AList', 'alist'),
        ('阿里云盘', 'aliyunpan'),
        ('百度网盘', 'baiduPCS'),
        ('123 云盘', 'pan123'),
        ('夸克网盘', 'quark'),
      ];
    case 'tool.download.danmu':
      return const [('不下载', 'none'), ('XML', 'xml'), ('ASS', 'ass')];
    case 'tool.flvRepair.type':
      return const [('录播姬录制', 'bililive'), ('虎牙录制', 'huya')];
    case 'biliUpload.line':
      return const [
        ('自动（auto）', 'auto'),
        ('金山（kodo）', 'kodo'),
        ('百度（bda2）', 'bda2'),
        ('UPOS', 'upos'),
        ('腾讯（cos）', 'cos'),
      ];
    case 'recorder.recorderType':
      return recorderTypeOptions;
    case 'recorder.videoFormat':
      return videoFormatOptions;
    case 'recorder.debugLevel':
      return recorderDebugLevelOptions;
    case 'recorder.quality':
      return genericQualityOptions;
    case 'recorder.bilibili.quality':
      return biliQualityOptions;
    case 'recorder.bilibili.formatName':
      return biliStreamFormatOptions;
    case 'recorder.bilibili.codecName':
      return biliStreamCodecOptions;
    case 'recorder.douyu.quality':
      return douyuQualityOptions;
    case 'recorder.douyu.codecName':
      return douyuStreamCodecOptions;
    case 'recorder.douyu.api':
      return douyuApiOptions;
    case 'recorder.douyu.source':
      return douyuSourceOptions;
    case 'recorder.huya.quality':
      return huyaQualityOptions;
    case 'recorder.huya.source':
      return huyaSourceOptions;
    case 'recorder.huya.api':
      return huyaApiOptions;
    case 'recorder.douyin.quality':
      return douyinQualityOptions;
    case 'recorder.douyin.formatName':
      return douyinStreamFormatOptions;
    case 'recorder.douyin.api':
      return douyinApiOptions;
  }
  return null;
}

/// 时间段字段：电脑端设置页是「开始 / 结束」两个时间选择器，取值形如
/// `["01:20:00", "07:20:59"]`。之前移动端把整个数组当 JSON 让人手敲，
/// 既看不出含义又容易写错（例如漏秒、写成 25:00:00）。
bool configIsTimeRange(String path) {
  const keys = {'webhook.uploadHandleTime', 'webhook.videoHandleTime'};
  return keys.contains(path);
}

/// 颜色字段：电脑端是取色器，取值形如 `#f9f5f3`。
bool configIsColor(String path) {
  const keys = {'webhook.hotProgressColor', 'webhook.hotProgressFillColor'};
  return keys.contains(path);
}

/// 路径类字段：`file` 选文件、`dir` 选目录、`null` 不特殊处理。
String? configPathKind(String path) {
  const dirKeys = {
    'cacheFolder',
    'recorder.savePath',
    'video.subSavePath',
    'tool.danmu.savePath',
    'tool.video2mp4.savePath',
    'tool.videoCut.savePath',
    'tool.download.savePath',
    'tool.flvRepair.savePath',
    'tool.fileSync.targetPath',
  };
  if (dirKeys.contains(path)) return 'dir';
  if (path.endsWith('Folder') || path.endsWith('Dir')) return 'dir';
  // 可执行文件/工具路径：后端只认绝对路径，给个文件选择器比手打靠谱。
  const fileKeys = {
    'ffmpegPath',
    'ffprobePath',
    'mesioPath',
    'bililiveRecorderPath',
    'danmuFactoryPath',
    'losslessCutPath',
    'audiowaveformPath',
    'sync.baiduPCS.execPath',
    'sync.aliyunpan.execPath',
  };
  if (fileKeys.contains(path)) return 'file';
  if (path.endsWith('Path')) return 'file';
  return null;
}

/// 路径字段允许的扩展名（为空表示不限制）。
List<String> configPathExtensions(String path) {
  final lower = path.toLowerCase();
  if (lower.contains('ffmpeg') || lower.contains('ffprobe')) {
    return const ['exe'];
  }
  if (lower.contains('mesio')) return const ['exe'];
  if (lower.contains('recorder')) return const ['exe'];
  if (lower.contains('waveform') || lower.contains('cut')) return const ['exe'];
  return const [];
}
