import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../models/baolive_models.dart';
import '../theme/flush_theme.dart';
import 'flush_primitives.dart';

/// Embedded 16:9 live/VOD/audio-only/idle player viewport for `RoomDetailScreen`.
class RoomPlayerViewport extends StatelessWidget {
  const RoomPlayerViewport({
    super.key,
    required this.room,
    required this.now,
    required this.videoCtrl,
    required this.eqAnim,
    required this.activeVod,
    required this.loadingStream,
    required this.streamError,
    required this.audioOnly,
    required this.danmuOverlay,
    required this.showHud,
    required this.leadDanmu,
    required this.speedLabel,
    required this.onToggleHud,
    required this.onKeepHudVisible,
    required this.onTogglePlayPause,
    required this.onRetryStream,
    required this.onToggleAudioOnly,
    required this.onStopVod,
    required this.onToggleDanmuOverlay,
    required this.onCycleVodSpeed,
    required this.onEnterPip,
    required this.onEnterFullscreen,
  });

  final RecorderItem room;
  final DateTime now;
  final VideoPlayerController? videoCtrl;
  final Animation<double> eqAnim;
  final RecordHistoryEntry? activeVod;
  final bool loadingStream;
  final String? streamError;
  final bool audioOnly;
  final bool danmuOverlay;
  final bool showHud;
  final DanmuMessage? leadDanmu;
  final String speedLabel;
  final VoidCallback onToggleHud;
  final VoidCallback onKeepHudVisible;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onRetryStream;
  final VoidCallback onToggleAudioOnly;
  final VoidCallback onStopVod;
  final VoidCallback onToggleDanmuOverlay;
  final VoidCallback onCycleVodSpeed;
  final VoidCallback onEnterPip;
  final VoidCallback onEnterFullscreen;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final isRec = room.isRecording;
    final isIdle = room.runStatus == RoomRunStatus.idle;

