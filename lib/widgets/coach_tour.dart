import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/flush_theme.dart';

/// Widgets the in-app tour points at. Each key is attached to exactly one
/// live widget (home screen / bottom nav), so a static GlobalKey is safe.
class TourTargets {
  TourTargets._();

  static final serverPill = GlobalKey(debugLabel: 'tour.serverPill');
  static final addAction = GlobalKey(debugLabel: 'tour.addAction');
  static final firstRoom = GlobalKey(debugLabel: 'tour.firstRoom');
  static final roomsTab = GlobalKey(debugLabel: 'tour.roomsTab');
  static final queueTab = GlobalKey(debugLabel: 'tour.queueTab');
  static final mineTab = GlobalKey(debugLabel: 'tour.mineTab');
}

class CoachStep {
  const CoachStep({
    required this.target,
    required this.title,
    required this.body,
    this.radius = 12,
    this.padding = 6,
  });

  final GlobalKey target;
  final String title;
  final String body;
  final double radius;
  final double padding;
}

/// The default home-screen tour.
final List<CoachStep> kHomeTourSteps = [
  CoachStep(
    target: TourTargets.serverPill,
    title: '服务器状态',
    body: '绿点就是在线，点一下刷新',
    radius: 999,
    padding: 4,
  ),
  CoachStep(
    target: TourTargets.addAction,
    title: '添加直播间',
    body: '贴直播间链接或房间号，支持一次加多个',
  ),
  CoachStep(
    target: TourTargets.firstRoom,
    title: '直播间',
    body: '点开看直播，封面下角能直接开始 / 停止录制',
  ),
  CoachStep(
    target: TourTargets.roomsTab,
    title: '录制',
    body: '卡片上可开始/停止、切割，长按可批量选择',
  ),
  CoachStep(target: TourTargets.queueTab, title: '队列', body: '录完的转码和上传进度'),
  CoachStep(target: TourTargets.mineTab, title: '我的', body: '账号授权、主题和检查更新'),
];

/// Spotlight + speech-bubble tour over the real UI: dims everything, cuts a
/// hole around the current target, and walks through steps with 下一步.
/// Steps whose target isn't on screen (e.g. no rooms yet) are skipped.
class CoachTour extends StatefulWidget {
  const CoachTour({
    super.key,
    required this.steps,
    required this.onFinish,
    this.startDelay = Duration.zero,
  });

  final List<CoachStep> steps;
  final VoidCallback onFinish;
  final Duration startDelay;

  @override
  State<CoachTour> createState() => _CoachTourState();
}

