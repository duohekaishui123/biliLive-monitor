import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../models/baolive_models.dart';
import '../services/app_log.dart';
import '../services/baolive_controller.dart';
import '../services/native_bridge.dart';
import '../services/sse_client.dart';
import '../services/tools_api.dart';
import '../theme/flush_theme.dart';
import '../widgets/flush_primitives.dart';
import '../widgets/room_feeds.dart';
import '../widgets/room_fullscreen_player.dart';
import '../widgets/room_player_views.dart';
import 'room_settings_sheet.dart';
import 'tools/live_history_screen.dart';
import 'tools/streamer_detail_screen.dart';

/// 1:1 Pure-White Flush Room 2nd-Level Detail Screen (`② 直播间详情`).
/// Coordinates live/VOD video lifecycle, SSE danmaku stream, PiP/fullscreen
/// modes, and recording actions, delegating player/feed/settings UI to focused
/// widgets (`room_player_views.dart`, `room_feeds.dart`, `room_settings_sheet.dart`).
class RoomDetailScreen extends StatefulWidget {
  const RoomDetailScreen({
    super.key,
    required this.controller,
    required this.initialRoom,
  });

  final BaoLiveController controller;
  final RecorderItem initialRoom;

  @override
  State<RoomDetailScreen> createState() => _RoomDetailScreenState();
}

