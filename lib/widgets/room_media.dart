import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/baolive_models.dart';
import '../services/image_cache.dart';
import '../theme/flush_theme.dart';
import 'flush_primitives.dart';

/// Shared network image headers (`no-referrer` behavior + standard mobile UA)
/// so Bilibili / Douyin / Huya CDN avatars & live covers load reliably.
const Map<String, String> kMediaHeaders = {
  'User-Agent':
      'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
};

/// ColorFilter matrix that gently desaturates paused rooms.
const ColorFilter _kPausedGrayscale = ColorFilter.matrix(<double>[
  0.24,
  0.70,
  0.06,
  0,
  12,
  0.24,
  0.70,
  0.06,
  0,
  12,
  0.24,
  0.70,
  0.06,
  0,
  12,
  0,
  0,
  0,
  1,
  0,
]);

/// Deterministic soft pastel palette for fallback initials when a platform
/// returns neither cover nor avatar.
class _PastelPair {
  const _PastelPair(this.bg, this.fg);

  /// 浅色主题下的底色与前景色。
  final Color bg;
  final Color fg;
}

const _kPastels = <_PastelPair>[
  _PastelPair(Color(0xFFE6F0FD), Color(0xFF2563EB)),
  _PastelPair(Color(0xFFFDECEC), Color(0xFFE5484D)),
  _PastelPair(Color(0xFFE5F6EE), Color(0xFF0E9F6E)),
  _PastelPair(Color(0xFFFEF3E0), Color(0xFFD97706)),
  _PastelPair(Color(0xFFEEEAFE), Color(0xFF6D28D9)),
  _PastelPair(Color(0xFFE4F4FB), Color(0xFF0284C7)),
];

/// 深色主题下的派生色：底色压暗到 18% 亮度，前景提亮，避免浅色 pastel
/// 在深色页面里变成一块发光白斑。
_PastelPair _darkenPastel(_PastelPair light) {
  final hsl = HSLColor.fromColor(light.bg);
  final bg = hsl
      .withLightness(0.16)
      .withSaturation((hsl.saturation * 1.05).clamp(0.0, 1.0))
      .toColor();
  final fgHsl = HSLColor.fromColor(light.fg);
  final fg = fgHsl.withLightness(0.68).toColor();
  return _PastelPair(bg, fg);
}

_PastelPair _pastelForRoom(RecorderItem room, {bool dark = false}) {
  final seed = room.ownerName.isNotEmpty
      ? room.ownerName.codeUnits.fold<int>(0, (a, b) => a + b)
      : room.id.hashCode;
  final light = _kPastels[seed.abs() % _kPastels.length];
  return dark ? _darkenPastel(light) : light;
}

String _initialChar(RecorderItem room) {
  final name = room.ownerName.trim();
  if (name.isEmpty) return '直';
  return String.fromCharCode(name.runes.first);
}

/// Hollow slate ring for quiet `监听中` state (never competes with red live dots).
class HollowStatusDot extends StatelessWidget {
  const HollowStatusDot({super.key, this.size = 7, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color ?? const Color(0xFF94A3B8), width: 1.5),
      ),
    );
  }
}

/// Rewrites platform thumbnail URLs to their high-resolution variants.
/// Douyin/Bilibili/Douyu/Huya APIs return ~100px avatars by default, which look
/// blurry once scaled into wide strips or tiles.
String hiResImageUrl(String url) {
  var u = url.trim();
  if (u.isEmpty) return u;

  // Bilibili hdslb: strip `@100w_100h_1c.webp`-style resize suffixes.
  if (u.contains('hdslb.com')) {
    final at = u.indexOf('@');
    if (at > 0) u = u.substring(0, at);
    return u;
  }

  // Douyin / Toutiao CDN: `/100x100/`, `~c5_100x100`, `~tplv-xxx:100:100`.
  if (u.contains('douyinpic.com') ||
      u.contains('byteimg.com') ||
      u.contains('douyincdn.com') ||
      u.contains('pstatp.com')) {
    u = u.replaceAllMapped(
      RegExp(r'([/_~])(\d{2,3})x(\d{2,3})(?=[/._~?:]|$)'),
      (m) {
        final w = int.tryParse(m[2]!) ?? 0;
        return w > 0 && w < 400 ? '${m[1]}720x720' : m[0]!;
      },
    );
    u = u.replaceAllMapped(RegExp(r':(\d{2,3}):(\d{2,3})(?=[.~?:]|$)'), (m) {
      final w = int.tryParse(m[1]!) ?? 0;
      return w > 0 && w < 400 ? ':720:720' : m[0]!;
    });
    return u;
  }

  // Douyu: `_small.jpg` / `_middle.jpg` -> `_big.jpg`.
  if (u.contains('douyucdn')) {
    return u.replaceAllMapped(
      RegExp(r'_(small|middle)\.(jpg|png|webp)'),
      (m) => '_big.${m[2]}',
    );
  }

  // Huya: drop `?imageview/.../w/100/h/100` thumbnail transforms.
  if (u.contains('huya') && u.contains('imageview')) {
    final q = u.indexOf('?');
    if (q > 0) u = u.substring(0, q);
  }
  return u;
}

