import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/baolive_models.dart';
import '../models/global_recorder_defaults.dart';
import '../theme/backdrop.dart';
import '../theme/flush_theme.dart';
import 'api_client.dart';
import 'app_log.dart';
import 'native_bridge.dart';
import 'recorder_snapshot.dart';
import 'room_view.dart';
import 'sse_client.dart';
import 'update_service.dart';

/// FNV-1a 32-bit, used for Android notification ids.
///
/// `String.hashCode` is only guaranteed to be stable **within one process**;
/// building notification ids from it meant a restart could address a different
/// slot, so "replace the existing notification" turned into duplicates. A fixed
/// hash also keeps room and task ids from colliding by salting them apart.
int stableNotificationId(String key, {int salt = 0}) {
  var hash = (0x811C9DC5 ^ (salt & 0xFFFFFFFF)) & 0xFFFFFFFF;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash & 0x7FFFFFFF;
}

/// Regex extractor for live room URLs pasted or shared from Bilibili / Douyu / Huya / Douyin / XHS.
final RegExp kLiveUrlRegex = RegExp(
  r'https?://(?:live\.bilibili\.com|b23\.tv|(?:www\.|m\.)?douyu\.com|(?:www\.|m\.)?huya\.com|live\.douyin\.com|v\.douyin\.com|xhslink\.com|www\.tiktok\.com)/[^\s"<>，。！]+',
  caseSensitive: false,
);

class SentinelSummary {
  const SentinelSummary({
    required this.isNormal,
    required this.message,
    required this.actionLabel,
    this.failedTask,
    this.targetTab,
  });

  final bool isNormal;
  final String message;
  final String actionLabel;
  final QueueTaskItem? failedTask;
  final int? targetTab;
}

/// Central `ChangeNotifier` micro-kernel controller (BaoCode WorkbenchServices style).
/// Zero reflection, zero codegen, surgical UI rebuilds.
class BaoLiveController extends ChangeNotifier {
  BaoLiveController() {
    api = BaoLiveApiClient(onUnauthorized: _handleUnauthorized);
  }

  late final BaoLiveApiClient api;
  final UpdateService updater = UpdateService();
  final FlutterSecureStorage _secure = const FlutterSecureStorage();
  SharedPreferences? _prefs;
  AppReleaseInfo? _availableUpdate;

  static const _kHostKey = 'baolive.host';
  static const _kPasskeyFallback = 'baolive.passkey.fallback';
  static const _kPaletteKey = 'baolive.palette';
  static const _kAppearanceKey = 'baolive.appearance_mode';
  static const _kRoomSortFieldKey = 'baolive.room_sort_field';
  static const _kRoomSortDescKey = 'baolive.room_sort_desc';
  static const _kLiveSwKey = 'baolive.sw_live';
  static const _kAlertSwKey = 'baolive.sw_alert';
  static const _kDiskSwKey = 'baolive.sw_disk';
  static const _kKeepAliveKey = 'baolive.keep_alive';
  static const _kRoomsGridKey = 'baolive.rooms_grid';
  static const _kHapticsKey = 'baolive.haptics';
  static const _kOnboardKey = 'baolive.onboarding_seen';
  static const _kLastClipKey = 'baolive.last_clip_url';
  static const _kMutedLiveRoomsKey = 'baolive.muted_live_rooms';
  static const _kDismissedUpdateKey = 'baolive.dismissed_update_version';
  static const _kBackdropKey = 'baolive.backdrop';
  static const _kBackdropStrengthKey = 'baolive.backdrop_strength';
  static const _kSnapshotKey = 'baolive.rooms_snapshot.v1';

  bool _booting = true;
  bool _authenticated = false;
  bool _refreshing = false;
  BaoPaletteId _palette = BaoPaletteId.cloudMulti;
  // 'system' | 'light' | 'dark'：深色模式可脱离系统单独设置。
  String _appearanceMode = 'system';
  BaoBackdropId _backdrop = BaoBackdropId.mist;
  // 装饰强度：0.55 淡 / 1.0 标准 / 1.6 浓。
  double _backdropStrength = 1.0;

  String _serverVersion = '';
  int _latencyMs = 0;

  List<RecorderItem> _recorders = const [];

  /// 上一次拉 `/recorder/list` 的错误。首页/录制页用它区分「真的没有房间」
  /// 和「这次读取失败」——以前两者都显示“还没有直播间”，看起来像房间全丢了。
  String? _roomsError;
  String? get roomsError => _roomsError;
  // 派生视图缓存：房间数据或筛选条件变了才重算，build() 里不再做 O(n) 排序。
  int _roomsRevision = 0;
  List<RecorderItem> _cachedSortedRooms = const [];
  List<RecorderItem> _cachedFilteredRooms = const [];
  int _cachedRecordingCount = 0;

  void _setRecorders(List<RecorderItem> list, {bool persist = true}) {
    _recorders = list;
    _roomsRevision++;
    if (list.isNotEmpty) _servingSnapshot = false;
    if (persist) _maybePersistSnapshot();
  }

  // ---- 本地快照：冷启动先出内容，网络回来再覆盖 ----

  DateTime? _snapshotAt;
  bool _servingSnapshot = false;
  DateTime? _snapshotWrittenAt;

  /// 当前展示的是上次退出前缓存的数据（还没拿到这次刷新结果）。
  bool get isServingSnapshot => _servingSnapshot;
  DateTime? get snapshotAt => _snapshotAt;

  void _loadSnapshot() {
    final snapshot = RecorderSnapshot.decode(_prefs?.getString(_kSnapshotKey));
    if (snapshot == null || !snapshot.isUsable) {
      _prefs?.remove(_kSnapshotKey);
      return;
    }
    _snapshotAt = snapshot.at;
    _snapshotWrittenAt = snapshot.at;
    _loadedOnce = true;
    _setRecorders(snapshot.rooms, persist: false);
    _servingSnapshot = true;
    AppLog.instance.info('boot', '已载入本地快照：${snapshot.rooms.length} 个房间');
  }

  /// 最多每 2 分钟落一次盘：全量 JSON 约 60~80KB，逐次刷新都写没必要。
  void _maybePersistSnapshot() {
    if (!_authenticated || _recorders.isEmpty) return;
    final now = DateTime.now();
    final last = _snapshotWrittenAt;
    if (last != null && now.difference(last) < const Duration(minutes: 2)) {
      return;
    }
    _snapshotWrittenAt = now;
    final encoded = RecorderSnapshot.encode(_recorders, now);
    unawaited(
      Future<void>(() async {
        await _prefs?.setString(_kSnapshotKey, encoded);
      }).catchError((Object e) {
        AppLog.swallow('boot', '写入本地快照', e, level: AppLogLevel.debug);
      }),
    );
  }

