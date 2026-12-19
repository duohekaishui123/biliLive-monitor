import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'flush_theme.dart';

/// 全屏背景样式（对齐「背景多样化」需求）。纯绘制实现，无图片资源，
/// 深浅色自动适配，低透明度保证所有文字仍然清晰。
enum BaoBackdropId {
  plain('plain', '纯白'),
  mist('mist', '晨雾'),
  glow('glow', '光斑'),
  grid('grid', '细格'),
  aurora('aurora', '极光'),
  neon('neon', '霓虹'),
  stars('stars', '星河'),
  wave('wave', '波纹'),
  mesh('mesh', '织网'),
  dune('dune', '沙丘'),
  dots('dots', '圆点'),
  prism('prism', '棱镜'),
  halo('halo', '流光'),
  bokeh('bokeh', '光点');

  const BaoBackdropId(this.key, this.label);

  final String key;
  final String label;

  BaoBackdropId next() {
    final values = BaoBackdropId.values;
    return values[(index + 1) % values.length];
  }

  static BaoBackdropId fromKey(String? key) {
    for (final item in BaoBackdropId.values) {
      if (item.key == key) return item;
    }
    return BaoBackdropId.mist;
  }
}

/// 页面统一背景层：底色 + 顶部渐隐的装饰光斑 / 网格。
///
/// 用法：在 `Scaffold(body:)` 或页面根部包一层，页面自身的容器改用
/// `Colors.transparent`（首页白色画布用 92% 白），装饰就会在文字后面淡淡透出。
class BaoBackdrop extends StatelessWidget {
  const BaoBackdrop({
    super.key,
    required this.id,
    required this.child,
    this.strength = 1.0,
  });

  final BaoBackdropId id;
  final Widget child;