/// Remembers rewritten high-res URLs that failed (e.g. CDN-signed Douyin URLs
/// that reject size rewrites) so rebuilds never retry them and flash fallback.
/// 抖音的 CDN 签名 URL 会随时间变化，全量累积会一直涨内存，所以设上限后按插入顺序淘汰。
/// 抖音的 CDN 签名 URL 会随时间变化，全量累积会一直涨内存，所以设上限后按插入顺序淘汰；
/// 同时给失败记录 30 分钟 TTL：一段时间后同一 URL 允许再试一次（签名可能已刷新）。
final Map<String, DateTime> _failedHiResUrls = <String, DateTime>{};
const int _kFailedHiResCap = 512;
const Duration _kFailedHiResTtl = Duration(minutes: 30);

bool _isFailedHiRes(String url) {
  final at = _failedHiResUrls[url];
  if (at == null) return false;
  if (DateTime.now().difference(at) > _kFailedHiResTtl) {
    _failedHiResUrls.remove(url);
    return false;
  }
  return true;
}

void _rememberFailedHiRes(String url) {
  if (_failedHiResUrls.length >= _kFailedHiResCap) {
    _failedHiResUrls.remove(_failedHiResUrls.keys.first);
  }
  _failedHiResUrls[url] = DateTime.now();
}

/// Reusable network image with graceful zero-broken-icon fallback and zero
/// flicker on rebuilds / URL refreshes.
class _SafeRoomImage extends StatefulWidget {
  const _SafeRoomImage({
    required this.url,
    required this.fallback,
    this.alignment = Alignment.center,
    // 解码尺寸上限：卡片封面最多几百 dp，按原图解码会白占内存。
    this.decodeWidth = 520,
  });

  final String? url;
  final Widget fallback;
  final Alignment alignment;
  final int decodeWidth;

  @override
  State<_SafeRoomImage> createState() => _SafeRoomImageState();
}

class _SafeRoomImageState extends State<_SafeRoomImage> {
  bool _hasRenderedFrame = false;

  String _effectiveUrl(String raw) {
    final hi = hiResImageUrl(raw);
    if (hi != raw && !_isFailedHiRes(hi)) {
      return hi;
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final raw = widget.url?.trim();
    if (raw == null || !raw.startsWith('http')) return widget.fallback;
    final src = _effectiveUrl(raw);
    final isHiRes = src != raw;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (!_hasRenderedFrame) widget.fallback,
        _cachedImage(
          src,
          frameBuilder: (context, child, frame, wasSync) {
            if ((wasSync || frame != null) && !_hasRenderedFrame) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && !_hasRenderedFrame) {
                  setState(() => _hasRenderedFrame = true);
                }
              });
            }
            // Always return child so gaplessPlayback keeps the previous frame
            // visible while any refreshed URL decodes (no flash to fallback).
            return child;
          },
          errorBuilder: (_, __, ___) {
            if (isHiRes) {
              _rememberFailedHiRes(src);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(() {});
              });
              return _cachedImage(
                raw,
                errorBuilder: (_, __, ___) => widget.fallback,
              );
            }
            return widget.fallback;
          },
        ),
      ],
    );
  }

  /// 走带磁盘缓存的 Provider：冷启动直接读本地，弱网不再整屏空白。
  Widget _cachedImage(
    String url, {
    ImageFrameBuilder? frameBuilder,
    ImageErrorWidgetBuilder? errorBuilder,
  }) {
    return Image(
      image: ResizeImage(
        BaoDiskImageProvider(url, headers: kMediaHeaders),
        width: widget.decodeWidth,
        allowUpscaling: false,
      ),
      fit: BoxFit.cover,
      alignment: widget.alignment,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      frameBuilder: frameBuilder,
      errorBuilder: errorBuilder,
    );
  }
}

class _InitialAvatarFallback extends StatelessWidget {
  const _InitialAvatarFallback({
    required this.room,
    this.fontSize = 20,
    this.circle = true,
  });