  List<QueueTaskItem> _tasks = const [];
  List<PlatformUser> _biliUsers = const [];
  List<PlatformUser> _douyuUsers = const [];
  DiskSpaceInfo? _diskSpace;

  /// 电脑端全局录制配置（`GET /config` 的 `recorder` 段）。房间设置里
  /// 「跟随全局」的字段靠它显示真实生效值，不再靠客户端硬编码猜。
  GlobalRecorderDefaults _globalDefaults = const GlobalRecorderDefaults.empty();
  bool _globalDefaultsLoaded = false;

  bool _liveNotifyEnabled = true;
  bool _alertNotifyEnabled = true;
  bool _diskNotifyEnabled = true;

  /// 后台保活：App 切到后台仍按低频继续拉列表，让「在线」状态和开播提醒
  /// 不掉线。关掉后后台完全不发请求（省电省流），只能靠前台刷新。
  bool _keepAliveEnabled = true;
  bool _roomsCardMode = true;
  bool _hapticsEnabled = true;
  bool _onboardingSeen = true;
  String _dismissedUpdateVersion = '';
  DateTime? _lastUpdateCheckAt;

  int _currentTab = 0; // 0:首页, 1:录制, 2:队列, 3:工具, 4:我的
  /// App 是否在前台；后台时不轮询 `/recorder/list`（一次 597KB 实测）。
  bool _appActive = true;
  DateTime? _lastPollAt; // 录制页筛选与排序（对齐桌面端 Recorder 工具条）。
  String _roomSearch = '';
  String _roomPlatform = ''; // '' = 全部平台
  String _roomStatus =
      ''; // '' | recording | idle | check-error | title-blocked
  String _roomMonitor = ''; // '' | '1' 自动 | '2' 手动
  String _roomSortField =
      ''; // '' | living | state | monitorStatus | recordTime
  bool _roomSortDesc = true;

  /// 任务队列筛选（对齐 biliLive-tools：类型下拉 + 状态多选）。
  String _queueTypeFilter = ''; // '' 表示全部类型
  final Set<String> _queueStatusFilters = <String>{
    'pending',
    'running',
    'paused',
    'completed',
    'error',
    'canceled',
  };

  // Pending quick-add URL detected from OS share intent or clipboard
  String? _pendingQuickAddUrl;
  String? _pendingRouteRoomId;

  // Background polling, 1s clock tick for recording timers, and SSE task stream
  Timer? _pollTimer;
  Timer? _clockTimer;
  BaoSseSubscription? _taskSse;

  /// Second-level ticker used by the "录制时长" labels. It is a dedicated
  /// [ValueNotifier] on purpose: the 1s tick must NOT go through
  /// `notifyListeners()`, otherwise the whole app (MaterialApp + all tabs)
  /// rebuilds every second while a room is recording.
  final ValueNotifier<DateTime> clockTick = ValueNotifier<DateTime>(
    DateTime.now(),
  );

  /// Palette-only notifier so `MaterialApp` (theme) can rebuild without
  /// subscribing to the whole controller.
  final ValueNotifier<BaoPaletteId> paletteTick = ValueNotifier<BaoPaletteId>(
    BaoPaletteId.cloudMulti,
  );

  /// Appearance-only notifier（system / light / dark），与配色独立。
  final ValueNotifier<String> appearanceTick = ValueNotifier<String>('system');

  // State tracking for key event notifications
  final Set<String> _knownLiveIds = <String>{};
  final Set<String> _mutedLiveRoomIds = <String>{};
  final Set<String> _knownFailedTaskIds = <String>{};

  void setRoomLiveNotifyCached(String roomId, bool enabled) {
    if (enabled) {
      _mutedLiveRoomIds.remove(roomId);
    } else {
      _mutedLiveRoomIds.add(roomId);
    }
    // Persist so a per-room "开播提醒" switch survives restarts.
    _prefs?.setStringList(_kMutedLiveRoomsKey, _mutedLiveRoomIds.toList());
  }

  bool _notifiedLowDisk = false;
  bool _notifiedCookieExpiring = false;
  bool _hasBaselineSnapshot = false;
  bool _loadedOnce = false;

  /// True once the first full refresh after login/boot has finished
  /// (successfully or not), so screens can wait for real data.
  bool get hasLoadedOnce => _loadedOnce;

  // Getters
  bool get isBooting => _booting;
  bool get isAuthenticated => _authenticated;
  bool get isRefreshing => _refreshing;
  BaoPaletteId get palette => _palette;
  String get appearanceMode => _appearanceMode;
  BaoBackdropId get backdrop => _backdrop;
  double get backdropStrength => _backdropStrength;
  String get backdropStrengthLabel =>
      _backdropStrength < 0.8 ? '淡' : (_backdropStrength > 1.3 ? '浓' : '标准');
  String get serverHost => api.baseUrl;
  String get savedPasskey => api.passkey;
  String get serverVersion => _serverVersion;
  int get latencyMs => _latencyMs;

  List<RecorderItem> get recorders => _recorders;

  /// 当前筛选 / 排序条件（与电脑端 Recorder 工具条一致）。
  RoomViewQuery get roomViewQuery => RoomViewQuery(
    search: _roomSearch.trim(),
    platform: _roomPlatform,
    status: _roomStatus,
    monitor: _roomMonitor,
    sortField: _roomSortField,
    sortDesc: _roomSortDesc,
  );

  /// 权重顺序的房间列表（首页监控墙用），随 `_recorders` 变化一次算好。
  List<RecorderItem> get sortedRooms {
    _ensureRoomCaches();
    return _cachedSortedRooms;
  }

  /// 过滤 + 排序后的房间列表（录制页用）。
  List<RecorderItem> get filteredRooms {
    _ensureRoomCaches();
    return _cachedFilteredRooms;
  }

  int _cachedViewRevision = -1;
  String _cachedViewSignature = '';

  void _ensureRoomCaches() {
    final query = roomViewQuery;
    final signature = query.signature;
    if (_cachedViewRevision == _roomsRevision &&
        _cachedViewSignature == signature) {
      return;
    }
    _cachedViewRevision = _roomsRevision;
    _cachedViewSignature = signature;
    _cachedSortedRooms = sortRoomsByWeight(_recorders);
    _cachedRecordingCount = countRecording(_recorders);
    _cachedFilteredRooms = filterAndSortRooms(_recorders, query);
  }

  List<QueueTaskItem> get tasks => _tasks;
  List<PlatformUser> get biliUsers => _biliUsers;
  List<PlatformUser> get douyuUsers => _douyuUsers;
  DiskSpaceInfo? get diskSpace => _diskSpace;

  /// 电脑端全局录制配置；未加载时为空对象（调用方回落到代码默认值）。
  GlobalRecorderDefaults get globalDefaults => _globalDefaults;