    // 1. Calm pure-white idle surface when offline and not playing VOD
    if (isIdle && activeVod == null) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            color: t.canvas,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.lineStrong),
          ),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '当前未开播',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: t.ink1,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                room.disableAutoCheck ? '已暂停监听' : '监听中',
                style: TextStyle(fontSize: 12, color: t.ink3),
              ),
            ],
          ),
        ),
      );
    }

    // 2. Audio-only equalizer surface (`省流听播`)
    if (audioOnly && activeVod == null) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(
            color: t.canvas,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.lineStrong),
          ),
          child: Stack(
            children: [
              Positioned(
                top: 11,
                right: 14,
                child: GestureDetector(
                  onTap: onToggleAudioOnly,
                  child: Text(
                    '恢复画面 ›',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: t.blue,
                    ),
                  ),
                ),
              ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedBuilder(
                      animation: eqAnim,
                      builder: (context, _) {
                        final v = eqAnim.value;
                        final heights = [
                          10 + 10 * v,
                          18 - 8 * v,
                          12 + 8 * (1 - v),
                          15 - 6 * v,
                        ];
                        return SizedBox(
                          height: 22,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (var i = 0; i < heights.length; i++)
                                Container(
                                  width: 3.5,
                                  height: heights[i],
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: t.blue,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '省流纯音频监听中',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: t.blue,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '纯音频播放中',
                      style: TextStyle(fontSize: 12, color: t.ink3),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 3. Active Video Viewport (Live Stream or Server VOD)
    final vc = videoCtrl;
    final initialized = vc != null && vc.value.isInitialized;
    final playing = initialized && vc.value.isPlaying;
    final hudVisible =
        showHud || !initialized || streamError != null || !playing;

    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ColoredBox(
          color: t.playerBg,
          child: Stack(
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

              if (danmuOverlay && leadDanmu != null && activeVod == null)
                Positioned(
                  left: 16,
                  right: 16,
                  top: hudVisible ? 44 : 12,
                  child: IgnorePointer(
                    child: Text(
                      leadDanmu!.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xCCFFFFFF),
                        fontSize: 12,
                        shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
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
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white70,
                            ),
                          ),
                        const SizedBox(height: 8),
                        Text(
                          activeVod != null
                              ? activeVod!.formattedDateTitle
                              : (room.roomTitle.isNotEmpty
                                    ? room.roomTitle
                                    : '${room.ownerName} 直播间'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (streamError != null) ...[
                          const SizedBox(height: 4),
                          GestureDetector(
                            onTap: onRetryStream,
                            child: Text(
                              '$streamError · 点击重试',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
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
                                  Color(0x66000000),
                                  Color(0x00000000),
                                  Color(0x00000000),
                                  Color(0x80000000),
                                ],
                                stops: [0.0, 0.3, 0.68, 1.0],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          left: 12,
                          right: 12,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              if (activeVod != null)
                                PlayerOsdTag(
                                  label:
                                      '回放 · ${activeVod!.formattedDateTitle}',
                                )
                              else
                                PlayerOsdTag(
                                  leadingDot: isRec
                                      ? const Color(0xFFFF5A5F)
                                      : const Color(0xFFF59E0B),
                                  label: isRec
                                      ? room.elapsedText(now)
                                      : '直播中 · 未录',
                                ),
                              if (activeVod != null)
                                PlayerOsdTag(
                                  label: room.runStatus != RoomRunStatus.idle
                                      ? '返回直播'
                                      : '关闭回放',
                                  onTap: onStopVod,
                                )
                              else
                                PlayerOsdTag(
                                  label: '省流听播',
                                  onTap: onToggleAudioOnly,
                                ),
                            ],
                          ),
                        ),
                        Positioned(
                          bottom: 10,
                          left: 12,
                          right: 10,
                          child: activeVod != null
                              ? RoomVodSeekBar(
                                  videoCtrl: vc,
                                  isFullscreen: false,
                                  speedLabel: speedLabel,
                                  onTogglePlayPause: onTogglePlayPause,
                                  onKeepHudVisible: onKeepHudVisible,
                                  onCycleVodSpeed: onCycleVodSpeed,
                                  onEnterPip: onEnterPip,
                                  onToggleFullscreen: onEnterFullscreen,
                                )
                              : Row(
                                  children: [
                                    if (initialized) ...[
                                      PlayerOsdIconBtn(
                                        icon: playing
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        onTap: onTogglePlayPause,
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    Text(
                                      room.platformLabel,
                                      style: const TextStyle(
                                        color: Color(0xB8FFFFFF),
                                        fontSize: 11,
                                      ),
                                    ),
                                    const Spacer(),
                                    PlayerOsdTag(
                                      label: '弹幕',
                                      activeColor: danmuOverlay ? t.blue : null,
                                      onTap: onToggleDanmuOverlay,
                                    ),
                                    const SizedBox(width: 6),
                                    PlayerOsdTag(
                                      label: '小窗',
                                      onTap: onEnterPip,
                                    ),
                                    const SizedBox(width: 6),
                                    PlayerOsdIconBtn(
                                      icon: Icons.fullscreen_rounded,
                                      onTap: onEnterFullscreen,
                                    ),
                                  ],
                                ),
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
    );
  }
}

/// Interactive VOD seek bar shared between embedded and fullscreen player HUDs.
class RoomVodSeekBar extends StatelessWidget {
  const RoomVodSeekBar({
    super.key,
    required this.videoCtrl,
    required this.isFullscreen,
    required this.speedLabel,
    required this.onTogglePlayPause,
    required this.onKeepHudVisible,
    required this.onCycleVodSpeed,
    required this.onEnterPip,
    required this.onToggleFullscreen,
  });

  final VideoPlayerController? videoCtrl;
  final bool isFullscreen;
  final String speedLabel;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onKeepHudVisible;
  final VoidCallback onCycleVodSpeed;
  final VoidCallback onEnterPip;
  final VoidCallback onToggleFullscreen;

  @override
  Widget build(BuildContext context) {
    final vc = videoCtrl;
    final pos = vc?.value.position ?? Duration.zero;
    final dur = vc?.value.duration ?? Duration.zero;
    final playing = vc != null && vc.value.isInitialized && vc.value.isPlaying;
    final ratio = dur.inMilliseconds > 0
        ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    void seekAt(double dx, double width) {
      if (vc == null || dur.inMilliseconds <= 0 || width <= 0) return;
      final f = (dx / width).clamp(0.0, 1.0);
      vc.seekTo(Duration(milliseconds: (dur.inMilliseconds * f).round()));
      onKeepHudVisible();
    }

    return Row(
      children: [
        PlayerOsdIconBtn(
          icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          size: isFullscreen ? 20 : 18,
          onTap: onTogglePlayPause,
        ),
        const SizedBox(width: 6),
        Text(
          formatHms(pos.inSeconds),
          style: numStyle(const TextStyle(color: Colors.white70, fontSize: 11)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => seekAt(d.localPosition.dx, w),
                onHorizontalDragUpdate: (d) => seekAt(d.localPosition.dx, w),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: SizedBox(
                      height: 4,
                      child: LinearProgressIndicator(
                        value: ratio,
                        backgroundColor: Colors.white24,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Color(0xFF60A5FA),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (isFullscreen && dur.inSeconds > 0) ...[
          const SizedBox(width: 8),
          Text(
            formatHms(dur.inSeconds),
            style: numStyle(
              const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
        ],
        const SizedBox(width: 8),
        PlayerOsdTag(
          label: speedLabel,
          onTap: () {
            onCycleVodSpeed();
            onKeepHudVisible();
          },
        ),
        if (isFullscreen) ...[
          const SizedBox(width: 6),
          PlayerOsdTag(label: '小窗', onTap: onEnterPip),
        ],
        const SizedBox(width: 6),
        PlayerOsdIconBtn(
          icon: isFullscreen
              ? Icons.fullscreen_exit_rounded
              : Icons.fullscreen_rounded,
          size: isFullscreen ? 22 : 18,
          onTap: onToggleFullscreen,
        ),
      ],
    );
  }
}

class PlayerOsdIconBtn extends StatelessWidget {
  const PlayerOsdIconBtn({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 18,
  });

  final IconData icon;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: Color(0x2BFFFFFF),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: size),
      ),
    );
  }
}

class PlayerOsdTag extends StatelessWidget {
  const PlayerOsdTag({
    super.key,
    required this.label,
    this.leadingDot,
    this.activeColor,
    this.onTap,
  });

  final String label;
  final Color? leadingDot;
  final Color? activeColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final child = Container(
      height: 25,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: activeColor ?? const Color(0x2BFFFFFF),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leadingDot != null) ...[
            StatusDot(color: leadingDot!, size: 6),
            const SizedBox(width: 5),
          ],
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 165),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: numStyle(
                const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return GestureDetector(onTap: onTap, child: child);
  }
}