  final RecorderItem room;
  final double fontSize;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final p = _pastelForRoom(room, dark: BaoTokens.of(context).isDark);
    return Container(
      alignment: circle ? Alignment.center : const Alignment(-0.36, 0),
      decoration: BoxDecoration(
        color: p.bg,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
      ),
      child: Text(
        _initialChar(room),
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          color: p.fg,
          height: 1,
        ),
      ),
    );
  }
}

class _LiveCoverFallback extends StatelessWidget {
  const _LiveCoverFallback({required this.room});
  final RecorderItem room;

  @override
  Widget build(BuildContext context) {
    final p = _pastelForRoom(room, dark: BaoTokens.of(context).isDark);
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.fg.withValues(alpha: 0.85), p.fg.withValues(alpha: 0.55)],
        ),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.88),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Text(
          _initialChar(room),
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: p.fg,
          ),
        ),
      ),
    );
  }
}

/// 2-Column Frameless Monitor Wall Tile (used in Home 2×3 wall & Rooms Grid mode).
/// Live/recording: full-color 16:9.5 `coverUrl` + dark translucent live timer badge.
/// Offline: frosted `avatarUrl` backdrop + crisp centered circular avatar.
/// Paused: gently desaturated & softened.
class RoomMonitorTile extends StatelessWidget {
  const RoomMonitorTile({
    super.key,
    required this.room,
    required this.now,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
    this.clock,
    this.aspectRatio = 16 / 9.5,
    this.borderRadius = 10,
    this.decodeWidth = 520,
  });

  final RecorderItem room;
  final DateTime now;
  final VoidCallback onTap;

  /// 长按进入多选（房间页批量操作）；首页不传则为空。
  final VoidCallback? onLongPress;

  /// 多选模式下是否已选中，选中时画高亮描边 + 勾选角标。
  final bool selected;

  /// Per-second ticker for the "录制时长" label; only that label rebuilds.
  final ValueListenable<DateTime>? clock;
  final double aspectRatio;
  final double borderRadius;
  final int decodeWidth;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final isRec = room.isRecording;
    final isLive = isRec || room.living;
    final isSkip = room.runStatus == RoomRunStatus.skipped;
    final isPaused = !isLive && room.disableAutoCheck;

    final primaryLiveUrl = (room.coverUrl != null && room.coverUrl!.isNotEmpty)
        ? room.coverUrl
        : room.avatarUrl;

    Widget visual;
    if (isLive) {
      visual = _SafeRoomImage(
        url: primaryLiveUrl,
        decodeWidth: decodeWidth,
        fallback: _LiveCoverFallback(room: room),
      );
    } else {
      final p = _pastelForRoom(room, dark: t.isDark);
      final hasAvatar = room.avatarUrl != null && room.avatarUrl!.isNotEmpty;

      visual = LayoutBuilder(
        builder: (context, constraints) {
          final avatarSize = constraints.maxHeight.isFinite
              ? (constraints.maxHeight * 0.50).clamp(52.0, 66.0)
              : 52.0;
          final circleAvatar = Container(
            width: avatarSize,
            height: avatarSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: BaoSemantic.inkBase.withValues(alpha: 0.14),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.92),
                width: 2.2,
              ),
            ),
            child: ClipOval(
              child: _SafeRoomImage(
                url: room.avatarUrl,
                decodeWidth: 180,
                fallback: _InitialAvatarFallback(
                  room: room,
                  fontSize: avatarSize * 0.36,
                ),
              ),
            ),
          );