  /// 主动拉一次 `GET /config` 并刷新全局录制配置缓存。
  Future<GlobalRecorderDefaults> loadGlobalDefaults({
    bool force = false,
  }) async {
    if (_globalDefaultsLoaded && !force) return _globalDefaults;
    try {
      final config = await api.getAppConfig();
      _globalDefaults = GlobalRecorderDefaults.fromAppConfig(config);
      _globalDefaultsLoaded = true;
      notifyListeners();
    } catch (e) {
      AppLog.swallow('config', '读取电脑端全局录制配置', e);
    }
    return _globalDefaults;
  }

  bool get liveNotifyEnabled => _liveNotifyEnabled;
  bool get alertNotifyEnabled => _alertNotifyEnabled;
  bool get diskNotifyEnabled => _diskNotifyEnabled;
  bool get keepAliveEnabled => _keepAliveEnabled;
  bool get roomsCardMode => _roomsCardMode;
  bool get hapticsEnabled => _hapticsEnabled;
  bool get onboardingSeen => _onboardingSeen;

  void markOnboardingSeen() {
    if (_onboardingSeen) return;
    _onboardingSeen = true;
    _prefs?.setBool(_kOnboardKey, true);
    notifyListeners();
  }

  /// 「不再提示」类弹窗的本地记忆（对齐电脑端 `showAgainKey`）。
  static const String _kDialogMutePrefix = 'dialog_muted_';

  bool isDialogMuted(String key) =>
      _prefs?.getBool('$_kDialogMutePrefix$key') ?? false;

  Future<void> muteDialog(String key) async {
    await _prefs?.setBool('$_kDialogMutePrefix$key', true);
  }

  int _tourRun = 0;
  int get tourRun => _tourRun;

  /// Test/preview only: show the main shell with sample data, no server.
  @visibleForTesting
  void debugSeed({
    required List<RecorderItem> recorders,
    List<QueueTaskItem> tasks = const [],
    List<PlatformUser> biliUsers = const [],
    List<PlatformUser> douyuUsers = const [],
    DiskSpaceInfo? disk,
    int latencyMs = 38,
    bool loaded = true,
    bool? onboardingSeen,
    AppReleaseInfo? availableUpdate,
  }) {
    _booting = false;
    _authenticated = true;
    _loadedOnce = loaded;
    if (onboardingSeen != null) _onboardingSeen = onboardingSeen;
    if (availableUpdate != null) _availableUpdate = availableUpdate;
    _setRecorders(recorders, persist: false);
    _tasks = tasks;
    _biliUsers = biliUsers;
    _douyuUsers = douyuUsers;
    _diskSpace = disk;
    _latencyMs = latencyMs;
    notifyListeners();
  }

  /// Replays the home-screen spotlight tour (from 我的 → 使用教程).
  void replayTutorial() {
    _onboardingSeen = false;
    _tourRun++;
    _currentTab = 0;
    notifyListeners();
  }

  int get currentTab => _currentTab;
  String get roomSearch => _roomSearch;
  String get roomPlatform => _roomPlatform;
  String get roomStatus => _roomStatus;
  String get roomMonitor => _roomMonitor;
  String get roomSortField => _roomSortField;
  bool get roomSortDesc => _roomSortDesc;
  String get queueTypeFilter => _queueTypeFilter;
  Set<String> get queueStatusFilters => Set.unmodifiable(_queueStatusFilters);
  String? get pendingQuickAddUrl => _pendingQuickAddUrl;
  String? get pendingRouteRoomId => _pendingRouteRoomId;
  AppReleaseInfo? get availableUpdate => _availableUpdate;
  bool get hasAppUpdate => _availableUpdate != null;
  String get dismissedUpdateVersion => _dismissedUpdateVersion;

  /// Newer release that should auto-prompt the user (null if already dismissed).
  AppReleaseInfo? get pendingUpdatePrompt {
    final rel = _availableUpdate;
    if (rel == null) return null;
    if (rel.version == _dismissedUpdateVersion) return null;
    return rel;
  }

  int get recordingCount {
    _ensureRoomCaches();
    return _cachedRecordingCount;
  }

  int get activeQueueCount => _tasks.where((t) => t.isActive).length;
  bool get hasQueueError => _tasks.any((t) => t.isError);
  bool get hasAccountWarning {
    final now = DateTime.now();
    return _biliUsers.any((u) => u.isExpiringSoon(now)) ||
        _douyuUsers.any((u) => u.isExpiringSoon(now));
  }

  /// Reclaimable bytes from completed FFmpeg / burn output tasks.
  int get reclaimableBytes {
    var sum = 0;
    for (final t in _tasks) {
      if (t.isCompleted && t.isEncoding && t.fileSizeBytes != null) {
        sum += t.fileSizeBytes!;
      }
    }
    return sum;
  }

  SentinelSummary get sentinel {
    for (final t in _tasks) {
      if (t.isError) {
        final pct = t.effectiveProgress.round();
        final suffix = pct > 0 ? ' ($pct%)' : '';
        return SentinelSummary(
          isNormal: false,
          message: '${t.name}异常$suffix',
          actionLabel: t.canRestart ? '续传 ›' : '查看 ›',
          failedTask: t,
          targetTab: 2,
        );
      }
    }
    final now = DateTime.now();
    for (final u in [..._biliUsers, ..._douyuUsers]) {
      final days = u.remainingDays(now);
      if (days != null && days <= 3) {
        return SentinelSummary(
          isNormal: false,
          message:
              '${u.platform == 'bili' ? 'B站' : '斗鱼'}账号 ${u.name} 剩 ${days.clamp(0, 99)} 天过期',
          actionLabel: '续期 ›',
          targetTab: 4,
        );
      }
    }
    if (_diskSpace != null && _diskSpace!.freeGb < 15) {
      return SentinelSummary(
        isNormal: false,
        message: '服务器可用磁盘仅剩 ${_diskSpace!.freeGb.toStringAsFixed(1)} GB',
        actionLabel: '清理 ›',
        targetTab: 4,
      );
    }
    return const SentinelSummary(
      isNormal: true,
      message: '全部录制与投稿队列运行正常',
      actionLabel: '正常',
      targetTab: 2,
    );
  }

