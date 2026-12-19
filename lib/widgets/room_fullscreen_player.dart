import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../models/baolive_models.dart';
import '../theme/flush_theme.dart';
import 'room_player_views.dart';

/// Pure full-bleed video surface for Android Picture-in-Picture mode.
class RoomPipView extends StatelessWidget {
  const RoomPipView({super.key, required this.videoCtrl});

  final VideoPlayerController? videoCtrl;

  @override
  Widget build(BuildContext context) {
    final vc = videoCtrl;
    final initialized = vc != null && vc.value.isInitialized;
    final ar = (initialized && vc.value.aspectRatio > 0)
        ? vc.value.aspectRatio
        : 16 / 9;
    return Scaffold(
      backgroundColor: Colors.black,
      body: initialized
          ? Center(
              child: AspectRatio(aspectRatio: ar, child: VideoPlayer(vc)),
            )
          : const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white70,
                ),
              ),
            ),
    );
  }
}

/// Immersive fullscreen live / VOD player (landscape for horizontal streams,
/// portrait edge-to-edge for vertical streams).
class RoomFullscreenView extends StatelessWidget {
  const RoomFullscreenView({
    super.key,
    required this.room,
    required this.now,
    required this.videoCtrl,
    required this.activeVod,
    required this.loadingStream,
    required this.streamError,
    required this.danmuOverlay,
    required this.showHud,
    required this.overlayDanmus,
    required this.speedLabel,
    required this.onToggleHud,
    required this.onKeepHudVisible,
    required this.onTogglePlayPause,
    required this.onRetryStream,
    required this.onRefreshLive,
    required this.onToggleAudioOnly,
    required this.onStopVod,
    required this.onToggleDanmuOverlay,
    required this.onCycleVodSpeed,
    required this.onEnterPip,
    required this.onExitFullscreen,
  });

  final RecorderItem room;
  final DateTime now;
  final VideoPlayerController? videoCtrl;
  final RecordHistoryEntry? activeVod;
  final bool loadingStream;
  final String? streamError;
  final bool danmuOverlay;
  final bool showHud;
  final List<DanmuMessage> overlayDanmus;
  final String speedLabel;
  final VoidCallback onToggleHud;
  final VoidCallback onKeepHudVisible;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onRetryStream;
  final VoidCallback onRefreshLive;
  final VoidCallback onToggleAudioOnly;
  final VoidCallback onStopVod;
  final VoidCallback onToggleDanmuOverlay;
  final VoidCallback onCycleVodSpeed;
  final VoidCallback onEnterPip;
  final VoidCallback onExitFullscreen;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final vc = videoCtrl;
    final initialized = vc != null && vc.value.isInitialized;
    final playing = initialized && vc.value.isPlaying;
    final isRec = room.isRecording;
    final hudVisible =
        showHud || !initialized || streamError != null || !playing;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onToggleHud,
            onDoubleTap: onTogglePlayPause,
            child: initialized
                ? Center(
                    child: AspectRatio(
                      aspectRatio: vc.value.aspectRatio > 0
                          ? vc.value.aspectRatio
                          : 16 / 9,
                      child: VideoPlayer(vc),
                    ),
                  )
                : const SizedBox.expand(),
          ),

          if (danmuOverlay && overlayDanmus.isNotEmpty && activeVod == null)
            Positioned(
              left: 20,
              right: 20,
              top: 52,
              child: SafeArea(
                bottom: false,
                child: IgnorePointer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final dm in overlayDanmus)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            dm.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: dm.isHighlight
                                  ? const Color(0xFFFFD166)
                                  : const Color(0xE6FFFFFF),
                              fontSize: 14,
                              fontWeight: dm.isHighlight
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              shadows: const [
                                Shadow(color: Colors.black87, blurRadius: 5),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),

          if (!initialized)
            IgnorePointer(
              ignoring: streamError == null,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (loadingStream)
                      const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white70,
                        ),
                      ),
                    if (streamError != null) ...[
                      const SizedBox(height: 10),
                      GestureDetector(
                        onTap: onRetryStream,
                        child: Text(
                          '$streamError · 点击重试',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

          Positioned.fill(
            child: IgnorePointer(
              ignoring: !hudVisible,
              child: AnimatedOpacity(
                opacity: hudVisible ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0x99000000),
                              Color(0x00000000),
                              Color(0x00000000),
                              Color(0xA6000000),
                            ],
                            stops: [0.0, 0.24, 0.72, 1.0],
                          ),
                        ),
                      ),
                    ),

                    // Top Bar
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                          child: Row(
                            children: [
                              IconButton(
                                onPressed: onExitFullscreen,
                                icon: const Icon(
                                  Icons.chevron_left_rounded,
                                  color: Colors.white,
                                  size: 28,
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      room.ownerName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (activeVod != null ||
                                        room.roomTitle.isNotEmpty)
                                      Text(
                                        activeVod != null
                                            ? '回放 · ${activeVod!.formattedDateTitle}'
                                            : room.roomTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              if (activeVod == null) ...[
                                PlayerOsdTag(
                                  leadingDot: isRec
                                      ? const Color(0xFFFF5A5F)
                                      : const Color(0xFFF59E0B),
                                  label: isRec ? room.elapsedText(now) : '直播中',
                                ),
                                const SizedBox(width: 8),
                                PlayerOsdTag(
                                  label: '省流听播',
                                  onTap: onToggleAudioOnly,
                                ),
                              ] else
                                PlayerOsdTag(
                                  label: room.runStatus != RoomRunStatus.idle
                                      ? '返回直播'
                                      : '关闭回放',
                                  onTap: onStopVod,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Bottom Bar
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                          child: activeVod != null
                              ? RoomVodSeekBar(
                                  videoCtrl: vc,
                                  isFullscreen: true,
                                  speedLabel: speedLabel,
                                  onTogglePlayPause: onTogglePlayPause,
                                  onKeepHudVisible: onKeepHudVisible,
                                  onCycleVodSpeed: onCycleVodSpeed,
                                  onEnterPip: onEnterPip,
                                  onToggleFullscreen: onExitFullscreen,
                                )
                              : Row(
                                  children: [
                                    PlayerOsdIconBtn(
                                      icon: playing
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      size: 22,
                                      onTap: onTogglePlayPause,
                                    ),
                                    const SizedBox(width: 8),
                                    PlayerOsdIconBtn(
                                      icon: Icons.refresh_rounded,
                                      size: 18,
                                      onTap: onRefreshLive,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      room.platformLabel,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const Spacer(),
                                    PlayerOsdTag(
                                      label: '弹幕',
                                      activeColor: danmuOverlay ? t.blue : null,
                                      onTap: onToggleDanmuOverlay,
                                    ),
                                    const SizedBox(width: 8),
                                    PlayerOsdTag(
                                      label: '小窗',
                                      onTap: onEnterPip,
                                    ),
                                    const SizedBox(width: 8),
                                    PlayerOsdIconBtn(
                                      icon: Icons.fullscreen_exit_rounded,
                                      size: 22,
                                      onTap: onExitFullscreen,
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