class _RoomDetailScreenState extends State<RoomDetailScreen>
    with SingleTickerProviderStateMixin {
  static const _speeds = [1.0, 1.5, 2.0];

  VideoPlayerController? _videoCtrl;
  BaoSseSubscription? _danmaSse;
  late final AnimationController _eqAnim;

  /// Danmaku are pushed through a dedicated notifier so an incoming message
  /// rebuilds only the feed / lead-danmu widgets, not the entire page.
  final ValueNotifier<List<DanmuMessage>> _danmus =
      ValueNotifier<List<DanmuMessage>>(const <DanmuMessage>[]);
  List<RecordHistoryEntry> _history = const [];
  String? _uploadFailReason;

  bool _loadingStream = false;
  String? _streamError;
  bool _audioOnly = false;
  bool _danmuOverlay = true;
  bool _scOnly = false;
  bool _isFullscreen = false;
  bool _showHud = true;
  Timer? _hudTimer;
  Size? _lastPipSize;
  int _subTab = 0; // 0: 实时弹幕, 1: 往期录播
  RecordHistoryEntry? _activeVod;
  int _speedIdx = 0;

  RecorderItem get _room {
    return widget.controller.recorders.firstWhere(
      (r) => r.id == widget.initialRoom.id,
      orElse: () => widget.initialRoom,
    );
  }

  @override
  void initState() {
    super.initState();
    _eqAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat(reverse: true);

    final room = _room;
    if (room.runStatus == RoomRunStatus.idle) {
      _subTab = 1;
    } else {
      _connectLiveStream();
    }
    NativeBridge.instance.pipMode.addListener(_onPipChanged);
    _subscribeDanmaku();
    _loadHistoryAndDiagnosis();
  }

  @override
  void dispose() {
    _hudTimer?.cancel();
    NativeBridge.instance.pipMode.removeListener(_onPipChanged);
    NativeBridge.instance.setAutoPiP(false);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    // Keep the app portrait instead of unlocking every orientation globally.
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    _danmaSse?.dispose();
    _videoCtrl?.dispose();
    _danmus.dispose();
    _eqAnim.dispose();
    super.dispose();
  }

  void _onPipChanged() {
    if (!mounted) return;
    if (!NativeBridge.instance.pipMode.value && _isFullscreen) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    setState(() {});
  }

  void _armHudAutoHide() {
    _hudTimer?.cancel();
    final vc = _videoCtrl;
    final playing =
        vc != null &&
        vc.value.isInitialized &&
        vc.value.isPlaying &&
        _streamError == null &&
        !_loadingStream;
    if (!playing) return;
    _hudTimer = Timer(const Duration(milliseconds: 3500), () {
      if (mounted && _showHud) setState(() => _showHud = false);
    });
  }

  void _toggleHud() {
    setState(() => _showHud = !_showHud);
    if (_showHud) {
      _armHudAutoHide();
    } else {
      _hudTimer?.cancel();
    }
  }

  void _keepHudVisible() {
    if (!_showHud) setState(() => _showHud = true);
    _armHudAutoHide();
  }

  Future<void> _togglePlayPause() async {
    final vc = _videoCtrl;
    if (vc == null || !vc.value.isInitialized) return;
    if (vc.value.isPlaying) {
      await vc.pause();
      _hudTimer?.cancel();
      if (mounted) setState(() => _showHud = true);
    } else {
      await vc.play();
      if (mounted) _keepHudVisible();
    }
  }

  Future<void> _enterFullscreen() async {
    final vc = _videoCtrl;
    final isPortraitVideo =
        vc != null &&
        vc.value.isInitialized &&
        vc.value.aspectRatio > 0 &&
        vc.value.aspectRatio < 0.95;
    setState(() {
      _isFullscreen = true;
      _showHud = true;
    });
    _armHudAutoHide();
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    await SystemChrome.setPreferredOrientations(
      isPortraitVideo
          ? const [DeviceOrientation.portraitUp]
          : const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ],
    );
  }

  Future<void> _exitFullscreen() async {
    if (!_isFullscreen) return;
    setState(() {
      _isFullscreen = false;
      _showHud = true;
    });
    _armHudAutoHide();
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
  }

  Future<void> _enterPip() async {
    final sz = _videoCtrl?.value.size;
    final ok = await NativeBridge.instance.enterPiP(videoSize: sz);
    if (!ok && mounted) {
      showFlushToast(context, '仅安卓支持小窗');
    }
  }

  void _subscribeDanmaku() {
    _danmaSse?.dispose();
    _danmaSse = BaoSseSubscription(
      uriBuilder: () => widget.controller.api.buildDanmaSseUri(_room.id),
      onData: (payload) {
        try {
          final decoded = jsonDecode(payload);
          if (decoded is Map<String, dynamic>) {
            final dm = DanmuMessage.fromSseJson(decoded);
            if (dm.text.isNotEmpty && mounted) {
              final next = <DanmuMessage>[dm, ..._danmus.value];
              if (next.length > 150) next.removeRange(150, next.length);
              _danmus.value = next;
            }
          }
        } catch (e) {
          // 单条弹幕解析失败（服务端推了非 JSON 行）不该刷屏，记 debug 即可。
          AppLog.swallow('danma', '解析弹幕行', e, level: AppLogLevel.debug);
        }
      },
    )..start();
  }

  Future<void> _loadHistoryAndDiagnosis() async {
    final room = _room;
    try {
      final results = await Future.wait<Object?>([
        widget.controller.api
            .getRecordHistory(
              channelId: room.channelId,
              providerId: room.providerId,
            )
            .then<Object?>((v) => v)
            .catchError((_) => const <RecordHistoryEntry>[]),
        widget.controller.api
            .whyUploadFailed(room.channelId)
            .then<Object?>((v) => v)
            .catchError((_) => null),
      ]);
      if (!mounted) return;
      setState(() {
        if (results[0] is List<RecordHistoryEntry>) {
          _history = results[0] as List<RecordHistoryEntry>;
        }
        _uploadFailReason = results[1] as String?;
      });
    } catch (e) {
      AppLog.swallow('history', '加载房间 ${room.channelId} 的录播历史', e);
    }
  }

  Future<void> _connectLiveStream() async {
    setState(() {
      _loadingStream = true;
      _streamError = null;
      _activeVod = null;
    });
    try {
      final url = await widget.controller.api.getLiveStreamUrl(_room.id);
      if (!mounted) return;
      if (url == null || url.isEmpty) {
        setState(() => _streamError = '当前暂无可用代理流');
        return;
      }
      await _mountVideoUrl(url);
    } catch (e) {
      if (mounted) setState(() => _streamError = '拉流未就绪');
    } finally {
      if (mounted) setState(() => _loadingStream = false);
    }
  }

  Future<void> _playVod(RecordHistoryEntry item) async {
    setState(() {
      _loadingStream = true;
      _streamError = null;
      _activeVod = item;
      _audioOnly = false;
      _speedIdx = 0;
    });
    try {
      final url = await widget.controller.api.resolveVodPlayUrl(item);
      if (!mounted) return;
      if (url == null || url.isEmpty) {
        setState(() => _streamError = '原片已不存在');
        return;
      }
      await _mountVideoUrl(url);
      if (mounted) {
        showFlushToast(context, '正在回放：${item.formattedDateTitle}');
      }
    } catch (_) {
      if (mounted) setState(() => _streamError = '录像流加载失败');
    } finally {
      if (mounted) setState(() => _loadingStream = false);
    }
  }

  Future<void> _mountVideoUrl(String url) async {
    final old = _videoCtrl;
    _videoCtrl = null;
    await old?.dispose();

    final uri = Uri.parse(url);
    final ctrl = VideoPlayerController.networkUrl(
      uri,
      httpHeaders: {'Authorization': widget.controller.savedPasskey},
      videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
    );
    _lastPipSize = null;
    try {
      await ctrl.initialize();
    } catch (_) {
      // Never keep a half-initialised controller around (it would leak and
      // leave the viewport stuck on a spinner).
      await ctrl.dispose();
      if (mounted) {
        setState(() {
          _streamError = '播放器加载失败';
          _loadingStream = false;
        });
      }
      return;
    }
    if (!mounted) {
      await ctrl.dispose();
      return;
    }
    _videoCtrl = ctrl;
    await ctrl.play();
    void syncPipSize() {
      final sz = ctrl.value.size;
      if (sz.width > 0 && sz.height > 0 && sz != _lastPipSize) {
        _lastPipSize = sz;
        if (!_audioOnly) {
          unawaited(NativeBridge.instance.setAutoPiP(true, videoSize: sz));
        }
      }
    }

    syncPipSize();
    if (!_audioOnly && _lastPipSize == null) {
      unawaited(NativeBridge.instance.setAutoPiP(true));
    }
    // Position updates must only repaint the player viewport; the page itself
    // subscribes to the controller through a ListenableBuilder in `build`.
    ctrl.addListener(syncPipSize);
    if (mounted) {
      setState(() => _showHud = true);
      _armHudAutoHide();
    }
  }

  void _stopVod() {
    if (_isFullscreen) unawaited(_exitFullscreen());
    setState(() => _activeVod = null);
    if (_room.runStatus != RoomRunStatus.idle) {
      _connectLiveStream();
    } else {
      final old = _videoCtrl;
      _videoCtrl = null;
      _lastPipSize = null;
      old?.dispose();
      NativeBridge.instance.setAutoPiP(false);
    }
  }

  void _toggleAudioOnly() {
    final next = !_audioOnly;
    if (next && _isFullscreen) unawaited(_exitFullscreen());
    setState(() => _audioOnly = next);
    NativeBridge.instance.setAutoPiP(
      !_audioOnly && _videoCtrl != null,
      videoSize: _videoCtrl?.value.size,
    );
    showFlushToast(context, _audioOnly ? '已切换为纯音频' : '已恢复直播视频画面');
  }

  void _toggleDanmuOverlay() {
    setState(() => _danmuOverlay = !_danmuOverlay);
    _keepHudVisible();
  }

  Future<void> _cycleVodSpeed() async {
    _speedIdx = (_speedIdx + 1) % _speeds.length;
    final spd = _speeds[_speedIdx];
    await _videoCtrl?.setPlaybackSpeed(spd);
    if (mounted) {
      setState(() {});
      showFlushToast(context, '倍速 ${spd.toStringAsFixed(1)}x');
    }
  }

  Future<void> _openOfficialRoom() async {
    final room = _room;
    Uri? appUri;
    if (room.providerId.toLowerCase().contains('bili')) {
      appUri = Uri.parse('bilibili://live/${room.channelId}');
    }
    if (appUri != null && await canLaunchUrl(appUri)) {
      await launchUrl(appUri, mode: LaunchMode.externalApplication);
      return;
    }
    final webUrl = room.channelUrl.isNotEmpty
        ? room.channelUrl
        : 'https://live.bilibili.com/${room.channelId}';
    final webUri = Uri.tryParse(webUrl);
    if (webUri != null) {
      await launchUrl(webUri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _openLiveHistory() async {
    final selected = await Navigator.of(context).push<RecordHistoryEntry>(
      MaterialPageRoute(
        builder: (_) => LiveHistoryScreen(
          api: BaoLiveToolsApi(widget.controller.api),
          room: _room,
        ),
      ),
    );
    if (!mounted) return;
    unawaited(_loadHistoryAndDiagnosis());
    if (selected != null) {
      setState(() => _subTab = 1);
      await _playVod(selected);
    }
  }

  Future<void> _openStreamerDetail() async {
    final selected = await Navigator.of(context).push<RecordHistoryEntry>(
      MaterialPageRoute(
        builder: (_) =>
            StreamerDetailScreen(controller: widget.controller, room: _room),
      ),
    );
    if (!mounted) return;
    unawaited(_loadHistoryAndDiagnosis());
    if (selected != null) {
      setState(() => _subTab = 1);
      await _playVod(selected);
    }
  }

  void _openSettings() {
    openRoomSettingsSheet(
      context: context,
      controller: widget.controller,
      room: _room,
    );
  }

  void _retryCurrentStream() {
    if (_activeVod != null) {
      _playVod(_activeVod!);
    } else {
      _connectLiveStream();
    }
  }

  /// 手机端不再提供开始/停止录制（录制由电脑端监控负责），
  /// 这里只保留状态展示与「房间设置」入口。
  Widget _buildFlushActions(BaoTokens t, {required bool isRec}) {
    return FlushTwoActionRow(
      leftLeading: StatusDot(
        color: isRec ? t.red : (_room.disableAutoCheck ? t.ink3 : t.emerald),
      ),
      leftLabel: isRec ? '正在录制' : (_room.disableAutoCheck ? '自动监听已停' : '监听正常'),
      onLeftTap: () => showFlushToast(
        context,
        isRec ? '录制由电脑端控制' : (_room.disableAutoCheck ? '已暂停监听' : '监听中'),
      ),
      rightLabel: '房间设置',
      rightColor: t.ink1,
      rightBold: false,
      onRightTap: _openSettings,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.controller,
        NativeBridge.instance.pipMode,
      ]),
      builder: (context, _) {
        final t = BaoTokens.of(context);
        final room = _room;
        final speedLabel = '${_speeds[_speedIdx].toStringAsFixed(1)}x';

        final playerTick = _videoCtrl == null
            ? _danmus
            : Listenable.merge([_videoCtrl!, _danmus]);

        if (NativeBridge.instance.pipMode.value) {
          return RoomPipView(videoCtrl: _videoCtrl);
        }

        if (_isFullscreen) {
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _exitFullscreen();
            },
            child: ListenableBuilder(
              listenable: playerTick,
              builder: (context, _) => RoomFullscreenView(
                room: room,
                now: DateTime.now(),
                videoCtrl: _videoCtrl,
                activeVod: _activeVod,
                loadingStream: _loadingStream,
                streamError: _streamError,
                danmuOverlay: _danmuOverlay,
                showHud: _showHud,
                overlayDanmus: _danmus.value.take(3).toList(),
                speedLabel: speedLabel,
                onToggleHud: _toggleHud,
                onKeepHudVisible: _keepHudVisible,
                onTogglePlayPause: _togglePlayPause,
                onRetryStream: _retryCurrentStream,
                onRefreshLive: () {
                  _connectLiveStream();
                  _keepHudVisible();
                },
                onToggleAudioOnly: _toggleAudioOnly,
                onStopVod: _stopVod,
                onToggleDanmuOverlay: _toggleDanmuOverlay,
                onCycleVodSpeed: _cycleVodSpeed,
                onEnterPip: _enterPip,
                onExitFullscreen: _exitFullscreen,
              ),
            ),
          );
        }

        final isRec = room.isRecording;

        final isIdle = room.runStatus == RoomRunStatus.idle;

        return Scaffold(
          backgroundColor: t.pageBg,
          body: SafeArea(
            child: Column(
              children: [
                // Top Flush Navigation Row
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.chevron_left_rounded,
                          size: 24,
                          color: t.ink1,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      Expanded(
                        child: Text(
                          room.ownerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: t.ink1,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _openOfficialRoom,
                        tooltip: '打开原直播间',
                        icon: Icon(
                          Icons.north_east_rounded,
                          size: 18,
                          color: t.ink1,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      PopupMenuButton<String>(
                        tooltip: '更多操作',
                        icon: Icon(
                          Icons.more_horiz_rounded,
                          size: 20,
                          color: t.ink1,
                        ),
                        onSelected: (action) {
                          switch (action) {
                            case 'detail':
                              _openStreamerDetail();
                              break;
                            case 'history':
                              _openLiveHistory();
                              break;
                            case 'settings':
                              _openSettings();
                              break;
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'detail',
                            child: ListTile(
                              leading: Icon(Icons.insights_outlined),
                              title: Text('主播详情与统计'),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                          PopupMenuItem(
                            value: 'history',
                            child: ListTile(
                              leading: Icon(Icons.history),
                              title: Text('完整直播记录'),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                          PopupMenuItem(
                            value: 'settings',
                            child: ListTile(
                              leading: Icon(Icons.settings_outlined),
                              title: Text('房间设置'),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // 16:9 Viewport — rebuilds on video position / new danmaku only.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: ListenableBuilder(
                    listenable: playerTick,
                    builder: (context, _) => RoomPlayerViewport(
                      room: room,
                      now: DateTime.now(),
                      videoCtrl: _videoCtrl,
                      eqAnim: _eqAnim,
                      activeVod: _activeVod,
                      loadingStream: _loadingStream,
                      streamError: _streamError,
                      audioOnly: _audioOnly,
                      danmuOverlay: _danmuOverlay,
                      showHud: _showHud,
                      leadDanmu: _danmus.value.isNotEmpty
                          ? _danmus.value.first
                          : null,
                      speedLabel: speedLabel,
                      onToggleHud: _toggleHud,
                      onKeepHudVisible: _keepHudVisible,
                      onTogglePlayPause: _togglePlayPause,
                      onRetryStream: _retryCurrentStream,
                      onToggleAudioOnly: _toggleAudioOnly,
                      onStopVod: _stopVod,
                      onToggleDanmuOverlay: _toggleDanmuOverlay,
                      onCycleVodSpeed: _cycleVodSpeed,
                      onEnterPip: _enterPip,
                      onEnterFullscreen: _enterFullscreen,
                    ),
                  ),
                ),

                // Pure-White 2-Action Row Below Player
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _buildFlushActions(t, isRec: isRec),
                ),

                // Flush Underline Tabs (`实时弹幕 | 往期录播`)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: FlushUnderlineTabs(
                    labels: const ['实时弹幕', '往期录播'],
                    selectedIndex: _subTab,
                    gap: 20,
                    onSelected: (idx) => setState(() => _subTab = idx),
                    trailing: _subTab == 0
                        ? GestureDetector(
                            onTap: () => setState(() => _scOnly = !_scOnly),
                            child: Text(
                              _scOnly ? '● 醒目留言' : '只看醒目留言',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: _scOnly
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: _scOnly ? t.orange : t.ink3,
                              ),
                            ),
                          )
                        : GestureDetector(
                            onTap: _openLiveHistory,
                            child: Text(
                              '全部记录 ›',
                              style: TextStyle(
                                fontSize: 12,
                                color: t.navActive,
                              ),
                            ),
                          ),
                  ),
                ),

                // Feed Content
                Expanded(
                  child: _subTab == 0
                      ? ValueListenableBuilder<List<DanmuMessage>>(
                          valueListenable: _danmus,
                          builder: (context, items, _) => RoomDanmuList(
                            items: _scOnly
                                ? items.where((d) => d.isHighlight).toList()
                                : items,
                            isIdle: isIdle,
                          ),
                        )
                      : RoomHistoryList(
                          history: _history,
                          uploadFailReason: _uploadFailReason,
                          onPlayVod: _playVod,
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
