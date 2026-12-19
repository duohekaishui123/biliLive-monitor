/// Exact data models aligned 1:1 with `renmu123/biliLive-tools` v4.2.0 (`:18010`).
library;

enum RoomRunStatus { recording, skipped, idle }

class RecorderItem {
  const RecorderItem({
    required this.id,
    required this.providerId,
    required this.channelId,
    required this.ownerName,
    required this.remarks,
    required this.roomTitle,
    required this.channelUrl,
    required this.living,
    required this.state,
    required this.disableAutoCheck,
    required this.tempStopIntervalCheck,
    required this.onlyAudio,
    required this.sendToWebhook,
    required this.liveStartNotification,
    this.recordStartTimeMs,
    this.progressTimeText,
    this.recordedSizeBytes,
    this.usedStream,
    this.avatarUrl,
    this.coverUrl,
    this.rawConfig = const {},
  });

  final String id;
  final String providerId;
  final String channelId;
  final String ownerName;

  /// 用户设置的备注（对齐桌面端 `remarks`），搜索「备注或房间号」时匹配。
  final String remarks;
  final String roomTitle;
  final String channelUrl;
  final bool living;
  final String state; // 'recording' | 'stopping-record' | 'idle' | ...
  final bool disableAutoCheck;
  final bool tempStopIntervalCheck;
  final bool onlyAudio;
  final bool sendToWebhook;

  /// `null` means "unknown": `/recorder/list` does not include this field, so
  /// only an explicit `false` may suppress the local 开播 reminder.
  final bool? liveStartNotification;
  final int? recordStartTimeMs;
  final String? progressTimeText;
  final int? recordedSizeBytes;
  final String? usedStream;
  final String? avatarUrl;
  final String? coverUrl;
  final Map<String, dynamic> rawConfig;

  bool get isRecording => state == 'recording';