  /// 装饰强度：0.55 淡 / 1.0 标准 / 1.6 浓。文字可读性靠透明度上限兜底。
  final double strength;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return ColoredBox(
      color: t.pageBg,
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _BackdropPainter(
                  tokens: t,
                  id: id,
                  strength: strength,
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  const _BackdropPainter({
    required this.tokens,
    required this.id,
    this.strength = 1.0,
  });

  final BaoTokens tokens;
  final BaoBackdropId id;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (id == BaoBackdropId.plain || size.isEmpty) return;
    final t = tokens;
    final w = size.width;
    final h = size.height;
    final scale = strength.isFinite ? strength.clamp(0.4, 2.0).toDouble() : 1.0;
    // 深色页面本身更深，装饰要压一点才不会糊；浅色页面已成浅灰，
    // 装饰保持满强度正好托住顶部。
    final decor = (t.isDark ? 0.72 : 1.0) * scale;

    // 顶部整块底色渐隐，让头部与内容自然衔接（只铺上方约三分之一）。
    final topH = math.min(h * 0.36, 300.0);
    final topGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        t.headBg,
        t.headBg.withValues(alpha: t.isDark ? 0.50 : 0.42),
        t.pageBg.withValues(alpha: 0),
      ],
      stops: const [0.0, 0.44, 1.0],
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, topH),
      Paint()..shader = topGradient.createShader(Rect.fromLTWH(0, 0, w, topH)),
    );

    void blob(double cx, double cy, double radius, Color color) {
      final center = Offset(cx * w, cy * h);
      final r = radius * w;
      final rect = Rect.fromCircle(center: center, radius: r);
      // 竖向衰减：越靠页面下方越淡，装饰只聚在上部，长列表下方保持干净。
      final falloff = 1.0 - 0.55 * ((cy - 0.16) / 0.84).clamp(0.0, 1.0);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: color.a * decor * falloff),
              color.withValues(alpha: 0),
            ],
          ).createShader(rect),
      );
    }

    switch (id) {
      case BaoBackdropId.plain:
        return;
      case BaoBackdropId.mist:
        blob(0.06, -0.02, 0.72, t.blue.withValues(alpha: 0.16));
        blob(1.02, 0.06, 0.62, t.violet.withValues(alpha: 0.12));
        blob(0.55, 0.30, 0.85, t.emerald.withValues(alpha: 0.07));
      case BaoBackdropId.glow:
        blob(0.14, 0.04, 0.80, t.navActive.withValues(alpha: 0.20));
        blob(0.96, 0.12, 0.66, t.pink.withValues(alpha: 0.12));
        blob(0.46, 0.48, 0.95, t.violet.withValues(alpha: 0.09));
        blob(0.90, 0.62, 0.70, t.emerald.withValues(alpha: 0.08));
      case BaoBackdropId.grid:
        final paint = Paint()
          ..color = t.ink3.withValues(alpha: t.isDark ? 0.16 : 0.10)
          ..strokeWidth = 1;
        const step = 28.0;
        for (double x = step; x < w; x += step) {
          canvas.drawLine(Offset(x, 0), Offset(x, h), paint);
        }
        for (double y = step; y < h; y += step) {
          canvas.drawLine(Offset(0, y), Offset(w, y), paint);
        }
        // 网格外再压一层柔和光斑，避免"表格感"过强。
        blob(0.18, 0.02, 0.72, t.navActive.withValues(alpha: 0.14));
        blob(0.92, 0.18, 0.58, t.violet.withValues(alpha: 0.10));
      case BaoBackdropId.aurora:
        blob(0.02, 0.10, 0.92, t.emerald.withValues(alpha: 0.18));
        blob(0.88, 0.02, 0.74, t.blue.withValues(alpha: 0.18));
        blob(0.50, 0.34, 0.86, t.amber.withValues(alpha: 0.08));
        blob(1.00, 0.52, 0.62, t.violet.withValues(alpha: 0.10));
      case BaoBackdropId.neon:
        // 三条斜向光带 + 两端光晕，模拟霓虹灯管。
        final colors = [t.blue, t.violet, t.pink];
        for (var i = 0; i < 3; i++) {
          final shift = i * 0.22;
          final path = Path()
            ..moveTo(-0.1 * w, (0.30 + shift) * h)
            ..quadraticBezierTo(
              w * 0.45,
              (0.05 + shift) * h,
              w * 1.1,
              (0.34 + shift) * h,
            );
          canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4
              ..color = colors[i].withValues(alpha: t.isDark ? 0.55 : 0.32),
          );
          canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 8
              ..color = colors[i].withValues(alpha: t.isDark ? 0.10 : 0.05),
          );
        }
        blob(0.02, 0.06, 0.55, t.violet.withValues(alpha: 0.14));
        blob(0.98, 0.30, 0.50, t.pink.withValues(alpha: 0.10));
      case BaoBackdropId.stars:
        final random = math.Random(20261216);
        final count = (w * h / 5200).clamp(40, 150).toInt();
        for (var i = 0; i < count; i++) {
          final dx = random.nextDouble() * w;
          final dy = random.nextDouble() * h * 0.9;
          final radius = 0.6 + random.nextDouble() * 1.7;
          final alpha = 0.14 + random.nextDouble() * 0.36;
          final color = random.nextBool() ? t.blue : t.violet;
          canvas.drawCircle(
            Offset(dx, dy),
            radius * 3.2,
            Paint()
              ..color = color.withValues(
                alpha: alpha * 0.16 * (t.isDark ? 1.0 : 0.7),
              ),
          );
          canvas.drawCircle(
            Offset(dx, dy),
            radius,
            Paint()
              ..color = color.withValues(
                alpha: alpha * (t.isDark ? 0.9 : 0.55),
              ),
          );
        }
        blob(0.20, -0.04, 0.70, t.blue.withValues(alpha: 0.16));
        blob(0.85, 0.10, 0.55, t.violet.withValues(alpha: 0.12));
      case BaoBackdropId.wave:
        final base = Offset(w * 0.92, h * 0.18);
        for (var i = 0; i < 7; i++) {
          final radius = w * (0.18 + i * 0.18);
          canvas.drawCircle(
            base,
            radius,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1
              ..color = t.blue.withValues(
                alpha: (0.16 - i * 0.018).clamp(0.02, 0.16).toDouble() * decor,
              ),
          );
        }
        blob(0.94, 0.16, 0.55, t.emerald.withValues(alpha: 0.14));
        blob(0.06, 0.55, 0.60, t.blue.withValues(alpha: 0.12));
      case BaoBackdropId.mesh:
        // 双向细斜线交织成网，交点处再点一层小亮斑。
        final meshPaint = Paint()
          ..strokeWidth = 1
          ..color = t.ink3.withValues(alpha: (t.isDark ? 0.14 : 0.09) * scale);
        const gap = 36.0;
        for (double d = -h; d < w; d += gap) {
          canvas.drawLine(Offset(d, 0), Offset(d + h, h), meshPaint);
        }
        for (double d = 0; d < w + h; d += gap) {
          canvas.drawLine(Offset(d, 0), Offset(d - h, h), meshPaint);
        }
        blob(0.10, 0.02, 0.70, t.navActive.withValues(alpha: 0.13));
        blob(0.95, 0.24, 0.58, t.pink.withValues(alpha: 0.09));
      case BaoBackdropId.dune:
        // 底部两层沙丘弧线，一层实、一层虚，营造纵深。
        final sand = Path()
          ..moveTo(0, h * 0.82)
          ..quadraticBezierTo(w * 0.30, h * 0.66, w * 0.58, h * 0.80)
          ..quadraticBezierTo(w * 0.82, h * 0.90, w, h * 0.78)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(
          sand,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                t.amber.withValues(alpha: 0.10 * decor),
                t.pageBg.withValues(alpha: 0),
              ],
            ).createShader(Rect.fromLTWH(0, h * 0.66, w, h * 0.34)),
        );
        final ridge = Path()
          ..moveTo(0, h * 0.90)
          ..quadraticBezierTo(w * 0.42, h * 0.78, w, h * 0.92);
        canvas.drawPath(
          ridge,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = t.amber.withValues(alpha: 0.22 * decor),
        );
        blob(0.82, 0.06, 0.60, t.amber.withValues(alpha: 0.12));
        blob(0.12, 0.20, 0.52, t.blue.withValues(alpha: 0.08));
      case BaoBackdropId.dots:
        // 圆点阵列，越靠右下越大，形成缓慢的呼吸感。
        final dotRandom = math.Random(7621);
        const dotStep = 26.0;
        for (double y = dotStep * 0.6; y < h; y += dotStep) {
          for (double x = dotStep * 0.6; x < w; x += dotStep) {
            final falloff = (1 - (x / w) * 0.5 - (y / h) * 0.3)
                .clamp(0.25, 1.0)
                .toDouble();
            final r = (0.9 + dotRandom.nextDouble() * 0.9) * falloff;
            canvas.drawCircle(
              Offset(
                x + dotRandom.nextDouble() * 3,
                y + dotRandom.nextDouble() * 3,
              ),
              r,
              Paint()
                ..color = t.ink3.withValues(
                  alpha: 0.16 * falloff * (t.isDark ? 1.0 : 0.8) * scale,
                ),
            );
          }
        }
        blob(0.20, 0.04, 0.66, t.violet.withValues(alpha: 0.11));
        blob(0.88, 0.40, 0.54, t.emerald.withValues(alpha: 0.09));
      case BaoBackdropId.prism:
        // 三束从右上散开的等腰光带，低透明叠色。
        final beamColors = [t.blue, t.violet, t.emerald];
        for (var i = 0; i < 3; i++) {
          final beamPath = Path()
            ..moveTo(w * 1.0, -0.05 * h)
            ..lineTo(w * (0.20 + i * 0.16), h * 1.05)
            ..lineTo(w * (0.44 + i * 0.16), h * 1.05)
            ..close();
          canvas.drawPath(
            beamPath,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [
                  beamColors[i].withValues(
                    alpha: (t.isDark ? 0.16 : 0.10) * scale,
                  ),
                  beamColors[i].withValues(alpha: 0),
                ],
              ).createShader(Rect.fromLTWH(0, 0, w, h)),
          );
        }
        blob(1.0, -0.02, 0.62, t.blue.withValues(alpha: 0.16));
        blob(0.30, 1.0, 0.70, t.violet.withValues(alpha: 0.10));
      case BaoBackdropId.halo:
        // 一道斜向玻璃反光 + 边缘细高光，左上角再压一团亮斑。
        final streak = Path()
          ..moveTo(-0.06 * w, 0.44 * h)
          ..lineTo(w * 0.52, -0.06 * h)
          ..lineTo(w * 0.76, -0.06 * h)
          ..lineTo(w * 0.16, 0.44 * h)
          ..close();
        canvas.drawPath(
          streak,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: t.isDark ? 0.09 : 0.62),
                Colors.white.withValues(alpha: 0),
              ],
            ).createShader(Rect.fromLTWH(0, 0, w, h * 0.44)),
        );
        canvas.drawLine(
          Offset(-0.06 * w, 0.44 * h),
          Offset(w * 0.52, -0.06 * h),
          Paint()
            ..strokeWidth = 1.2
            ..color = Colors.white.withValues(alpha: t.isDark ? 0.22 : 0.75),
        );
        blob(0.08, -0.08, 0.80, t.navActive.withValues(alpha: 0.22));
        blob(0.94, 0.10, 0.60, t.pink.withValues(alpha: 0.14));
        blob(0.56, 0.42, 0.86, t.violet.withValues(alpha: 0.08));
      case BaoBackdropId.bokeh:
        // 焦外光点：环形渐变更像镜头的散景，中心补一颗小亮点。
        final bokehRandom = math.Random(9917);
        final bokehCount = (w * h / 26000).clamp(10, 26).toInt();
        const palette = [0, 1, 2, 3];
        for (final index in palette) {
          for (var i = index; i < bokehCount; i += 4) {
            final cx = bokehRandom.nextDouble() * w;
            final cy = bokehRandom.nextDouble() * h * 0.86;
            final radius = w * (0.035 + bokehRandom.nextDouble() * 0.10);
            final color = [t.blue, t.violet, t.pink, t.emerald][index];
            final alpha =
                (0.10 + bokehRandom.nextDouble() * 0.16) *
                (t.isDark ? 1.0 : 0.8);
            final center = Offset(cx, cy);
            canvas.drawCircle(
              center,
              radius,
              Paint()
                ..shader = RadialGradient(
                  colors: [
                    color.withValues(alpha: 0),
                    color.withValues(alpha: alpha * 0.75),
                    color.withValues(alpha: 0),
                  ],
                  stops: const [0.52, 0.86, 1.0],
                ).createShader(Rect.fromCircle(center: center, radius: radius)),
            );
            canvas.drawCircle(
              center,
              radius * 0.14,
              Paint()..color = color.withValues(alpha: alpha * 0.55),
            );
          }
        }
        blob(0.14, 0.0, 0.80, t.navActive.withValues(alpha: 0.16));
        blob(0.90, 0.34, 0.62, t.violet.withValues(alpha: 0.12));
    }

    // 底部面纱：把装饰往页面下部收干净，长列表往下滑时不会一直踩在光斑上。
    final veilTop = h * 0.58;
    if (h > veilTop) {
      final veilRect = Rect.fromLTWH(0, veilTop, w, h - veilTop);
      canvas.drawRect(
        veilRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              t.pageBg.withValues(alpha: 0),
              t.pageBg.withValues(alpha: t.isDark ? 0.55 : 0.45),
            ],
          ).createShader(veilRect),
      );
    }

    // 极淡颗粒：纯渐变在 OLED / 低色深屏上必出色带，撒一层噪点压住过渡。
    final grainRandom = math.Random(20321);
    final grainCount = (w * h / 1150).clamp(500, 1900).toInt();
    final grainAlpha = (t.isDark ? 0.042 : 0.032) * scale.clamp(0.6, 1.4);
    final grainPaint = Paint()
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..color = (t.isDark ? Colors.white : Colors.black).withValues(
        alpha: grainAlpha,
      );
    final grainPoints = <Offset>[
      for (var i = 0; i < grainCount; i++)
        Offset(grainRandom.nextDouble() * w, grainRandom.nextDouble() * h),
    ];
    canvas.drawPoints(ui.PointMode.points, grainPoints, grainPaint);
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter old) =>
      old.id != id || old.tokens != tokens || old.strength != strength;
}

/// 当前背景样式的缩略预览（设置面板用）。
class BaoBackdropSwatch extends StatelessWidget {
  const BaoBackdropSwatch({
    super.key,
    required this.id,
    this.size = 34,
    this.strength = 1.0,
  });

  final BaoBackdropId id;
  final double size;
  final double strength;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: t.pageBg)),
            Positioned.fill(
              child: CustomPaint(
                painter: _BackdropPainter(
                  tokens: t,
                  id: id,
                  strength: strength,
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: t.lineStrong),
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