  Future<void> init() async {
    unawaited(AppLog.instance.ensureSink());
    AppLog.instance.info('boot', '应用启动，读取本地配置');
    _prefs = await SharedPreferences.getInstance();
    _palette = BaoPaletteId.fromKey(_prefs?.getString(_kPaletteKey));
    paletteTick.value = _palette;
    _appearanceMode = _prefs?.getString(_kAppearanceKey) ?? 'system';
    _backdrop = BaoBackdropId.fromKey(_prefs?.getString(_kBackdropKey));
    _backdropStrength = (_prefs?.getDouble(_kBackdropStrengthKey) ?? 1.0)
        .clamp(0.4, 2.0)
        .toDouble();
    appearanceTick.value = _appearanceMode;
    _liveNotifyEnabled = _prefs?.getBool(_kLiveSwKey) ?? true;
    _alertNotifyEnabled = _prefs?.getBool(_kAlertSwKey) ?? true;
    _diskNotifyEnabled = _prefs?.getBool(_kDiskSwKey) ?? true;
    _keepAliveEnabled = _prefs?.getBool(_kKeepAliveKey) ?? true;
    _roomsCardMode = _prefs?.getBool(_kRoomsGridKey) ?? true;
    _roomSortField = _prefs?.getString(_kRoomSortFieldKey) ?? '';
    _roomSortDesc = _prefs?.getBool(_kRoomSortDescKey) ?? true;
    _hapticsEnabled = _prefs?.getBool(_kHapticsKey) ?? true;
    _onboardingSeen = _prefs?.getBool(_kOnboardKey) ?? false;
    _dismissedUpdateVersion = _prefs?.getString(_kDismissedUpdateKey) ?? '';
    _mutedLiveRoomIds
      ..clear()
      ..addAll(_prefs?.getStringList(_kMutedLiveRoomsKey) ?? const <String>[]);

    final savedHost = _prefs?.getString(_kHostKey) ?? '';
    // 原生通道初始化和下面的安全存储读取并行，别串着等。
    NativeBridge.instance.onSharedText = handleIncomingShareText;
    NativeBridge.instance.onNotificationRoute = _handleNotificationRoute;
    final bridgeReady = NativeBridge.instance.init();

    String savedKey = '';
    try {
      savedKey =
          (await _secure
              .read(key: 'baolive_passkey')
              .timeout(const Duration(seconds: 2))) ??
          '';
    } catch (e) {
      // 安全存储偶发解密失败（换机/重装）时按"没存 key"处理，但留痕。
      AppLog.swallow('auth', '读取已保存的 passkey', e, level: AppLogLevel.debug);
    }
    // The secure store may be unavailable on this ROM; in that case the key was
    // written to the (plain) prefs fallback, so read it whenever secure read
    // yields nothing — not only when it throws.
    if (savedKey.isEmpty) {
      savedKey = _prefs?.getString(_kPasskeyFallback) ?? '';
    }

    await bridgeReady;

    if (savedHost.isNotEmpty && savedKey.isNotEmpty) {
      api.configure(baseUrl: savedHost, passkey: savedKey);
      // 先把界面放出来：连接自检和首个列表刷新都走后台，
      // 不再让整页白屏等 testConnection 返回。
      _authenticated = true;
      // 上一份房间数据先顶上，网络回来再替换（弱网首屏不再空白）。
      _loadSnapshot();
      _startLiveLoops();
      _syncMonitorService();
      _booting = false;
      notifyListeners();
      unawaited(refreshAll());
      unawaited(_verifyBootConnection(savedHost, savedKey));
    }

    _booting = false;
    notifyListeners();
    unawaited(checkAppUpdate(silent: true));
  }

  /// 启动后的连接自检：补齐服务端版本与延迟；key 失效才退回登录页。
  ///
  /// 这一步不能挡首帧——界面已经先出来了，这里只做后台校正。
  Future<void> _verifyBootConnection(String host, String key) async {
    try {
      final check = await api.testConnection(hostInput: host, keyInput: key);
      _serverVersion = check.version;
      _latencyMs = check.latencyMs;
      AppLog.instance.info(
        'boot',
        '已连接 ${api.baseUrl} · 服务端 ${check.version} · ${check.latencyMs}ms',
      );
      notifyListeners();
    } on ApiAuthException {
      await _clearSavedKeyOnly();
      _authenticated = false;
      notifyListeners();
    } catch (e) {
      // 网络暂时不可达：保留凭据，交给后台轮询重试。
      AppLog.swallow('boot', '启动自检连接服务端', e, level: AppLogLevel.debug);
    }
  }

  Future<AppReleaseInfo?> checkAppUpdate({bool silent = false}) async {
    _lastUpdateCheckAt = DateTime.now();
    try {
      final newer = await updater.checkForNewerRelease();
      _availableUpdate = newer;
      notifyListeners();
      return newer;
    } catch (_) {
      if (!silent) rethrow;
      return null;
    }
  }

  Future<void> checkAppUpdateIfStale({
    Duration minInterval = const Duration(hours: 3),
  }) async {
    final last = _lastUpdateCheckAt;
    if (last != null && DateTime.now().difference(last) < minInterval) {
      return;
    }
    await checkAppUpdate(silent: true);
  }

  Future<void> dismissUpdatePrompt(String version) async {
    if (_dismissedUpdateVersion == version) return;
    _dismissedUpdateVersion = version;
    await _prefs?.setString(_kDismissedUpdateKey, version);
    notifyListeners();
  }

  void triggerHaptic() {
    if (_hapticsEnabled) {
      HapticFeedback.selectionClick();
    }
  }

  void cyclePalette() {
    setPalette(_palette.next());
  }

  void setPalette(BaoPaletteId next) {
    if (_palette == next) return;
    _palette = next;
    paletteTick.value = next;
    _prefs?.setString(_kPaletteKey, _palette.key);
    triggerHaptic();
    notifyListeners();
  }

  void cycleBackdrop() {
    setBackdrop(_backdrop.next());
  }

  void setBackdrop(BaoBackdropId next) {
    if (_backdrop == next) return;
    _backdrop = next;
    _prefs?.setString(_kBackdropKey, next.key);
    triggerHaptic();
    notifyListeners();
  }

  void setBackdropStrength(double value) {
    final next = value.clamp(0.4, 2.0).toDouble();
    if ((_backdropStrength - next).abs() < 0.01) return;
    _backdropStrength = next;
    _prefs?.setDouble(_kBackdropStrengthKey, next);
    triggerHaptic();
    notifyListeners();
  }

  void setAppearanceMode(String mode) {
    if (mode != 'system' && mode != 'light' && mode != 'dark') return;
    if (_appearanceMode == mode) return;
    _appearanceMode = mode;
    appearanceTick.value = mode;
    _prefs?.setString(_kAppearanceKey, mode);
    triggerHaptic();
    notifyListeners();
  }

  void setRoomsCardMode(bool card) {
    if (_roomsCardMode == card) return;
    _roomsCardMode = card;
    _prefs?.setBool(_kRoomsGridKey, card);
    triggerHaptic();
    notifyListeners();
  }

  void setHapticsEnabled(bool enabled) {
    _hapticsEnabled = enabled;
    _prefs?.setBool(_kHapticsKey, enabled);
    if (enabled) HapticFeedback.selectionClick();
    notifyListeners();
  }