class _CoachTourState extends State<CoachTour> with TickerProviderStateMixin {
  late final AnimationController _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  final List<int> _shown = [];
  int _index = -1;
  Rect? _from;
  Rect? _to;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(widget.startDelay, () {
      if (!mounted) return;
      WidgetsBinding.instance
        ..addPostFrameCallback((_) => _advance())
        ..scheduleFrame();
    });
  }

  @override
  void dispose() {
    _move.dispose();
    _pulse.dispose();
    super.dispose();
  }

  Rect? _rectOf(CoachStep step) {
    final ctx = step.target.currentContext;
    final me = context.findRenderObject() as RenderBox?;
    final box = ctx?.findRenderObject() as RenderBox?;
    if (box == null || me == null || !box.attached || !box.hasSize) {
      return null;
    }
    final tl = box.localToGlobal(Offset.zero, ancestor: me);
    final r = (tl & box.size).inflate(step.padding);
    if (r.width <= 0 || r.height <= 0) return null;
    if (!(Offset.zero & me.size).overlaps(r)) return null;
    return r;
  }

  int _visibleCountFrom(int start) {
    var n = 0;
    for (var i = start; i < widget.steps.length; i++) {
      if (_rectOf(widget.steps[i]) != null) n++;
    }
    return n;
  }

  void _advance() {
    if (_finished || !mounted) return;
    for (var i = _index + 1; i < widget.steps.length; i++) {
      final r = _rectOf(widget.steps[i]);
      if (r == null) continue;
      setState(() {
        _from = _to == null ? r.inflate(28) : _currentHole();
        _to = r;
        _index = i;
        _shown.add(i);
      });
      _move.forward(from: 0);
      return;
    }
    _finish();
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    widget.onFinish();
  }

  Rect _currentHole() {
    final t = Curves.easeInOutCubic.transform(_move.value);
    return Rect.lerp(_from, _to, t)!;
  }

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    if (_index < 0 || _to == null) {
      return const Positioned.fill(
        child: AbsorbPointer(child: SizedBox.expand()),
      );
    }
    final step = widget.steps[_index];
    final remaining = _visibleCountFrom(_index + 1);
    final isLast = remaining == 0;
    final total = _shown.length + remaining;

    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          return AnimatedBuilder(
            animation: Listenable.merge([_move, _pulse]),
            builder: (context, _) {
              final hole = _currentHole();
              final appear = Curves.easeOut.transform(
                ((_move.value - 0.5) / 0.5).clamp(0.0, 1.0),
              );
              return Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _advance,
                      child: CustomPaint(
                        painter: _SpotlightPainter(
                          hole: hole,
                          radius: step.radius,
                          pulse: _pulse.value * appear,
                          scrim: const Color(0xA6121722),
                        ),
                      ),
                    ),
                  ),
                  _Bubble(
                    screen: size,
                    target: _to!,
                    opacity: appear,
                    title: step.title,
                    body: step.body,
                    position: _shown.length,
                    total: total,
                    isLast: isLast,
                    accent: t.navActive,
                    tokens: t,
                    onNext: _advance,
                    onSkip: _finish,
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  _SpotlightPainter({
    required this.hole,
    required this.radius,
    required this.pulse,
    required this.scrim,
  });

  final Rect hole;
  final double radius;
  final double pulse;
  final Color scrim;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(radius, math.min(hole.width, hole.height) / 2);
    final rrect = RRect.fromRectAndRadius(hole, Radius.circular(r));
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(rrect);
    canvas.drawPath(path, Paint()..color = scrim);

    if (pulse > 0) {
      final grow = 10 * pulse;
      final ring = RRect.fromRectAndRadius(
        hole.inflate(grow),
        Radius.circular(r + grow),
      );
      canvas.drawRRect(
        ring,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white.withValues(alpha: 0.7 * (1 - pulse)),
      );
    }
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) =>
      old.hole != hole || old.radius != radius || old.pulse != pulse;
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.screen,
    required this.target,
    required this.opacity,
    required this.title,
    required this.body,
    required this.position,
    required this.total,
    required this.isLast,
    required this.accent,
    required this.tokens,
    required this.onNext,
    required this.onSkip,
  });

  final Size screen;
  final Rect target;
  final double opacity;
  final String title;
  final String body;
  final int position;
  final int total;
  final bool isLast;
  final Color accent;
  final BaoTokens tokens;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  static const _arrowH = 8.0;
  static const _gap = 10.0;
  static const _margin = 20.0;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final width = math.min(screen.width - _margin * 2, 280.0);
    final below = target.center.dy < screen.height * 0.55;
    final left = (target.center.dx - width / 2).clamp(
      _margin,
      screen.width - _margin - width,
    );
    final arrowX = (target.center.dx - left).clamp(18.0, width - 18.0);
    final slide = (1 - opacity) * 8 * (below ? -1 : 1);

    final card = Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(18, 16, 14, 10),
      decoration: BoxDecoration(
        color: t.canvas,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: t.ink1,
              decoration: TextDecoration.none,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: t.ink2,
              fontWeight: FontWeight.w400,
              decoration: TextDecoration.none,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 1; i <= total; i++)
                Container(
                  width: i == position ? 12 : 5,
                  height: 5,
                  margin: const EdgeInsets.only(right: 4),
                  decoration: BoxDecoration(
                    color: i == position ? accent : t.lineStrong,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              const Spacer(),
              if (!isLast)
                _TextAction(label: '跳过', color: t.ink3, onTap: onSkip),
              _TextAction(
                label: isLast ? '完成' : '下一步',
                color: accent,
                bold: true,
                onTap: onNext,
              ),
            ],
          ),
        ],
      ),
    );

    final arrow = CustomPaint(
      size: Size(width, _arrowH),
      painter: _ArrowPainter(x: arrowX, up: below, color: t.canvas),
    );

    return Positioned(
      left: left,
      top: below ? target.bottom + _gap + slide : null,
      bottom: below ? null : screen.height - target.top + _gap - slide,
      child: IgnorePointer(
        ignoring: opacity < 0.9,
        child: Opacity(
          opacity: opacity,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: below ? [arrow, card] : [card, arrow],
            ),
          ),
        ),
      ),
    );
  }
}

class _TextAction extends StatelessWidget {
  const _TextAction({
    required this.label,
    required this.color,
    required this.onTap,
    this.bold = false,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: color,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }
}

class _ArrowPainter extends CustomPainter {
  _ArrowPainter({required this.x, required this.up, required this.color});

  final double x;
  final bool up;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const half = 8.0;
    final path = Path();
    if (up) {
      path
        ..moveTo(x - half, size.height)
        ..lineTo(x, 0)
        ..lineTo(x + half, size.height);
    } else {
      path
        ..moveTo(x - half, 0)
        ..lineTo(x, size.height)
        ..lineTo(x + half, 0);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ArrowPainter old) =>
      old.x != x || old.up != up || old.color != color;
}