          return Stack(
            fit: StackFit.expand,
            children: [
              if (hasAvatar)
                ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                  child: Opacity(
                    opacity: 0.45,
                    child: _SafeRoomImage(
                      url: room.avatarUrl,
                      decodeWidth: 180,
                      fallback: ColoredBox(color: p.bg),
                    ),
                  ),
                )
              else
                ColoredBox(color: p.bg.withValues(alpha: 0.72)),
              ColoredBox(
                color: t.canvas.withValues(alpha: hasAvatar ? 0.34 : 0.15),
              ),
              Center(child: circleAvatar),
            ],
          );
        },
      );

      if (isPaused) {
        visual = ColorFiltered(
          colorFilter: _kPausedGrayscale,
          child: Opacity(opacity: 0.68, child: visual),
        );
      }
    }

    // Top-left status badge
    Widget badge;
    if (isRec) {
      badge = Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: BaoSemantic.inkBase.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StatusDot(color: t.red, size: 6),
            const SizedBox(width: 5),
            _ElapsedText(
              room: room,
              now: now,
              clock: clock,
              style: numStyle(
                const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      );
    } else if (isSkip) {
      badge = Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: BaoSemantic.inkBase.withValues(alpha: 0.74),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StatusDot(color: t.amber, size: 6),
            const SizedBox(width: 5),
            Text(
              room.living ? '直播中' : '已停录',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ],
        ),
      );
    } else if (isPaused) {
      badge = Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: t.canvas.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          '已暂停',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: t.ink3,
          ),
        ),
      );
    } else {
      badge = Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: t.canvas.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const HollowStatusDot(size: 6),
            const SizedBox(width: 4),
            Text(
              '监听中',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: t.ink2,
              ),
            ),
          ],
        ),
      );
    }

    // Only live rooms carry a subtitle (stream title); offline/paused tiles keep
    // just the name, since the badge already says 监听中 / 已暂停.
    final String? subLine = isLive
        ? (room.roomTitle.isNotEmpty ? room.roomTitle : room.metaSummary)
        : null;

    return Semantics(
      button: true,
      selected: selected,
      label:
          '${room.ownerName}，${isRec
              ? '录制中'
              : isSkip
              ? '已停录'
              : isPaused
              ? '已暂停'
              : isLive
              ? '直播中'
              : '监听中'}'
          '${room.living ? '，正在直播' : ''}',
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: aspectRatio,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(borderRadius),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RepaintBoundary(child: visual),
                    Positioned(left: 7, top: 7, child: badge),
                    if (selected) ...[
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: t.navActive.withValues(alpha: 0.10),
                              border: Border.all(color: t.navActive, width: 2),
                              borderRadius: BorderRadius.circular(borderRadius),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 6,
                        top: 6,
                        child: IgnorePointer(
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              color: t.navActive,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.check_rounded,
                              size: 14,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                    Positioned(
                      right: 7,
                      bottom: 6,
                      child: Text(
                        room.platformLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: isLive
                              ? Colors.white.withValues(alpha: 0.92)
                              : BaoSemantic.inkBase.withValues(alpha: 0.50),
                          shadows: isLive
                              ? const [
                                  Shadow(
                                    color: Color(0x73000000),
                                    blurRadius: 3,
                                    offset: Offset(0, 1),
                                  ),
                                ]
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              room.ownerName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isPaused ? FontWeight.w500 : FontWeight.w600,
                color: isPaused ? t.ink3 : t.ink1,
              ),
            ),
            if (subLine != null) ...[
              const SizedBox(height: 2),
              Text(
                subLine,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: t.ink3),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Full-bleed Left-Solid -> Right-Fade seamless horizontal strip row
/// for `录制` (RoomsScreen) list mode.
/// Left media dissolves smoothly rightward via hardware `ShaderMask` into `#FFFFFF`.
class RoomFadeStripRow extends StatelessWidget {
  const RoomFadeStripRow({
    super.key,
    required this.room,
    required this.now,
    required this.hasBottomBorder,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
    this.clock,
  });

  final RecorderItem room;
  final DateTime now;
  final bool hasBottomBorder;
  final VoidCallback onTap;

  /// 长按进入多选（房间页批量操作）。
  final VoidCallback? onLongPress;

  /// 多选模式下是否已选中。
  final bool selected;
  final ValueListenable<DateTime>? clock;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final isRec = room.isRecording;
    final isLive = isRec || room.living;
    final isSkip = room.runStatus == RoomRunStatus.skipped;
    final isPaused = !isLive && room.disableAutoCheck;

    // 错误类状态（对齐桌面 listView 的彩色状态列）。
    final String? alertState = switch (room.state) {
      'check-error' || 'stopping-record' || 'title-blocked' => room.stateLabel,
      'charge-skipped' => room.isPaidLive ? '付费直播' : '无法录制',
      _ => null,
    };
    final alertColor = room.state == 'check-error' ? t.red : t.amber;

    final imageUrl = isLive
        ? ((room.coverUrl != null && room.coverUrl!.isNotEmpty)
              ? room.coverUrl
              : room.avatarUrl)
        : room.avatarUrl;

    Widget media = _SafeRoomImage(
      url: imageUrl,
      alignment: Alignment.centerLeft,
      fallback: isLive
          ? _LiveCoverFallback(room: room)
          : _InitialAvatarFallback(room: room, fontSize: 22, circle: false),
    );

    if (isPaused) {
      media = ColorFiltered(
        colorFilter: _kPausedGrayscale,
        child: Opacity(opacity: 0.56, child: media),
      );
    } else if (!isLive) {
      media = Opacity(opacity: 0.88, child: media);
    }

    // Hardware ShaderMask: solid on the left, smooth dissolve into pure white on the right
    final fadedMedia = RepaintBoundary(
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Color(0xFFFFFFFF),
            Color(0xF0FFFFFF),
            Color(0x66FFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: [0.0, 0.52, 0.8, 1.0],
        ).createShader(bounds),
        child: media,
      ),
    );

    Widget rightWidget;
    if (isRec) {
      rightWidget = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              StatusDot(color: t.red, size: 6.5),
              const SizedBox(width: 5),
              _ElapsedText(
                room: room,
                now: now,
                clock: clock,
                style: numStyle(
                  TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: t.red,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '看直播 ›',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: t.red.withValues(alpha: 0.88),
            ),
          ),
        ],
      );
    } else if (isSkip) {
      rightWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          StatusDot(color: t.amber, size: 6.5),
          const SizedBox(width: 5),
          Text(
            room.living ? '直播中' : '已停录',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: t.amber,
            ),
          ),
        ],
      );
    } else if (alertState != null) {
      rightWidget = Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: alertColor.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          alertState,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: alertColor,
          ),
        ),
      );
    } else if (isPaused) {
      rightWidget = Text(
        '已暂停监听',
        style: TextStyle(fontSize: 12, color: t.ink3),
      );
    } else {
      rightWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const HollowStatusDot(size: 6.5),
          const SizedBox(width: 5),
          Text('监听中', style: TextStyle(fontSize: 12, color: t.ink2)),
        ],
      );
    }

    final subText = isRec
        ? '${room.platformLabel} · ${room.metaSummary}'
        : (isPaused
              ? room.platformLabel
              : (room.roomTitle.isNotEmpty
                    ? '${room.platformLabel} · ${room.roomTitle}'
                    : room.platformLabel));

    return Material(
      color: selected ? t.navActive.withValues(alpha: 0.07) : t.canvas,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          height: 74,
          decoration: BoxDecoration(
            border: Border(
              bottom: hasBottomBorder
                  ? BorderSide(color: t.line, width: 1)
                  : BorderSide.none,
            ),
          ),
          child: Stack(
            children: [
              // Full-bleed left media dissolving seamlessly rightward
              // Narrower strip (~1.7x row height) so square avatars are
              // upscaled far less and stay sharp.
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 116,
                child: fadedMedia,
              ),
              if (isRec)
                Positioned(
                  left: 10,
                  top: 10,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: t.red,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.9),
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              if (selected)
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: IgnorePointer(
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: t.navActive,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        size: 13,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              // Foreground text starts after the strip so nothing overlaps it.
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(124, 0, 12, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              room.ownerName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: isPaused
                                    ? FontWeight.w500
                                    : FontWeight.w600,
                                color: isPaused ? t.ink3 : t.ink1,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              subText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: isRec ? t.ink2 : t.ink3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      rightWidget,
                    ],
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

/// Recording elapsed label that rebuilds on the 1s clock ticker only, instead
/// of forcing the whole page to rebuild every second.
class _ElapsedText extends StatelessWidget {
  const _ElapsedText({
    required this.room,
    required this.now,
    required this.style,
    this.clock,
  });

  final RecorderItem room;
  final DateTime now;
  final TextStyle style;
  final ValueListenable<DateTime>? clock;

  @override
  Widget build(BuildContext context) {
    final ticker = clock;
    if (ticker == null) {
      return Text(room.elapsedText(now), style: style);
    }
    return ValueListenableBuilder<DateTime>(
      valueListenable: ticker,
      builder: (context, value, _) =>
          Text(room.elapsedText(value), style: style),
    );
  }
}

/// 房间卡片，布局对齐 biliLive-tools「录制 → 房间卡片」：
/// - 封面 16:9 + 左上角半透明房间标题
/// - 底部信息条：录制中显示脉冲红点 / 直播源 / 线路 / 已录制时长 / 文件大小，
///   未录制时显示「上次录制：…」，都没有时右下角单独展示「详情」
/// - 内容区：头像 + 主播名 + 直播中 / 自动录制 / 仅音频 / 跳过本场图标
///   + 平台频道、分区、录制状态标签
/// - 右下角 ⋯ 打开房间操作菜单
class RoomCard extends StatelessWidget {
  const RoomCard({
    super.key,
    required this.room,
    required this.now,
    required this.onTap,
    this.onDetail,
    this.onMenu,
    this.onToggleRecord,
    this.onLongPress,
    this.selected = false,
    this.clock,
  });

  final RecorderItem room;
  final DateTime now;
  final VoidCallback onTap;

  /// 点击「详情」查看录制详情；缺省时回落到 [onTap]。
  final VoidCallback? onDetail;
  final VoidCallback? onMenu;

  /// 封面底部条上的「开始 / 停止录制」，对齐电脑端卡片的同名按钮。
  final VoidCallback? onToggleRecord;

  /// 长按进入多选（房间页批量操作）。
  final VoidCallback? onLongPress;

  /// 多选模式下是否已选中。
  final bool selected;
  final ValueListenable<DateTime>? clock;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final isRec = room.isRecording;
    final isLive = isRec || room.living;
    final lastRecord = room.lastRecordTimeMs;

    final coverUrl = (room.coverUrl != null && room.coverUrl!.isNotEmpty)
        ? room.coverUrl
        : room.avatarUrl;

    final detailTap = onDetail ?? onTap;
    final sizeLabel = room.recordedSizeLabel;
    final stateTag = _stateTag(room);
    final sourceLine = [
      if ((room.usedSource ?? '').isNotEmpty) room.usedSource!,
      if ((room.usedStreamLabel ?? '').isNotEmpty) room.usedStreamLabel!,
    ].join(' · ');

    // 录制页卡片上的「开始 / 停止录制」：只有直播中或录制中才出现，
    // 和电脑端一致（没开播的房间手动开始没有意义，服务端也会拒）。
    final toggle = onToggleRecord;
    final recordChip = (toggle != null && (isRec || room.living))
        ? _RecordChip(recording: isRec, onTap: toggle)
        : null;

    Widget bottomBar;
    if (isRec) {
      bottomBar = _CardOverlay(
        child: Row(
          children: [
            const _PulsingDot(),
            const SizedBox(width: 6),
            Expanded(
              child: Row(
                children: [
                  if (sourceLine.isNotEmpty)
                    Flexible(
                      child: Text(
                        sourceLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  _ElapsedText(
                    room: room,
                    now: now,
                    clock: clock,
                    style: numStyle(
                      const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  if (sizeLabel != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      sizeLabel,
                      style: numStyle(
                        const TextStyle(fontSize: 11, color: Color(0xCCFFFFFF)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (recordChip != null) ...[recordChip, const SizedBox(width: 6)],
            _DetailChip(onTap: detailTap),
          ],
        ),
      );
    } else if (room.living || lastRecord != null) {
      bottomBar = _CardOverlay(
        child: Row(
          children: [
            Expanded(
              child: Text(
                room.living
                    ? (sourceLine.isEmpty ? '直播中' : '直播中 · $sourceLine')
                    : '上次录制：${_recentRecordText(lastRecord!, now)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.white),
              ),
            ),
            const SizedBox(width: 6),
            if (recordChip != null) ...[recordChip, const SizedBox(width: 6)],
            _DetailChip(onTap: detailTap),
          ],
        ),
      );
    } else {
      bottomBar = Positioned(
        right: 8,
        bottom: 8,
        child: _DetailChip(onTap: detailTap, standalone: true),
      );
    }

    return Semantics(
      // 卡片是自绘的图片+叠字，读屏原本只会把里面的碎片文字一条条念出来。
      // 合并成一个节点，直接念「主播名，直播/录制状态，标题」。
      button: true,
      label: _cardSemanticsLabel(room),
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        behavior: HitTestBehavior.opaque,
        child: Container(
          decoration: BoxDecoration(
            color: t.canvas,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? t.navActive : t.lineStrong,
              width: selected ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: BaoSemantic.inkBase.withValues(
                  alpha: t.isDark ? 0.22 : 0.045,
                ),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RepaintBoundary(
                          child: _SafeRoomImage(
                            url: coverUrl,
                            fallback: _LiveCoverFallback(room: room),
                          ),
                        ),
                        if (!isLive)
                          ColoredBox(
                            color: const Color(
                              0xFF181D27,
                            ).withValues(alpha: 0.36),
                          ),
                        if (room.roomTitle.isNotEmpty)
                          Positioned(
                            left: 8,
                            top: 8,
                            right: 8,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0x99181D27),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  room.roomTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        bottomBar,
                      ],
                    ),
                  ),
                  Padding(
                    // 固定从左上到 ⋯ 的横向排布，保证同一行两张卡高度一致。
                    padding: const EdgeInsets.fromLTRB(12, 9, 6, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(5),
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: _SafeRoomImage(
                              url: room.avatarUrl,
                              decodeWidth: 180,
                              fallback: _InitialAvatarFallback(
                                room: room,
                                fontSize: 16,
                                circle: false,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      room.ownerName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: t.ink1,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  if (room.living)
                                    _CardIcon(
                                      icon: Icons.sensors_rounded,
                                      color: t.red,
                                      tooltip: '直播中',
                                    ),
                                  if (!room.disableAutoCheck)
                                    _CardIcon(
                                      icon: Icons.schedule_rounded,
                                      color: t.ink3,
                                      tooltip: '自动录制',
                                    ),
                                  if (room.onlyAudio)
                                    _CardIcon(
                                      icon: Icons.audiotrack_rounded,
                                      color: t.ink3,
                                      tooltip: '仅录制音频',
                                    ),
                                  if (room.tempStopIntervalCheck &&
                                      !room.disableAutoCheck)
                                    _CardIcon(
                                      icon: Icons.pause_circle_outline_rounded,
                                      color: t.ink3,
                                      tooltip: '跳过本场直播',
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              // 标签固定单行：换行会让同一行两张卡高低不一。
                              Row(
                                children: [
                                  Flexible(
                                    child: _CardTag(
                                      text: [
                                        room.platformLabel,
                                        if (room.channelId.isNotEmpty)
                                          room.channelId,
                                      ].join(' '),
                                      background: t.blue.withValues(alpha: .10),
                                      foreground: t.blue,
                                    ),
                                  ),
                                  if ((room.area ?? '').isNotEmpty) ...[
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: _CardTag(
                                        text: room.area!,
                                        gradient: LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            t.emerald.withValues(alpha: .14),
                                            t.blue.withValues(alpha: .10),
                                          ],
                                        ),
                                        foreground: t.emerald,
                                      ),
                                    ),
                                  ],
                                  if (stateTag != null) ...[
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: _CardTag(
                                        text: stateTag,
                                        onTap: detailTap,
                                        background:
                                            (room.state == 'check-error'
                                                    ? t.red
                                                    : t.amber)
                                                .withValues(alpha: .10),
                                        foreground: room.state == 'check-error'
                                            ? t.red
                                            : t.amber,
                                      ),
                                    ),
                                  ],
                                  if (room.state == 'charge-skipped') ...[
                                    const SizedBox(width: 5),
                                    _CardTag(
                                      text: room.isPaidLive ? '付费直播' : '无法录制',
                                      background: room.isPaidLive
                                          ? t.amber.withValues(alpha: .12)
                                          : t.line,
                                      foreground: room.isPaidLive
                                          ? t.amber
                                          : t.ink3,
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (onMenu != null) ...[
                          const SizedBox(width: 2),
                          // ⋯ 放进信息行内，避免绝对定位压住标签、也避免撑高卡片。
                          SizedBox(
                            height: 44,
                            child: Center(
                              child: GestureDetector(
                                onTap: onMenu,
                                behavior: HitTestBehavior.opaque,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  child: Icon(
                                    Icons.more_horiz_rounded,
                                    size: 20,
                                    color: t.ink2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (selected)
                Positioned(
                  right: 8,
                  top: 8,
                  child: IgnorePointer(
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: t.navActive,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: Colors.white,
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

  /// 状态标签文案：仅错误类状态需要醒目展示（charge-skipped 单独处理）。
  String? _stateTag(RecorderItem room) {
    switch (room.state) {
      case 'check-error':
      case 'stopping-record':
      case 'title-blocked':
        return room.stateLabel;
      default:
        return null;
    }
  }

  /// 读屏用的单句描述：名称 + 平台 + 直播/录制状态 + 标题。
  String _cardSemanticsLabel(RecorderItem room) {
    final parts = <String>[
      room.ownerName,
      if (room.remarks.isNotEmpty) room.remarks,
      if (room.isRecording) '录制中' else if (room.living) '直播中' else '未开播',
      if (!room.disableAutoCheck) '自动监控' else '手动监控',
      if (room.roomTitle.isNotEmpty) room.roomTitle,
    ];
    return parts.join('，');
  }
}

/// 底部半透明信息条（对齐 biliLive-tools 卡片底部黑色蒙层）。
class _CardOverlay extends StatelessWidget {
  const _CardOverlay({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        color: const Color(0x99181D27),
        child: child,
      ),
    );
  }
}

class _CardTag extends StatelessWidget {
  const _CardTag({
    required this.text,
    this.background,
    this.gradient,
    required this.foreground,
    this.onTap,
  });

  final String text;
  final Color? background;
  final Gradient? gradient;
  final Color foreground;

  /// 对齐桌面端：错误类状态标签点击可打开房间详情。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tag = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        gradient: gradient,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: foreground,
        ),
      ),
    );
    if (onTap == null) return tag;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: tag,
    );
  }
}

/// 卡片「详情」入口：信息条内为半透明小胶囊，无信息时右下角独立悬浮胶囊。
/// 封面底部条上的录制开关（对齐电脑端卡片的「开始录制 / 停止录制」）。
///
/// 放在封面内的半透明胶囊里，而不是另起一行：卡片在网格里高度固定，
/// 多一行会把同一排两张卡挤成不同高度，看起来就是“布局发斜”。
class _RecordChip extends StatelessWidget {
  const _RecordChip({required this.recording, required this.onTap});

  final bool recording;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
        decoration: BoxDecoration(
          color: const Color(0x4D000000),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: Colors.white.withValues(alpha: 0.30)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              recording ? Icons.stop_rounded : Icons.play_arrow_rounded,
              size: 12,
              color: recording ? t.red : Colors.white,
            ),
            const SizedBox(width: 2),
            Text(
              recording ? '停止' : '开始',
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailChip extends StatelessWidget {
  const _DetailChip({required this.onTap, this.standalone = false});

  final VoidCallback onTap;
  final bool standalone;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: standalone ? 10 : 8,
          vertical: standalone ? 4 : 2,
        ),
        decoration: BoxDecoration(
          color: standalone ? null : const Color(0x33FFFFFF),
          gradient: standalone
              ? const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x3D131E31), Color(0x70131E31)],
                )
              : null,
          borderRadius: BorderRadius.circular(99),
          border: standalone
              ? Border.all(color: const Color(0x29FFFFFF))
              : null,
        ),
        child: Text(
          '详情',
          style: TextStyle(
            fontSize: standalone ? 11 : 10,
            fontWeight: FontWeight.w500,
            color: Colors.white.withValues(alpha: 0.95),
          ),
        ),
      ),
    );
  }
}

class _CardIcon extends StatelessWidget {
  const _CardIcon({
    required this.icon,
    required this.color,
    required this.tooltip,
  });

  final IconData icon;
  final Color color;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Padding(
        padding: const EdgeInsets.only(left: 2),
        child: Icon(icon, size: 14, color: color),
      ),
    );
  }
}

/// 录制中的呼吸红点（对齐 biliLive-tools 卡片的脉冲动画）。
class _PulsingDot extends StatefulWidget {
  const _PulsingDot();

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: Tween<double>(
        begin: 0.85,
        end: 1.05,
      ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
      child: const StatusDot(color: Color(0xFFFF4D4F), size: 8),
    );
  }
}

/// `上次录制` 的相对时间描述。
String _recentRecordText(int timeMs, DateTime now) {
  final diff = now.difference(DateTime.fromMillisecondsSinceEpoch(timeMs));
  if (diff.isNegative) return '刚刚';
  if (diff.inMinutes < 1) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24) return '${diff.inHours} 小时前';
  if (diff.inDays < 30) return '${diff.inDays} 天前';
  final dt = DateTime.fromMillisecondsSinceEpoch(timeMs);
  return '${dt.month}月${dt.day}日';
}

/// 首屏骨架屏：首次拉取还没回来时先铺位，比空白 + "暂无直播间" 更不吓人。
class RoomListSkeleton extends StatefulWidget {
  const RoomListSkeleton({super.key, this.cardMode = true, this.count = 4});

  final bool cardMode;
  final int count;

  @override
  State<RoomListSkeleton> createState() => _RoomListSkeletonState();
}

class _RoomListSkeletonState extends State<RoomListSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    final base = t.isDark
        ? Colors.white.withValues(alpha: 0.06)
        : BaoSemantic.inkBase.withValues(alpha: 0.055);
    final strong = t.isDark
        ? Colors.white.withValues(alpha: 0.10)
        : BaoSemantic.inkBase.withValues(alpha: 0.09);

    Widget block({double? h, double? w, double r = 6}) => Container(
      height: h,
      width: w,
      decoration: BoxDecoration(
        color: strong,
        borderRadius: BorderRadius.circular(r),
      ),
    );

    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final opacity = 0.55 + 0.45 * _c.value;
        return Opacity(
          opacity: opacity,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: widget.cardMode
                ? const EdgeInsets.fromLTRB(20, 12, 20, 22)
                : const EdgeInsets.only(top: 4, bottom: 20),
            children: [
              for (var i = 0; i < widget.count; i++)
                Padding(
                  padding: EdgeInsets.only(bottom: widget.cardMode ? 12 : 0),
                  child: widget.cardMode
                      ? Container(
                          decoration: BoxDecoration(
                            color: t.canvas,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: t.line),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              AspectRatio(
                                aspectRatio: 16 / 9,
                                child: ColoredBox(color: base),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  12,
                                  12,
                                  14,
                                ),
                                child: Row(
                                  children: [
                                    block(h: 44, w: 44, r: 5),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          block(h: 12, w: 110),
                                          const SizedBox(height: 8),
                                          block(h: 10, w: 160),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )
                      : SizedBox(
                          height: 74,
                          child: Row(
                            children: [
                              const SizedBox(width: 16),
                              block(h: 44, w: 44, r: 6),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    block(h: 12, w: 120),
                                    const SizedBox(height: 8),
                                    block(h: 10, w: 170),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
            ],
          ),
        );
      },
    );
  }
}
