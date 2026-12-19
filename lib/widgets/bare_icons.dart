import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/flush_theme.dart';

/// 1:1 Bare Duotone Line Icons from finalized UI prototype.
/// Zero background boxes: 1.65px charcoal outer stroke + semantic colored inner accent.
enum BareIconKind {
  add,
  retry,
  check,
  clean,
  skip,
  stop,
  tvBili,
  accDouyu,
  bell,
  disk,
  server,
  key,
  update,
  layoutView,
  haptic,
  info,
  versionTag,
  tutorial,
  brandMark,
  palette,
  moon,
  tabHome,
  tabHomeActive,
  tabRooms,
  tabRoomsActive,
  tabQueue,
  tabQueueActive,
  tabTools,
  tabToolsActive,
  tabMine,
  tabMineActive,
}

class BareDuotoneIcon extends StatelessWidget {
  const BareDuotoneIcon(
    this.kind, {
    super.key,
    this.size = 22,
    this.primaryOverride,
  });

  final BareIconKind kind;
  final double size;
  final Color? primaryOverride;

  @override
  Widget build(BuildContext context) {
    final t = BaoTokens.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _BareIconPainter(
          kind: kind,
          tokens: t,
          primaryOverride: primaryOverride,
        ),
      ),
    );
  }
}

class _BareIconPainter extends CustomPainter {
  const _BareIconPainter({
    required this.kind,
    required this.tokens,
    this.primaryOverride,
  });

  final BareIconKind kind;
  final BaoTokens tokens;
  final Color? primaryOverride;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    canvas.save();
    canvas.scale(s, s);