  void setTab(int idx) {
    if (_currentTab == idx) return;
    _currentTab = idx;
    triggerHaptic();
    notifyListeners();
  }

  void setRoomSearch(String value) {
    if (_roomSearch == value) return;
    _roomSearch = value;
    notifyListeners();
  }

  void setRoomPlatform(String value) {
    if (_roomPlatform == value) return;
    _roomPlatform = value;
    notifyListeners();
  }

  void setRoomStatus(String value) {
    if (_roomStatus == value) return;
    _roomStatus = value;
    notifyListeners();
  }

  void setRoomMonitor(String value) {
    if (_roomMonitor == value) return;
    _roomMonitor = value;
    notifyListeners();
  }

  void setRoomSortField(String value) {
    if (_roomSortField == value) return;
    _roomSortField = value;
    _prefs?.setString(_kRoomSortFieldKey, value);
    notifyListeners();
  }

  void toggleRoomSortDirection() {
    _roomSortDesc = !_roomSortDesc;
    _prefs?.setBool(_kRoomSortDescKey, _roomSortDesc);
    notifyListeners();
  }

  void setQueueTypeFilter(String type) {
    if (_queueTypeFilter == type) return;
    _queueTypeFilter = type;
    notifyListeners();
  }

  void toggleQueueStatus(String status) {
    if (_queueStatusFilters.contains(status)) {
      // 至少保留一个状态，避免出现空白列表。
      if (_queueStatusFilters.length == 1) return;
      _queueStatusFilters.remove(status);
    } else {
      _queueStatusFilters.add(status);
    }
    notifyListeners();
  }

  bool isQueueStatusSelected(String status) =>
      _queueStatusFilters.contains(status);

  /// 全选 / 反选所有状态（对齐 biliLive-tools 状态多选组）。
  void toggleAllQueueStatuses() {
    const all = {
      'pending',
      'running',
      'paused',
      'completed',
      'error',
      'canceled',
    };
    if (_queueStatusFilters.length == all.length) {
      _queueStatusFilters
        ..clear()
        ..add('running');
    } else {
      _queueStatusFilters
        ..clear()
        ..addAll(all);
    }
    notifyListeners();
  }

  void setLiveNotify(bool v) {
    _liveNotifyEnabled = v;
    _prefs?.setBool(_kLiveSwKey, v);
    notifyListeners();
  }

  void setAlertNotify(bool v) {
    _alertNotifyEnabled = v;
    _prefs?.setBool(_kAlertSwKey, v);
    notifyListeners();
  }

  void setDiskNotify(bool v) {
    _diskNotifyEnabled = v;
    _prefs?.setBool(_kDiskSwKey, v);
    notifyListeners();
  }

  /// 后台保活开关。关掉时立刻停止后台轮询，但常驻通知保留（进程还在，
  /// 只是不发请求）；打开后按低频继续刷新，服务端与开播提醒都不掉线。
  void setKeepAlive(bool v) {
    _keepAliveEnabled = v;
    _prefs?.setBool(_kKeepAliveKey, v);
    if (!v) {
      _serviceBody = '';
      _servicePushedAt = null;
    }
    AppLog.instance.info('service', v ? '后台保活已开启' : '后台保活已关闭');
    unawaited(_syncMonitorService());
    notifyListeners();
  }

  Future<VersionCheckResult> testServer({
    required String host,
    required String key,
  }) {
    return api.testConnection(hostInput: host, keyInput: key);
  }

  Future<VersionCheckResult> connectAndLogin({
    required String host,
    required String key,
  }) async {
    final res = await api.testConnection(hostInput: host, keyInput: key);
    api.configure(baseUrl: res.normalizedHost, passkey: key.trim());

    await _prefs?.setString(_kHostKey, res.normalizedHost);
    try {
      await _secure
          .write(key: 'baolive_passkey', value: key.trim())
          .timeout(const Duration(seconds: 2));
      // Secure write succeeded: drop any stale plaintext fallback.
      await _prefs?.remove(_kPasskeyFallback);
    } catch (_) {
      await _prefs?.setString(_kPasskeyFallback, key.trim());
    }

    _serverVersion = res.version;
    _latencyMs = res.latencyMs;
    _authenticated = true;
    _currentTab = 0;
    _hasBaselineSnapshot = false;
    _loadedOnce = false;
    _startLiveLoops();
    _syncMonitorService();
    notifyListeners();
    await refreshAll();
    return res;
  }

  Future<void> logout() async {
    _stopLiveLoops();
    _syncMonitorService();
    await _clearSavedKeyOnly();
    _authenticated = false;
    _setRecorders(const []);
    _snapshotAt = null;
    _servingSnapshot = false;
    _tasks = const [];
    _biliUsers = const [];
    _douyuUsers = const [];
    _diskSpace = null;
    _globalDefaults = const GlobalRecorderDefaults.empty();
    _globalDefaultsLoaded = false;
    notifyListeners();
  }

  void _handleUnauthorized() {
    if (!_authenticated) return;
    AppLog.instance.warn('auth', '访问密码失效，已登出');
    logout();
  }

  /// Keeps a low-importance foreground service alive while monitoring.
  ///
  /// Without it Android freezes the Dart isolate a few minutes after the app
  /// leaves the foreground, so the 12 s poller stops and `_evaluateKeyAlerts`
  /// never sees the transition into "live" — the open-stream notification was
  /// silently lost until the user re-opened the app.
  /// 最近一次推给前台服务的文案与时间，用来判断要不要重发。
  String _serviceBody = '';
  DateTime? _servicePushedAt;

  Future<void> _syncMonitorService() async {
    final wanted = _authenticated;
    try {
      if (wanted) {
        final body = _recorders.isEmpty
            ? '正在同步直播间状态'
            : '${_recorders.length} 个房间 · 开播提醒已开启';
        _serviceBody = body;
        _servicePushedAt = DateTime.now();
        await NativeBridge.instance.startMonitorService(
          title: 'biliLive 监控中',
          body: body,
        );
        AppLog.instance.info('service', '前台监控服务已启动');
      } else {
        _serviceBody = '';
        _servicePushedAt = null;
        await NativeBridge.instance.stopMonitorService();
        AppLog.instance.info('service', '前台监控服务已停止');
      }
    } catch (e) {
      AppLog.swallow('service', '切换前台服务', e);
    }
  }