  /// 直播分区（如「虚拟主播」），对应服务端 `area` 字段。
  String? get area {
    final liveInfo = rawConfig['liveInfo'];
    final raw =
        rawConfig['area'] ?? (liveInfo is Map ? liveInfo['area'] : null);
    final text = raw?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  /// 付费直播类型：`paid`（付费）/`guard`（舰长）。
  String? get liveType {
    final liveInfo = rawConfig['liveInfo'];
    final raw = liveInfo is Map ? liveInfo['liveType'] : null;
    final text = raw?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  bool get isPaidLive {
    const paidTypes = {'paid', 'guard'};
    return paidTypes.contains(liveType);
  }

  /// 实际使用的直播来源（`usedSource`，如 `stream`）。
  String? get usedSource {
    final text = rawConfig['usedSource']?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  /// 实际使用的清晰度/线路名（`usedStream`），作为录制参数的展示项。
  String? get usedStreamLabel {
    final text = usedStream?.trim() ?? '';
    return text.isEmpty ? null : text;
  }

  /// 录制器类型（`recordHandle.recorderType`，如 `ffmpeg`）。
  String? get recorderType {
    final handle = rawConfig['recordHandle'];
    if (handle is! Map) return null;
    final text = handle['recorderType']?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  /// 当前录制文件大小（人类可读），无数据时为 `null`。
  String? get recordedSizeLabel {
    final bytes = recordedSizeBytes;
    if (bytes == null || bytes <= 0) return null;
    return formatBytes(bytes);
  }

  /// 录播姬 / mesio 引擎支持切割当前录制文件。
  bool get canCut {
    const types = {'bililive', 'mesio'};
    return types.contains(recorderType);
  }

  /// 展示权重（`weight`），电脑端默认按它降序排列，缺省值 10。
  int get weight {
    final raw = rawConfig['weight'];
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '') ?? 10;
  }

  /// 上次录制时间（`extra.lastRecordTime`）。
  int? get lastRecordTimeMs {
    final extra = rawConfig['extra'];
    if (extra is! Map) return null;
    final raw = extra['lastRecordTime'];
    if (raw is num) {
      return raw > 100000000000 ? raw.toInt() : (raw * 1000).toInt();
    }
    if (raw is String) {
      final parsed = int.tryParse(raw);
      if (parsed != null) {
        return parsed > 100000000000 ? parsed : parsed * 1000;
      }
      return DateTime.tryParse(raw)?.millisecondsSinceEpoch;
    }
    return null;
  }

  /// 录制状态中文名（对齐 biliLive-tools `stateMap`）。
  String get stateLabel {
    switch (state) {
      case 'recording':
        return '录制中';
      case 'check-error':
        return '检查错误';
      case 'stopping-record':
        return '停止中';
      case 'title-blocked':
        return '标题屏蔽';
      case 'charge-skipped':
        return '无法录制';
      default:
        return '空闲';
    }
  }

  /// 该状态是否需要用醒目颜色（错误/标题屏蔽）展示。
  bool get hasStateAlert =>
      state == 'check-error' ||
      state == 'title-blocked' ||
      state == 'charge-skipped' ||
      state == 'stopping-record';

  /// 严格视觉排序：先录制中，其次直播中/跳过本场，再监听中，最后已暂停监听。
  int get visualSortRank {
    if (isRecording) return 0;
    if (living || tempStopIntervalCheck) return 1;
    if (disableAutoCheck) return 3;
    return 2;
  }

  RoomRunStatus get runStatus {
    if (isRecording) return RoomRunStatus.recording;
    if (living || tempStopIntervalCheck) return RoomRunStatus.skipped;
    return RoomRunStatus.idle;
  }

  String get platformLabel {
    final p = providerId.toLowerCase();
    if (p.contains('bili')) return 'B站';
    if (p.contains('douyu')) return '斗鱼';
    if (p.contains('huya')) return '虎牙';
    if (p.contains('douyin')) return '抖音';
    if (p.contains('xhs')) return '小红书';
    if (p.contains('tiktok')) return 'TikTok';
    return providerId;
  }

  /// Elapsed duration string `02:14:38` for active recordings or status text.
  String elapsedText(DateTime now) {
    if (isRecording) {
      final start = recordStartTimeMs;
      if (start != null && start > 0) {
        final sec = ((now.millisecondsSinceEpoch - start) / 1000).floor().clamp(
          0,
          999999,
        );
        return formatHms(sec);
      }
      if (progressTimeText != null && progressTimeText!.isNotEmpty) {
        return progressTimeText!;
      }
      return '录制中';
    }
    if (runStatus == RoomRunStatus.skipped) {
      return living ? '直播中' : '已停录';
    }
    return disableAutoCheck ? '已暂停监听' : '监听中';
  }

  String get metaSummary {
    final parts = <String>[];
    if (onlyAudio) {
      parts.add('纯音频');
    } else if (usedStream != null && usedStream!.isNotEmpty) {
      parts.add(usedStream!);
    } else if (isRecording) {
      parts.add('原画');
    }
    if (recordedSizeBytes != null && recordedSizeBytes! > 0) {
      parts.add(formatBytes(recordedSizeBytes!));
    }
    if (parts.isEmpty) {
      return roomTitle.isNotEmpty ? roomTitle : '房间号 $channelId';
    }
    return parts.join(' · ');
  }

  RecorderItem copyWith({
    String? ownerName,
    String? remarks,
    String? roomTitle,
    String? state,
    bool? living,
    bool? disableAutoCheck,
    bool? tempStopIntervalCheck,
    bool? onlyAudio,
    bool? sendToWebhook,
    bool? liveStartNotification,
    int? recordStartTimeMs,
    String? progressTimeText,
    String? avatarUrl,
    String? coverUrl,
    Map<String, dynamic>? rawConfig,
  }) {
    return RecorderItem(
      id: id,
      providerId: providerId,
      channelId: channelId,
      ownerName: ownerName ?? this.ownerName,
      remarks: remarks ?? this.remarks,
      roomTitle: roomTitle ?? this.roomTitle,
      channelUrl: channelUrl,
      living: living ?? this.living,
      state: state ?? this.state,
      disableAutoCheck: disableAutoCheck ?? this.disableAutoCheck,
      tempStopIntervalCheck:
          tempStopIntervalCheck ?? this.tempStopIntervalCheck,
      onlyAudio: onlyAudio ?? this.onlyAudio,
      sendToWebhook: sendToWebhook ?? this.sendToWebhook,
      liveStartNotification:
          liveStartNotification ?? this.liveStartNotification,
      recordStartTimeMs: recordStartTimeMs ?? this.recordStartTimeMs,
      progressTimeText: progressTimeText ?? this.progressTimeText,
      recordedSizeBytes: recordedSizeBytes,
      usedStream: usedStream,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      coverUrl: coverUrl ?? this.coverUrl,
      rawConfig: rawConfig ?? this.rawConfig,
    );
  }

  factory RecorderItem.fromJson(Map<String, dynamic> json) {
    final liveInfo = json['liveInfo'] is Map<String, dynamic>
        ? json['liveInfo'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final handle = json['recordHandle'] is Map<String, dynamic>
        ? json['recordHandle'] as Map<String, dynamic>
        : null;
    final extra = json['extra'] is Map<String, dynamic>
        ? json['extra'] as Map<String, dynamic>
        : const <String, dynamic>{};

    final remarks = (json['remarks'] ?? '').toString().trim();
    final liveOwner = (liveInfo['owner'] ?? '').toString().trim();
    final extraOwner = (extra['owner'] ?? '').toString().trim();
    final channelId = (json['channelId'] ?? '').toString();

    final ownerName = liveOwner.isNotEmpty
        ? liveOwner
        : (remarks.isNotEmpty
              ? remarks
              : (extraOwner.isNotEmpty ? extraOwner : '直播间 $channelId'));

    final liveTitle = (liveInfo['title'] ?? '').toString().trim();
    final rawAvatar = (liveInfo['avatar'] ?? extra['avatar'] ?? '')
        .toString()
        .trim();
    final rawCover = (liveInfo['cover'] ?? extra['cover'] ?? '')
        .toString()
        .trim();
    final avatarUrl = rawAvatar.startsWith('http') ? rawAvatar : null;
    final coverUrl = rawCover.startsWith('http') ? rawCover : null;

    String? progTime;
    final progressMap = handle?['progress'];
    if (progressMap is Map<String, dynamic>) {
      final rawTime = progressMap['time']?.toString().trim() ?? '';
      if (rawTime.isNotEmpty) {
        progTime = rawTime.split('.').first;
      }
    }

    int? startMs;
    final rawStart =
        handle?['startTime'] ??
        handle?['recordStartTime'] ??
        extra['recordStartTime'];
    if (rawStart is num) {
      startMs = rawStart > 100000000000
          ? rawStart.toInt()
          : (rawStart * 1000).toInt();
    } else if (rawStart is String) {
      final parsed = int.tryParse(rawStart);
      if (parsed != null) {
        startMs = parsed > 100000000000 ? parsed : parsed * 1000;
      } else {
        startMs = DateTime.tryParse(rawStart)?.millisecondsSinceEpoch;
      }
    }

    // 录制文件大小：优先 `recordHandle.progress`（录制引擎实时上报），
    // 其次 `recordHandle.size` / `downloadedBytes`。
    int? sizeBytes;
    final rawSize = progressMap is Map
        ? (progressMap['fileSize'] ??
              progressMap['size'] ??
              progressMap['bytes'] ??
              progressMap['downloadedBytes'])
        : null;
    final rawHandleSize = handle?['size'] ?? handle?['downloadedBytes'];
    if (rawSize is num) {
      sizeBytes = rawSize.toInt();
    } else if (rawHandleSize is num) {
      sizeBytes = rawHandleSize.toInt();
    }

    return RecorderItem(
      id: (json['id'] ?? '').toString(),
      providerId: (json['providerId'] ?? 'Bilibili').toString(),
      channelId: channelId,
      ownerName: ownerName,
      remarks: remarks,
      roomTitle: liveTitle,
      channelUrl: (json['channelURL'] ?? '').toString(),
      living: liveInfo['living'] == true,
      state: (json['state'] ?? 'idle').toString(),
      disableAutoCheck: json['disableAutoCheck'] == true,
      tempStopIntervalCheck: json['tempStopIntervalCheck'] == true,
      onlyAudio: json['onlyAudio'] == true,
      sendToWebhook: json['sendToWebhook'] != false,
      liveStartNotification: json['liveStartNotification'] is bool
          ? json['liveStartNotification'] as bool
          : null,
      recordStartTimeMs: startMs,
      progressTimeText: progTime,
      recordedSizeBytes: sizeBytes,
      usedStream: json['usedStream']?.toString(),
      avatarUrl: avatarUrl,
      coverUrl: coverUrl,
      rawConfig: json,
    );
  }
}

class QueueTaskItem {
  const QueueTaskItem({
    required this.taskId,
    required this.name,
    required this.type,
    required this.status,
    required this.progress,
    required this.durationMs,
    required this.actions,
    this.pid,
    this.startTimeMs,
    this.output,
    this.error,
    this.customProgressMsg,
    this.fileSizeBytes,
    this.extra = const <String, dynamic>{},
    this.children = const [],
  });

  final String taskId;
  final String? pid;
  final String name;
  final String type; // 'ffmpeg' | 'danmu' | 'bili' | 'biliUpload' | ...
  final String
  status; // 'pending' | 'running' | 'paused' | 'completed' | 'error' | 'canceled'
  final double progress; // 0..100
  final int durationMs;
  final int? startTimeMs;
  final String? output; // For completed `bili`, output is Bilibili aid / bvid
  final String? error;
  final String? customProgressMsg;
  final int? fileSizeBytes;

  /// 任务附加信息（`fileSize`、`title` 等）。
  final Map<String, dynamic> extra;
  final List<String> actions;
  final List<QueueTaskItem> children;

  bool get isRunning => status == 'running';
  bool get isPaused => status == 'paused';
  bool get isPending => status == 'pending';
  bool get isCompleted => status == 'completed';
  bool get isCanceled => status == 'canceled';

  /// 任务状态中文名（对齐 biliLive-tools 队列状态文案）。
  String get statusLabel {
    switch (status) {
      case 'pending':
        return '等待中';
      case 'running':
        return '运行中';
      case 'paused':
        return '已暂停';
      case 'completed':
        return '已完成';
      case 'error':
        return '错误';
      case 'canceled':
        return '已取消';
      default:
        return status;
    }
  }

  /// 任务类型中文名（对齐 biliLive-tools 队列类型下拉项）。
  String get typeLabel {
    switch (type) {
      case 'ffmpeg':
        return 'FFmpeg处理';
      case 'cut':
        return '视频切片';
      case 'bili':
        return 'B站上传';
      case 'biliUpload':
        return 'B站分P上传';
      case 'danmu':
        return '弹幕转换';
      case 'biliDownload':
        return 'B站视频下载';
      case 'douyuDownload':
        return '斗鱼视频下载';
      case 'sync':
        return '同步';
      case 'flvRepair':
        return 'FLV修复';
      default:
        return type.isEmpty ? '其他' : type;
    }
  }

  /// 任务开始时间（本地时区文本），未开始时为 `null`。
  String? get startTimeText {
    final ms = startTimeMs;
    if (ms == null || ms <= 0) return null;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}/${two(dt.month)}/${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  /// 已持续时间文本。
  String get durationText =>
      durationMs <= 0 ? '00:00:00' : formatHms(durationMs ~/ 1000);

  /// 运行中的预计剩余时间文本。
  String? get remainingText {
    if (!isRunning) return null;
    final p = effectiveProgress;
    if (p <= 0 || durationMs <= 0) return null;
    final remainMs = (durationMs / p * (100 - p)).round();
    return formatHms((remainMs / 1000).round().clamp(0, 359999));
  }

  /// 输出文件大小文本（仅上传/转码任务会携带）。
  String? get fileSizeText {
    final size = fileSizeBytes;
    if (size == null || size <= 0) return null;
    return formatBytes(size);
  }

  /// 分P标题（`extra.title`），仅 B站分P上传任务携带。
  String? get partTitle {
    final title = extra['title']?.toString().trim() ?? '';
    return title.isEmpty ? null : title;
  }

  /// User-initiated cancellations are NOT failures: they must not raise the
  /// queue error badge / system notification nor be auto-retried.
  bool get isError => status == 'error';
  bool get isFinished => isCompleted || isCanceled;
  bool get isActive => isRunning || isPaused || isPending || isError;

  bool get canPause => actions.contains('pause') && isRunning;
  bool get canResume => isPaused || isPending;
  bool get canKill =>
      (actions.contains('kill') && isRunning) || isPaused || isPending;
  bool get canRestart => isError && actions.contains('restart');

  bool get isBiliUpload => type == 'bili' || type == 'biliUpload';
  bool get isEncoding =>
      type == 'ffmpeg' || type == 'danmu' || type == 'flvRepair';

  double get effectiveProgress {
    if (children.isNotEmpty) {
      final sum = children.fold<double>(0, (acc, item) => acc + item.progress);
      return (sum / children.length).clamp(0, 100);
    }
    return progress.clamp(0, 100);
  }

  /// Concise 4-10 char subtitle matching our minimalist Queue specification.
  String get conciseSubtitle {
    if (isError) {
      final pct = effectiveProgress.round();
      if (error != null && error!.trim().isNotEmpty) {
        final clean = error!.trim();
        final shortErr = clean.length > 12
            ? '${clean.substring(0, 12)}…'
            : clean;
        return pct > 0 ? '$shortErr · $pct%' : shortErr;
      }
      return pct > 0 ? '任务中断 · $pct%' : '执行异常';
    }
    if (isPaused) {
      if (children.length > 1) {
        final done = children.where((c) => c.isCompleted).length + 1;
        return '已暂停 · P${done.clamp(1, children.length)}/P${children.length}';
      }
      return '已暂停';
    }
    if (isPending) return '排队中';
    if (isCanceled) return '已取消';
    if (isCompleted) {
      if (startTimeMs != null) {
        final dt = DateTime.fromMillisecondsSinceEpoch(
          startTimeMs! + durationMs,
        );
        final hh = dt.hour.toString().padLeft(2, '0');
        final mm = dt.minute.toString().padLeft(2, '0');
        return '$hh:$mm ${isBiliUpload ? '已投稿' : '已完成'}';
      }
      return isBiliUpload ? '已投稿' : '已完成';
    }

    // Running
    final parts = <String>[];
    if (customProgressMsg != null && customProgressMsg!.trim().isNotEmpty) {
      parts.add(customProgressMsg!.trim());
    }
    if (children.length > 1) {
      final cur = (children.where((c) => c.isCompleted).length + 1).clamp(
        1,
        children.length,
      );
      parts.add('P$cur/P${children.length}');
    }
    final p = effectiveProgress;
    if (parts.isEmpty && p > 2 && durationMs > 1000) {
      final remainSec = (((durationMs / 1000) / p) * (100 - p)).round().clamp(
        1,
        86400,
      );
      if (remainSec < 60) {
        parts.add('剩 $remainSec 秒');
      } else {
        parts.add('剩 ${(remainSec / 60).ceil()} 分钟');
      }
    }
    return parts.isEmpty ? '处理中' : parts.join(' · ');
  }

  QueueTaskItem copyWith({String? status, List<QueueTaskItem>? children}) {
    return QueueTaskItem(
      taskId: taskId,
      pid: pid,
      name: name,
      type: type,
      status: status ?? this.status,
      progress: progress,
      durationMs: durationMs,
      startTimeMs: startTimeMs,
      output: output,
      error: error,
      customProgressMsg: customProgressMsg,
      fileSizeBytes: fileSizeBytes,
      extra: extra,
      actions: actions,
      children: children ?? this.children,
    );
  }

  factory QueueTaskItem.fromJson(Map<String, dynamic> json) {
    final extra = json['extra'] is Map<String, dynamic>
        ? json['extra'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final rawActions = json['action'];
    final actions = rawActions is List
        ? rawActions.map((e) => e.toString()).toList()
        : const <String>[];

    return QueueTaskItem(
      taskId: (json['taskId'] ?? '').toString(),
      pid: json['pid']?.toString(),
      name: (json['name'] ?? '后台任务').toString(),
      type: (json['type'] ?? '').toString(),
      status: (json['status'] ?? 'pending').toString(),
      progress: (json['progress'] is num)
          ? (json['progress'] as num).toDouble()
          : 0.0,
      durationMs: (json['duration'] is num)
          ? (json['duration'] as num).toInt()
          : 0,
      startTimeMs: (json['startTime'] is num)
          ? (json['startTime'] as num).toInt()
          : null,
      output: json['output']?.toString(),
      error: json['error']?.toString(),
      customProgressMsg:
          (json['custsomProgressMsg'] ?? json['customProgressMsg'])?.toString(),
      fileSizeBytes: (extra['fileSize'] is num)
          ? (extra['fileSize'] as num).toInt()
          : null,
      extra: extra,
      actions: actions,
    );
  }

  /// Groups child `biliUpload` tasks into their parent `bili` task (exact `groupByPid` logic).
  static List<QueueTaskItem> groupByPid(List<QueueTaskItem> raw) {
    final childrenByPid = <String, List<QueueTaskItem>>{};
    final ids = raw.map((e) => e.taskId).toSet();
    for (final item in raw) {
      if (item.pid != null && ids.contains(item.pid)) {
        childrenByPid.putIfAbsent(item.pid!, () => []).add(item);
      }
    }
    return raw
        .where((item) => item.pid == null || !ids.contains(item.pid))
        .map(
          (item) => childrenByPid.containsKey(item.taskId)
              ? item.copyWith(children: childrenByPid[item.taskId])
              : item,
        )
        .toList();
  }
}

class PlatformUser {
  const PlatformUser({
    required this.uid,
    required this.name,
    required this.platform,
    this.avatar,
    this.expiresAtMs,
  });

  final int uid;
  final String name;
  final String platform; // 'bili' | 'douyu'
  final String? avatar;
  final int? expiresAtMs;

  int? remainingDays(DateTime now) {
    if (expiresAtMs == null || expiresAtMs! <= 0) return null;
    final diffMs = expiresAtMs! - now.millisecondsSinceEpoch;
    return (diffMs / (1000 * 60 * 60 * 24)).ceil();
  }

  bool isExpiringSoon(DateTime now) {
    final days = remainingDays(now);
    return days != null && days <= 5;
  }

  factory PlatformUser.fromBiliJson(Map<String, dynamic> json) {
    final rawExp = json['expires'];
    int? expMs;
    if (rawExp is num && rawExp > 0) {
      expMs = rawExp > 100000000000 ? rawExp.toInt() : (rawExp * 1000).toInt();
    }
    return PlatformUser(
      uid: (json['uid'] is num)
          ? (json['uid'] as num).toInt()
          : int.tryParse('${json['uid']}') ?? 0,
      name: (json['name'] ?? 'B站账号').toString(),
      platform: 'bili',
      avatar: json['face']?.toString(),
      expiresAtMs: expMs,
    );
  }

  factory PlatformUser.fromDouyuJson(Map<String, dynamic> json) {
    // The upstream does NOT expose a cookie expiry for Douyu accounts, so we
    // must not fabricate one (a made-up `updatedAt + 60d` used to surface fake
    // "valid for N days" text and bogus expiry notifications).
    final rawExp = json['expires'];
    int? expMs;
    if (rawExp is num && rawExp > 0) {
      expMs = rawExp > 100000000000 ? rawExp.toInt() : (rawExp * 1000).toInt();
    }
    return PlatformUser(
      uid: (json['uid'] is num)
          ? (json['uid'] as num).toInt()
          : int.tryParse('${json['uid']}') ?? 0,
      name: (json['name'] ?? '斗鱼账号').toString(),
      platform: 'douyu',
      avatar: json['avatar']?.toString(),
      expiresAtMs: expMs,
    );
  }
}

class DiskSpaceInfo {
  const DiskSpaceInfo({
    required this.totalGb,
    required this.freeGb,
    required this.usedGb,
    required this.usedPercentage,
  });

  final double totalGb;
  final double freeGb;
  final double usedGb;
  final double usedPercentage;

  int get totalBytes => (totalGb * 1024 * 1024 * 1024).round();
  int get freeBytes => (freeGb * 1024 * 1024 * 1024).round();

  /// Assuming ~3.3 GB/hour for 1080p60 live stream.
  int get estimatedRecordHours => (freeGb / 3.3).floor().clamp(0, 99999);

  double get usedFraction {
    if (totalGb <= 0) return (usedPercentage / 100).clamp(0.0, 1.0);
    return (usedGb / totalGb).clamp(0.0, 1.0);
  }

  /// Note: `biliLive-tools` `/common/diskSpace` returns `total`, `free`, `used` ALREADY in GB
  /// (e.g. `{ total: 195.8, free: 157.4, used: 38.4, usedPercentage: 19.61 }`).
  /// If a future build ever returns raw bytes (> 1,000,000), convert automatically.
  factory DiskSpaceInfo.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic v) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v) ?? 0.0;
      return 0.0;
    }

    var total = toDouble(json['total']);
    var free = toDouble(json['free']);
    var used = toDouble(json['used']);
    if (total > 1024 * 1024) {
      const gb = 1024.0 * 1024.0 * 1024.0;
      total /= gb;
      free /= gb;
      used /= gb;
    }

    return DiskSpaceInfo(
      totalGb: total,
      freeGb: free,
      usedGb: used,
      usedPercentage: toDouble(json['usedPercentage']),
    );
  }
}

class DanmuMessage {
  const DanmuMessage({
    required this.user,
    required this.text,
    this.isHighlight = false,
    this.badge,
  });

  final String user;
  final String text;
  final bool isHighlight;
  final String? badge;

  factory DanmuMessage.fromSseJson(Map<String, dynamic> json) {
    final type = (json['type'] ?? 'comment').toString();
    if (type == 'error') {
      return const DanmuMessage(user: '', text: '');
    }
    final sender = json['sender'] is Map<String, dynamic>
        ? json['sender'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final name = (sender['name'] ?? json['user'] ?? json['username'] ?? '观众')
        .toString();
    final content = (json['text'] ?? json['content'] ?? json['name'] ?? '')
        .toString();
    final price = json['price'] ?? json['cost'];

    if (type == 'super_chat' || type == 'sc' || (price is num && price > 0)) {
      final tag = (price is num && price > 0)
          ? '[SC ¥${price.round()}] '
          : '[SC] ';
      return DanmuMessage(
        user: '$tag$name',
        text: content.isEmpty ? '发送了醒目留言' : content,
        isHighlight: true,
        badge: 'SC',
      );
    }
    if (type == 'give_gift' || type == 'gift') {
      final giftName = (json['name'] ?? '礼物').toString();
      final count = json['count'] ?? 1;
      return DanmuMessage(
        user: '[礼物] $name',
        text: '投喂了 $giftName × $count',
        isHighlight: true,
        badge: '礼物',
      );
    }
    return DanmuMessage(user: name, text: content);
  }
}

class RecordHistoryEntry {
  const RecordHistoryEntry({
    required this.id,
    required this.title,
    required this.startTimeMs,
    this.durationSec,
    this.videoFilePath,
    this.danmaNum,
    this.liveStartTimeMs,
    this.recordEndTimeMs,
    this.interactNum,
    this.danmaDensity,
    this.streamerName,
  });

  final int id;
  final String title;
  final int startTimeMs;
  final int? durationSec;
  final String? videoFilePath;
  final int? danmaNum;
  final int? liveStartTimeMs;
  final int? recordEndTimeMs;
  final int? interactNum;
  final double? danmaDensity;
  final String? streamerName;

  bool get hasPlayableFile =>
      videoFilePath != null && videoFilePath!.trim().isNotEmpty;

  String get formattedDateTitle {
    final dt = DateTime.fromMillisecondsSinceEpoch(startTimeMs);
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final cleanTitle = title.trim().isEmpty ? '直播录像' : title.trim();
    return '$m月$d日 $cleanTitle';
  }

  String get metaLine {
    final parts = <String>[];
    if (durationSec != null && durationSec! > 0) {
      final hrs = durationSec! / 3600.0;
      if (hrs >= 0.1) {
        parts.add('${hrs.toStringAsFixed(1)} 小时');
      } else {
        parts.add('${(durationSec! / 60).ceil()} 分钟');
      }
    }
    if (danmaNum != null && danmaNum! > 0) {
      parts.add('$danmaNum 弹幕');
    }
    parts.add(hasPlayableFile ? '可直放' : '原片已归档');
    return parts.join(' · ');
  }

  factory RecordHistoryEntry.fromJson(Map<String, dynamic> json) {
    int parseMs(dynamic v) {
      if (v is num) {
        return v > 100000000000 ? v.toInt() : (v * 1000).toInt();
      }
      return DateTime.now().millisecondsSinceEpoch;
    }

    int? parseOptionalMs(dynamic v) {
      if (v is! num || v <= 0) return null;
      return v > 100000000000 ? v.toInt() : (v * 1000).toInt();
    }

    final startTimeMs = parseMs(
      json['record_start_time'] ?? json['live_start_time'],
    );
    final endTimeMs = parseOptionalMs(json['record_end_time']);
    return RecordHistoryEntry(
      id: (json['id'] is num) ? (json['id'] as num).toInt() : 0,
      title: (json['title'] ?? '').toString(),
      startTimeMs: startTimeMs,
      durationSec: (json['video_duration'] is num)
          ? (json['video_duration'] as num).round()
          : (endTimeMs == null
                ? null
                : ((endTimeMs - startTimeMs) / 1000).round()),
      videoFilePath: json['video_file']?.toString(),
      danmaNum: (json['danma_num'] is num)
          ? (json['danma_num'] as num).toInt()
          : null,
      liveStartTimeMs: parseOptionalMs(json['live_start_time']),
      recordEndTimeMs: endTimeMs,
      interactNum: (json['interact_num'] as num?)?.toInt(),
      danmaDensity: (json['danma_density'] as num?)?.toDouble(),
      streamerName: json['streamer_name']?.toString(),
    );
  }
}

class ResolvedChannel {
  const ResolvedChannel({
    required this.providerId,
    required this.channelId,
    required this.owner,
    required this.sourceUrl,
    this.uid,
    this.avatar,
  });

  final String providerId;
  final String channelId;
  final String owner;
  final String sourceUrl;

  /// 平台用户 ID。抖音是 sec_uid（`MS4wLjABAAAA...` 这种字符串），
  /// B站/斗鱼是数字 UID，小红书是字符串。所以统一按字符串保存，
  /// 不能再按 num 解析——否则抖音的 sec_uid 会被丢掉，房间添加后
  /// 服务端会因为缺 uid 把 mobile 接口降级成 web。
  final String? uid;

  /// 主播头像地址。电脑端添加房间时会把它写进 `extra.avatar`，
  /// 房间列表里的头像就是从这里读的（`liveInfo.avatar` 只在本次运行
  /// 真正拉过房间信息时才有，重启就空了），所以添加时必须有。
  final String? avatar;

  String get platformLabel {
    final p = providerId.toLowerCase();
    if (p.contains('bili')) return 'B站';
    if (p.contains('douyu')) return '斗鱼';
    if (p.contains('huya')) return '虎牙';
    if (p.contains('douyin')) return '抖音';
    if (p.contains('xhs')) return '小红书';
    return providerId;
  }

  factory ResolvedChannel.fromJson(
    Map<String, dynamic> json,
    String sourceUrl,
  ) {
    final rawAvatar = (json['avatar'] ?? '').toString().trim();
    return ResolvedChannel(
      providerId: (json['providerId'] ?? 'Bilibili').toString(),
      channelId: (json['channelId'] ?? '').toString(),
      owner: (json['owner'] ?? '直播间 ${json['channelId'] ?? ''}').toString(),
      sourceUrl: sourceUrl,
      uid: _parseUid(json['uid']),
      avatar: rawAvatar.startsWith('http') ? rawAvatar : null,
    );
  }
}

/// 平台的用户 ID 可能是数字（B站/斗鱼）也可能是字符串（抖音 sec_uid、
/// 小红书），统一转成非空字符串，空值返回 null。
String? _parseUid(Object? raw) {
  if (raw == null) return null;
  final text = raw.toString().trim();
  return text.isEmpty ? null : text;
}

String formatHms(int totalSeconds) {
  final h = (totalSeconds ~/ 3600).toString().padLeft(2, '0');
  final m = ((totalSeconds % 3600) ~/ 60).toString().padLeft(2, '0');
  final s = (totalSeconds % 60).toString().padLeft(2, '0');
  return '$h:$m:$s';
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var idx = 0;
  while (value >= 1024 && idx < units.length - 1) {
    value /= 1024;
    idx++;
  }
  return '${value.toStringAsFixed(value < 10 && idx > 1 ? 1 : 0)} ${units[idx]}';
}