    final primary = primaryOverride ?? tokens.ink1;
    final strokeMain = Paint()
      ..color = primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.68
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    Paint accentStroke(Color c, [double w = 1.85]) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    Paint fill(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.fill;

    switch (kind) {
      case BareIconKind.add:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3, 4.5, 18, 15),
            const Radius.circular(3.2),
          ),
          strokeMain,
        );
        final p = accentStroke(tokens.blue);
        canvas.drawLine(const Offset(12, 8.8), const Offset(12, 15.2), p);
        canvas.drawLine(const Offset(8.8, 12), const Offset(15.2, 12), p);
        break;

      case BareIconKind.retry:
        final rect = Rect.fromCircle(center: const Offset(12, 12), radius: 7.5);
        canvas.drawArc(rect, 0, math.pi * 1.72, false, strokeMain);
        final p = Path()
          ..moveTo(19.6, 4.4)
          ..lineTo(19.6, 8.2)
          ..lineTo(15.8, 8.2);
        canvas.drawPath(p, accentStroke(tokens.orange));
        break;

      case BareIconKind.check:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(4, 3.5, 16, 17),
            const Radius.circular(3.0),
          ),
          strokeMain,
        );
        final p = Path()
          ..moveTo(8.8, 12.3)
          ..lineTo(11.0, 14.6)
          ..lineTo(15.3, 10.0);
        canvas.drawPath(p, accentStroke(tokens.emerald));
        break;

      case BareIconKind.clean:
        final body = RRect.fromRectAndCorners(
          const Rect.fromLTWH(5.5, 7.2, 13, 13.3),
          bottomLeft: const Radius.circular(2.2),
          bottomRight: const Radius.circular(2.2),
        );
        canvas.drawRRect(body, strokeMain);
        canvas.drawLine(
          const Offset(3.8, 7.2),
          const Offset(20.2, 7.2),
          strokeMain,
        );
        final p = accentStroke(tokens.violet, 1.75);
        canvas.drawLine(const Offset(9.5, 4.4), const Offset(14.5, 4.4), p);
        canvas.drawLine(const Offset(10, 11), const Offset(10, 16), p);
        canvas.drawLine(const Offset(14, 11), const Offset(14, 16), p);
        break;

      case BareIconKind.skip:
        final tri = Path()
          ..moveTo(5, 6)
          ..lineTo(13, 12)
          ..lineTo(5, 18)
          ..close();
        canvas.drawPath(tri, strokeMain);
        canvas.drawLine(
          const Offset(18, 6),
          const Offset(18, 18),
          accentStroke(tokens.amber, 1.9),
        );
        break;

      case BareIconKind.stop:
        canvas.drawCircle(const Offset(12, 12), 8.5, strokeMain);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(9, 9, 6, 6),
            const Radius.circular(1.2),
          ),
          fill(tokens.red),
        );
        break;

      case BareIconKind.tvBili:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 6.5, 17, 12.5),
            const Radius.circular(3.0),
          ),
          strokeMain,
        );
        final p = accentStroke(tokens.pink, 1.75);
        canvas.drawLine(const Offset(8, 3.5), const Offset(10.5, 6.5), p);
        canvas.drawLine(const Offset(16, 3.5), const Offset(13.5, 6.5), p);
        canvas.drawLine(const Offset(9, 12), const Offset(9, 14), p);
        canvas.drawLine(const Offset(15, 12), const Offset(15, 14), p);
        break;

      case BareIconKind.accDouyu:
        canvas.drawCircle(const Offset(12, 12), 8.5, strokeMain);
        final tri = Path()
          ..moveTo(10, 8.8)
          ..lineTo(15.2, 12)
          ..lineTo(10, 15.2)
          ..close();
        canvas.drawPath(tri, accentStroke(tokens.orange, 1.75));
        break;

      case BareIconKind.bell:
        final bell = Path()
          ..moveTo(6, 9.5)
          ..arcToPoint(const Offset(18, 9.5), radius: const Radius.circular(6))
          ..lineTo(20.2, 16.7)
          ..lineTo(3.8, 16.7)
          ..close();
        canvas.drawPath(bell, strokeMain);
        canvas.drawArc(
          const Rect.fromLTWH(9.8, 17.5, 4.4, 3.8),
          0,
          math.pi,
          false,
          accentStroke(tokens.red, 1.8),
        );
        break;

      case BareIconKind.disk:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 6, 17, 12),
            const Radius.circular(2.6),
          ),
          strokeMain,
        );
        canvas.drawLine(
          const Offset(7.5, 12),
          const Offset(12, 12),
          accentStroke(tokens.blue),
        );
        canvas.drawCircle(const Offset(16, 12), 1.3, fill(tokens.emerald));
        break;

      case BareIconKind.server:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 4.5, 17, 6.2),
            const Radius.circular(2.0),
          ),
          strokeMain,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3.5, 13.3, 17, 6.2),
            const Radius.circular(2.0),
          ),
          strokeMain,
        );
        canvas.drawCircle(const Offset(7.5, 7.6), 1.15, fill(tokens.blue));
        canvas.drawCircle(const Offset(7.5, 16.4), 1.15, fill(tokens.emerald));
        break;

      case BareIconKind.key:
        canvas.drawCircle(const Offset(8.5, 12), 4.5, strokeMain);
        final p = accentStroke(tokens.blue, 1.75);
        canvas.drawLine(const Offset(13, 12), const Offset(20.5, 12), p);
        canvas.drawLine(const Offset(18, 12), const Offset(18, 14.8), p);
        canvas.drawLine(const Offset(15.2, 12), const Offset(15.2, 14.0), p);
        break;

      case BareIconKind.update:
        canvas.drawCircle(const Offset(12, 12), 8.5, strokeMain);
        final up = accentStroke(tokens.blue, 1.8);
        canvas.drawLine(const Offset(12, 15.8), const Offset(12, 8.6), up);
        final head = Path()
          ..moveTo(8.8, 11.4)
          ..lineTo(12, 8.2)
          ..lineTo(15.2, 11.4);
        canvas.drawPath(head, up);
        break;

      case BareIconKind.brandMark:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(2.6, 4.1, 18.8, 13.9),
            const Radius.circular(3.4),
          ),
          strokeMain,
        );
        canvas.drawLine(
          const Offset(7.9, 20.6),
          const Offset(16.1, 20.6),
          strokeMain,
        );
        canvas.drawCircle(const Offset(9.2, 11.1), 2.0, fill(tokens.red));
        final p = accentStroke(tokens.blue, 1.75);
        canvas.drawLine(const Offset(13.2, 9.1), const Offset(13.2, 13.1), p);
        canvas.drawLine(const Offset(15.8, 10.3), const Offset(15.8, 11.9), p);
        break;

      case BareIconKind.palette:
        canvas.drawCircle(const Offset(12, 12), 8.5, strokeMain);
        canvas.drawCircle(const Offset(12, 8.2), 1.35, fill(tokens.blue));
        canvas.drawCircle(const Offset(8.6, 13.5), 1.35, fill(tokens.red));
        canvas.drawCircle(const Offset(15.4, 13.5), 1.35, fill(tokens.emerald));
        break;

      case BareIconKind.moon:
        final p = Path()
          ..moveTo(15.0, 3.0)
          ..arcToPoint(
            const Offset(15.0, 21.0),
            radius: const Radius.circular(9),
            clockwise: false,
          )
          ..arcToPoint(
            const Offset(15.0, 3.0),
            radius: const Radius.circular(10.5),
            clockwise: false,
          )
          ..close();
        canvas.drawPath(p, strokeMain);
        break;

      case BareIconKind.tabHome:
      case BareIconKind.tabHomeActive:
        final p = Path()
          ..moveTo(12, 3.2)
          ..lineTo(3.5, 10.0)
          ..lineTo(3.5, 19.8)
          ..lineTo(9.7, 19.8)
          ..lineTo(9.7, 14.3)
          ..lineTo(14.3, 14.3)
          ..lineTo(14.3, 19.8)
          ..lineTo(20.5, 19.8)
          ..lineTo(20.5, 10.0)
          ..close();
        if (kind == BareIconKind.tabHomeActive) {
          canvas.drawPath(p, fill(primary));
        } else {
          canvas.drawPath(p, strokeMain..strokeWidth = 1.55);
        }
        break;

      case BareIconKind.tabRooms:
      case BareIconKind.tabRoomsActive:
        final r = RRect.fromRectAndRadius(
          const Rect.fromLTWH(3, 4.4, 18, 12.6),
          const Radius.circular(2.3),
        );
        if (kind == BareIconKind.tabRoomsActive) {
          canvas.drawRRect(r, fill(primary));
          canvas.drawLine(
            const Offset(8, 20.1),
            const Offset(16, 20.1),
            strokeMain..strokeWidth = 1.85,
          );
        } else {
          canvas.drawRRect(r, strokeMain..strokeWidth = 1.55);
          canvas.drawLine(
            const Offset(8.5, 20),
            const Offset(15.5, 20),
            strokeMain,
          );
        }
        break;

      case BareIconKind.tabQueue:
      case BareIconKind.tabQueueActive:
        if (kind == BareIconKind.tabQueueActive) {
          final f = fill(primary);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(3, 4.4, 18, 3.8),
              const Radius.circular(1.3),
            ),
            f,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(3, 10.1, 18, 3.8),
              const Radius.circular(1.3),
            ),
            f,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(3, 15.8, 11.5, 3.8),
              const Radius.circular(1.3),
            ),
            f,
          );
        } else {
          final st = strokeMain..strokeWidth = 1.55;
          canvas.drawLine(const Offset(4, 6.5), const Offset(20, 6.5), st);
          canvas.drawLine(const Offset(4, 12), const Offset(20, 12), st);
          canvas.drawLine(const Offset(4, 17.5), const Offset(14.5, 17.5), st);
        }
        break;

      case BareIconKind.layoutView:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(4, 4, 6.8, 6.8),
            const Radius.circular(1.8),
          ),
          strokeMain,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(13.2, 4, 6.8, 6.8),
            const Radius.circular(1.8),
          ),
          accentStroke(tokens.blue, 1.7),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(4, 13.2, 6.8, 6.8),
            const Radius.circular(1.8),
          ),
          strokeMain,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(13.2, 13.2, 6.8, 6.8),
            const Radius.circular(1.8),
          ),
          strokeMain,
        );
        break;

      case BareIconKind.haptic:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(7.2, 3.8, 9.6, 16.4),
            const Radius.circular(2.4),
          ),
          strokeMain,
        );
        final hp = accentStroke(tokens.emerald, 1.75);
        canvas.drawLine(const Offset(4.2, 9.2), const Offset(4.2, 14.8), hp);
        canvas.drawLine(const Offset(19.8, 9.2), const Offset(19.8, 14.8), hp);
        break;

      case BareIconKind.info:
        canvas.drawCircle(const Offset(12, 12), 8.2, strokeMain);
        canvas.drawCircle(const Offset(12, 8.4), 1.05, fill(tokens.blue));
        canvas.drawLine(
          const Offset(12, 11.4),
          const Offset(12, 16.2),
          accentStroke(tokens.blue, 1.9),
        );
        break;

      case BareIconKind.versionTag:
        final tp = Path()
          ..moveTo(4.2, 7.6)
          ..lineTo(14.8, 7.6)
          ..lineTo(20.0, 12.0)
          ..lineTo(14.8, 16.4)
          ..lineTo(4.2, 16.4)
          ..close();
        canvas.drawPath(tp, strokeMain);
        canvas.drawCircle(const Offset(9.0, 12.0), 1.4, fill(tokens.blue));
        break;

      case BareIconKind.tutorial:
        canvas.drawCircle(const Offset(12, 12), 8.2, strokeMain);
        final tri = Path()
          ..moveTo(10.2, 8.6)
          ..lineTo(15.6, 12)
          ..lineTo(10.2, 15.4)
          ..close();
        canvas.drawPath(tri, fill(tokens.blue));
        break;

      case BareIconKind.tabTools:
      case BareIconKind.tabToolsActive:
        const rects = [
          Rect.fromLTWH(3, 3, 7, 7),
          Rect.fromLTWH(14, 3, 7, 7),
          Rect.fromLTWH(3, 14, 7, 7),
          Rect.fromLTWH(14, 14, 7, 7),
        ];
        for (final rect in rects) {
          final rounded = RRect.fromRectAndRadius(
            rect,
            const Radius.circular(1.5),
          );
          if (kind == BareIconKind.tabToolsActive) {
            canvas.drawRRect(rounded, fill(primary));
          } else {
            canvas.drawRRect(rounded, strokeMain);
          }
        }
      case BareIconKind.tabMine:
      case BareIconKind.tabMineActive:
        if (kind == BareIconKind.tabMineActive) {
          final f = fill(primary);
          canvas.drawCircle(const Offset(12, 7.8), 4.0, f);
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              const Rect.fromLTWH(4.5, 14.0, 15, 6.4),
              topLeft: const Radius.circular(7),
              topRight: const Radius.circular(7),
              bottomLeft: const Radius.circular(1.4),
              bottomRight: const Radius.circular(1.4),
            ),
            f,
          );
        } else {
          final st = strokeMain..strokeWidth = 1.55;
          canvas.drawCircle(const Offset(12, 8.0), 3.8, st);
          canvas.drawArc(
            const Rect.fromLTWH(4.8, 14.6, 14.4, 10.0),
            math.pi,
            math.pi,
            false,
            st,
          );
        }
        break;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BareIconPainter oldDelegate) {
    return oldDelegate.kind != kind ||
        oldDelegate.tokens.paletteId != tokens.paletteId ||
        oldDelegate.primaryOverride != primaryOverride;
  }
}