  /// 房间数变化时更新常驻通知文案；数字没变则每 10 分钟才重发一次，
  /// 避免 12s 轮询每次都跨 MethodChannel 调一次服务。
  void _refreshServiceBody() {
    if (!_authenticated) return;
    final body = _recorders.isEmpty
        ? '正在同步直播间状态'
        : '${_recorders.length} 个房间 · 开播提醒已开启';
    final last = _servicePushedAt;
    if (body == _serviceBody &&
        last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 10)) {
      return;
    }
    unawaited(_syncMonitorService());
  }

  Future<void> _clearSavedKeyOnly() async {
    try {
      await _secure
          .delete(key: 'baolive_passkey')
          .timeout(const Duration(seconds: 2));
    } catch (e) {
      AppLog.swallow('auth', '清除本地 passkey', e, level: AppLogLevel.debug);
    }
    await _prefs?.remove(_kPasskeyFallback);
  }

  void _startLiveLoops() {
    _stopLiveLoops();
    // `/recorder/list` 全量一次约 597KB（883 个房间实测），12s 一拉就是
    // ≈3MB/分钟。所以改成 5s 粗粒度计时 + 自适应目标间隔：
    // 有直播/录制中 10s，全空闲 25s；App 不在前台时完全不拉。
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      // 以前这里 `if (!_appActive) return;`：App 一进后台就彻底不拉列表，
      // 于是「后台挂着」等于离线——首页显示的在线状态不再更新，开播提醒
      // 也要等回前台才有。现在改成：后台仍然轮询，只是把间隔拉长到
      // 120 秒（配合 ETag，内容没变时只花响应头）；用户在「我的」里关掉
      // 后台保活后，后台才真的完全停手。
      final bool foreground = _appActive;
      if (!foreground && !_keepAliveEnabled) return;
      final busy = _recorders.any((r) => r.living || r.isRecording);
      // 用户明确要求「不怕走下行的流量，按性能最好的来」，所以这里不再
      // 抠 597KB：前台有直播/录制 10 秒一次（开播、下播、观看人数基本
      // 跟手），全空闲 30 秒一次；后台 60 秒一次保证「挂着也在线」。
      // 流量兜底交给 api_client 的 ETag：内容没变时只花响应头。
      final targetSec = foreground ? (busy ? 10 : 30) : 60;
      final last = _lastPollAt;
      if (last != null &&
          DateTime.now().difference(last) < Duration(seconds: targetSec)) {
        return;
      }
      _lastPollAt = DateTime.now();
      refreshAll(silent: true);
    });
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_recorders.any((r) => r.isRecording)) {
        // Only bumps the dedicated ticker, never the whole app notifier.
        clockTick.value = DateTime.now();
      }
    });
    _taskSse = BaoSseSubscription(
      uriBuilder: api.buildRunningTaskSseUri,
      // `/sse/task/runningNum` pushes a frame on every queue mutation; a fan-out
      // of parallel downloads used to trigger one `/task` request per frame.
      // Coalesce bursts into a single refresh.
      onData: (_) => _scheduleTaskRefresh(),
    )..start();
  }

  Timer? _taskRefreshTimer;

  void _scheduleTaskRefresh() {
    if (_taskRefreshTimer?.isActive ?? false) return;
    _taskRefreshTimer = Timer(
      const Duration(milliseconds: 700),
      () => refreshTasksOnly(),
    );
  }

  void _stopLiveLoops() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _clockTimer?.cancel();
    _clockTimer = null;
    _taskRefreshTimer?.cancel();
    _taskRefreshTimer = null;
    _taskSse?.dispose();
    _taskSse = null;
  }

  Future<void> refreshTasksOnly() async {
    if (!_authenticated) return;
    // 队列页 2 秒一次、SSE 每帧一次、手动下拉都会打进来，之前没有
    // single-flight，慢网络下会并发叠出多条 `/task` 请求。
    final inflight = _tasksInFlight;
    if (inflight != null) return inflight;
    final future = _runRefreshTasks().whenComplete(() {
      _tasksInFlight = null;
    });
    _tasksInFlight = future;
    return future;
  }

  Future<void>? _tasksInFlight;

  Future<void> _runRefreshTasks() async {
    try {
      final list = await api.getTasks();
      _tasks = list;
      _evaluateKeyAlerts();
      notifyListeners();
    } catch (e) {
      AppLog.swallow('task', '刷新任务队列', e);
    }
  }

  Future<void>? _refreshInFlight;

  /// 手动开始 / 停止录制，行为对齐电脑端卡片上的同名按钮：
  /// 调 `/recorder/:id/start` 或 `/recorder/:id/stop`，成功后立刻拉一次列表，
  /// 让卡片上的「录制中」脉冲点和时长不再等下一轮轮询才更新。
  Future<void> setRoomRecording(
    RecorderItem room, {
    required bool start,
  }) async {
    if (start) {
      await api.startRecord(room.id);
    } else {
      await api.stopRecord(room.id);
    }
    await refreshAll(silent: true);
  }

  /// 由 `main.dart` 的 lifecycle 回调驱动：进后台停轮询，回前台立刻补一次。
  void setAppActive(bool active) {
    if (_appActive == active) return;
    _appActive = active;
    if (active) {
      _lastPollAt = DateTime.now();
      unawaited(refreshAll(silent: true));
    }
  }

  /// Single-flight refresh: the 12s poller, pull-to-refresh, SSE-triggered
  /// updates and lifecycle resumes all funnel here, so slow networks can no
  /// longer stack overlapping request batches that race on `_recorders`.
  Future<void> refreshAll({bool silent = false, bool enrich = false}) {
    final inflight = _refreshInFlight;
    if (inflight != null) return inflight;
    final future = _runRefreshAll(silent: silent, enrich: enrich).whenComplete(
      () {
        _refreshInFlight = null;
      },
    );
    _refreshInFlight = future;
    return future;
  }

  Future<void> _runRefreshAll({
    required bool silent,
    bool enrich = false,
  }) async {
    if (!_authenticated) return;
    if (!silent) {
      _refreshing = true;
      notifyListeners();
    }

    try {
      // 不再向上游发“全房间批量查询”：`/recorder/manager/live-info` 没有缓存，
      // 电脑端会把每个房间真实请求一遍（Promise.all 全并发、无节流），与电脑端
      // 监控线程池叠加时容易让一批房间同时被平台风控（抖音 444）。
      // 列表数据直接读 `/recorder/list` 的内存快照；对缺头像/标题的房间去
      // 平台补，只在用户**手动下拉刷新**时做，且一次最多几个。
      final enrichMissing = enrich;

      final results = await Future.wait<Object?>([
        api.pingVersion().then<Object?>((v) => v).catchError((_) => null),
        api
            .getRecorders(enrichMissing: enrichMissing)
            .then<Object?>((v) {
              _roomsError = null;
              return v;
            })
            .catchError((Object e) {
              // 列表拉不到时绝不覆盖已有数据：917 间房的列表一次失败就变空，
              // 用户看到的就是“直接全没了”。保留旧数据 + 暴露错误，
              // 由界面提示“读取失败，点这里重试”。
              _roomsError = e.toString();
              AppLog.swallow('refresh', '拉取直播间列表', e);
              return null;
            }),
        api.getTasks().then<Object?>((v) => v).catchError((_) => null),
        api.getDiskSpace().then<Object?>((v) => v).catchError((_) => null),
        api.getBiliUsers().then<Object?>((v) => v).catchError((_) => null),
        api.getDouyuUsers().then<Object?>((v) => v).catchError((_) => null),
        api.getAppConfig().then<Object?>((v) => v).catchError((_) => null),
      ]);

      final ping = results[0];
      if (ping is (String, int)) {
        if (ping.$1.isNotEmpty) _serverVersion = ping.$1;
        _latencyMs = ping.$2;
      }
      if (results[1] is List<RecorderItem>) {
        final prevById = {for (final r in _recorders) r.id: r};
        _setRecorders(
          (results[1] as List<RecorderItem>).map((r) {
            final prev = prevById[r.id];
            if (prev == null) return r;
            return r.copyWith(
              ownerName:
                  (r.ownerName.startsWith('直播间 ') &&
                      !prev.ownerName.startsWith('直播间 '))
                  ? prev.ownerName
                  : null,
              avatarUrl: r.avatarUrl ?? prev.avatarUrl,
              coverUrl: r.coverUrl ?? prev.coverUrl,
            );
          }).toList(),
        );
      }
      if (results[2] is List<QueueTaskItem>) {
        _tasks = results[2] as List<QueueTaskItem>;
      }
      if (results[3] is DiskSpaceInfo) {
        _diskSpace = results[3] as DiskSpaceInfo;
      }
      if (results[4] is List<PlatformUser>) {
        _biliUsers = results[4] as List<PlatformUser>;
      }
      if (results[5] is List<PlatformUser>) {
        _douyuUsers = results[5] as List<PlatformUser>;
      }
      if (results[6] is Map<String, dynamic>) {
        _globalDefaults = GlobalRecorderDefaults.fromAppConfig(
          results[6] as Map<String, dynamic>,
        );
        _globalDefaultsLoaded = true;
      }

      _evaluateKeyAlerts();
      _refreshServiceBody();
    } finally {
      _refreshing = false;
      _loadedOnce = true;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // 4 Key Event Push Notifications (Open stream, Upload stuck, Low disk, Cookie)
  // ---------------------------------------------------------------------------

  void _evaluateKeyAlerts() {
    if (!_hasBaselineSnapshot) {
      _knownLiveIds
        ..clear()
        ..addAll(
          _recorders.where((r) => r.isRecording || r.living).map((r) => r.id),
        );
      _knownFailedTaskIds
        ..clear()
        ..addAll(_tasks.where((t) => t.isError).map((t) => t.taskId));
      _hasBaselineSnapshot = true;
      return;
    }

    for (final r in _recorders) {
      final isNowLive = r.isRecording || r.living;
      if (isNowLive && !_knownLiveIds.contains(r.id)) {
        _knownLiveIds.add(r.id);
        // Per-room switch: an explicit `false` from the server, or the locally
        // cached (persisted) switch state, suppresses this room only.
        final perRoomOff =
            r.liveStartNotification == false ||
            _mutedLiveRoomIds.contains(r.id);
        if (_liveNotifyEnabled && !perRoomOff) {
          final body = r.roomTitle.isNotEmpty
              ? (r.isRecording ? '${r.roomTitle} · 录制中' : r.roomTitle)
              : (r.isRecording
                    ? '${r.platformLabel} · 录制中'
                    : '${r.platformLabel}直播中');
          NativeBridge.instance.showAlertNotification(
            id: stableNotificationId(r.id),
            title: '${r.ownerName} 开播了',
            body: body,
            route: 'room:${r.id}',
          );
        }
      } else if (!isNowLive) {
        _knownLiveIds.remove(r.id);
      }
    }

    if (_alertNotifyEnabled) {
      for (final t in _tasks) {
        if (t.isError && !_knownFailedTaskIds.contains(t.taskId)) {
          _knownFailedTaskIds.add(t.taskId);
          NativeBridge.instance.showAlertNotification(
            id: stableNotificationId(t.taskId, salt: 1),
            title: '队列任务异常：${t.name}',
            body: t.conciseSubtitle,
            route: 'tab:2',
          );
        } else if (!t.isError) {
          _knownFailedTaskIds.remove(t.taskId);
        }
      }

      final now = DateTime.now();
      final expiring = [
        ..._biliUsers,
        ..._douyuUsers,
      ].where((u) => (u.remainingDays(now) ?? 99) <= 2).toList();
      if (expiring.isNotEmpty && !_notifiedCookieExpiring) {
        _notifiedCookieExpiring = true;
        final u = expiring.first;
        NativeBridge.instance.showAlertNotification(
          id: 9002,
          title: '${u.platform == 'bili' ? 'B站' : '斗鱼'}账号即将过期',
          body: '${u.name} 登录即将过期',
          route: 'tab:4',
        );
      } else if (expiring.isEmpty) {
        _notifiedCookieExpiring = false;
      }
    }

    if (_diskNotifyEnabled && _diskSpace != null) {
      if (_diskSpace!.freeGb < 15 && !_notifiedLowDisk) {
        _notifiedLowDisk = true;
        NativeBridge.instance.showAlertNotification(
          id: 9001,
          title: '服务器磁盘空间不足',
          body: '剩余 ${_diskSpace!.freeGb.toStringAsFixed(1)} GB',
          route: 'tab:4',
        );
      } else if (_diskSpace!.freeGb >= 20) {
        _notifiedLowDisk = false;
      }
    }
  }

  void _handleNotificationRoute(String route) {
    if (route.startsWith('tab:')) {
      final idx = int.tryParse(route.substring(4));
      if (idx != null && idx >= 0 && idx <= 4) {
        _currentTab = idx;
        notifyListeners();
      }
    } else if (route.startsWith('room:')) {
      _pendingRouteRoomId = route.substring(5);
      notifyListeners();
    }
  }

  String? consumePendingRouteRoomId() {
    final v = _pendingRouteRoomId;
    _pendingRouteRoomId = null;
    return v;
  }

  // ---------------------------------------------------------------------------
  // System Share & Clipboard Sensing Quick-Add
  // ---------------------------------------------------------------------------

  void handleIncomingShareText(String rawText) {
    final match = kLiveUrlRegex.firstMatch(rawText);
    final url =
        match?.group(0) ?? (rawText.startsWith('http') ? rawText.trim() : null);
    if (url != null && url.isNotEmpty) {
      _pendingQuickAddUrl = url;
      notifyListeners();
    }
  }

  Future<void> checkClipboardForLiveUrl({bool forceOpenSheet = false}) async {
    if (!_authenticated) return;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      final match = kLiveUrlRegex.firstMatch(text);
      if (match != null) {
        final url = match.group(0)!;
        final lastSeen = _prefs?.getString(_kLastClipKey);
        // Compare the URL path segments instead of `url.contains(channelId)`:
        // short ids like "1" used to match almost any URL and silently skip
        // the quick-add prompt.
        final segments = (Uri.tryParse(url)?.pathSegments ?? const <String>[])
            .toSet();
        final alreadyMonitored = _recorders.any(
          (r) =>
              r.channelUrl.isNotEmpty &&
              (r.channelUrl == url ||
                  (r.channelId.isNotEmpty && segments.contains(r.channelId))),
        );
        if (forceOpenSheet || (url != lastSeen && !alreadyMonitored)) {
          await _prefs?.setString(_kLastClipKey, url);
          _pendingQuickAddUrl = url;
          AppLog.instance.debug('clip', '剪贴板识别到直播链接 $url');
          notifyListeners();
          return;
        }
      }
    } catch (e) {
      // 剪贴板读取在 Android 13+ 可能被系统拒绝，静默失败会让人以为"没反应"。
      AppLog.swallow('clip', '读取剪贴板直播链接', e);
    }

    if (forceOpenSheet) {
      _pendingQuickAddUrl = '';
      notifyListeners();
    }
  }

  String? consumePendingQuickAddUrl() {
    final v = _pendingQuickAddUrl;
    _pendingQuickAddUrl = null;
    return v;
  }

  // ---------------------------------------------------------------------------
  // Quick Actions (Home 4 Bare Duotone Actions, Room Controls, Queue Actions)
  // ---------------------------------------------------------------------------

  Future<String> retryAllFailed() async {
    var count = 0;
    for (final t in _tasks) {
      if (t.isError && t.canRestart) {
        await api.restartTask(t.taskId);
        count++;
      } else if (t.isPaused) {
        await api.resumeTask(t.taskId);
        count++;
      }
    }
    final abnormalWebhooks = await api.testWebhook().catchError(
      (_) => const <Map<String, dynamic>>[],
    );
    if (abnormalWebhooks.isNotEmpty) {
      final ids = abnormalWebhooks
          .map((e) => (e['id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toList();
      if (ids.isNotEmpty) {
        await api.handleWebhook(ids);
        count += ids.length;
      }
    }
    await refreshAll(silent: true);
    return count > 0 ? '已重试 $count 项' : '没有失败的任务';
  }

  Future<String> runSelfCheck() async {
    final abnormal = await api.testWebhook();
    await refreshAll(silent: true);
    if (abnormal.isEmpty && !hasAccountWarning && !hasQueueError) {
      return '一切正常';
    }
    if (abnormal.isNotEmpty) {
      return '${abnormal.length} 条录播记录异常';
    }
    if (hasAccountWarning) {
      return '账号即将过期';
    }
    return '队列存在待续传任务';
  }

  Future<String> cleanCompletedOutputs() async {
    final completedEncodes = _tasks
        .where((t) => t.isCompleted && t.isEncoding)
        .toList();
    final completedIds = _tasks
        .where((t) => t.isCompleted)
        .map((t) => t.taskId)
        .toList();

    var freed = 0;
    for (final item in completedEncodes) {
      try {
        await api.removeTaskFile(item.taskId);
        freed += item.fileSizeBytes ?? 0;
      } catch (e) {
        // 单个任务删文件失败不能中断整批清理。
        AppLog.swallow(
          'task',
          '删除任务 ${item.taskId} 的输出文件',
          e,
          level: AppLogLevel.debug,
        );
      }
    }
    if (completedIds.isNotEmpty) {
      await api.removeTasksBatch(completedIds);
    }
    await refreshAll(silent: true);
    if (freed > 0) {
      return '已释放 ${formatBytes(freed)}';
    }
    if (completedIds.isNotEmpty) {
      return '已清理 ${completedIds.length} 条记录';
    }
    return '没有可清理的内容';
  }

  Future<void> clearFinishedQueueRecords() async {
    // 对齐 biliLive-tools「清除记录」：仅移除已完成 / 已取消的任务，
    // 失败任务保留下来，方便用户续传。
    final ids = _tasks
        .where((t) => t.isCompleted || t.isCanceled)
        .map((t) => t.taskId)
        .toList();
    if (ids.isEmpty) return;
    await api.removeTasksBatch(ids);
    await refreshTasksOnly();
  }

  /// 当前任务类型下可暂停的运行中任务。
  List<QueueTaskItem> get pausableTasks => _tasks
      .where((t) => _queueTypeFilter.isEmpty || t.type == _queueTypeFilter)
      .where((t) => t.isRunning && t.actions.contains('pause'))
      .toList();

  /// 当前任务类型下可取消的未结束任务（父任务会连同分 P 一起取消）。
  List<QueueTaskItem> get cancelableTasks {
    final candidates = _tasks
        .where((t) => _queueTypeFilter.isEmpty || t.type == _queueTypeFilter)
        .where(
          (t) =>
              (t.isPending || t.isRunning || t.isPaused) &&
              t.actions.contains('kill'),
        )
        .toList();
    final parentIds = candidates
        .where((t) => t.type == 'bili')
        .map((t) => t.taskId)
        .toSet();
    return candidates
        .where((t) => t.pid == null || !parentIds.contains(t.pid))
        .toList();
  }

  /// 暂停全部（返回成功 / 失败数量）。
  Future<(int, int)> pauseAllTasks() async {
    var ok = 0;
    var failed = 0;
    for (final item in pausableTasks) {
      try {
        await api.pauseTask(item.taskId);
        ok++;
      } catch (_) {
        failed++;
      }
    }
    await refreshTasksOnly();
    return (ok, failed);
  }

  /// 取消全部未结束任务（返回成功 / 失败数量）。
  Future<(int, int)> cancelAllTasks() async {
    var ok = 0;
    var failed = 0;
    for (final item in cancelableTasks) {
      try {
        await api.cancelTask(item);
        ok++;
      } catch (_) {
        failed++;
      }
    }
    await refreshTasksOnly();
    return (ok, failed);
  }

  /// 删除单条任务记录。
  Future<void> removeTaskRecord(String taskId) async {
    await api.removeTasksBatch([taskId]);
    await refreshTasksOnly();
  }

  /// 删除任务输出文件（保留任务记录）。
  Future<void> removeTaskOutput(String taskId) async {
    await api.removeTaskFile(taskId);
    await refreshTasksOnly();
  }

  @override
  void dispose() {
    _stopLiveLoops();
    clockTick.dispose();
    paletteTick.dispose();
    super.dispose();
  }
}
