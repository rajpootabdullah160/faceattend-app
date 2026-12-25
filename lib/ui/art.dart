import 'package:flutter/widgets.dart';

import 'icons.dart';

/// The attendance register drawing on the sign-in page.
class WelcomeArt extends StatelessWidget {
  const WelcomeArt({required this.width, required this.height, super.key});
  final double width, height;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(width, height), painter: const _Art());
}

class _Art extends CustomPainter {
  const _Art();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 270 < size.height / 142 ? size.width / 270 : size.height / 142;
    canvas
      ..translate((size.width - 270 * scale) / 2, (size.height - 142 * scale) / 2)
      ..scale(scale);
    void box(double x, double y, double w, double h, double r, int color) => canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)), Paint()..color = Color(color));
    void turned(double degrees, double x, double y, void Function() draw) {
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(radians(degrees))
        ..translate(-x, -y);
      draw();
      canvas.restore();
    }

    turned(-8, 128, 78, () {
      box(55, 20, 133, 106, 15, 0xff3c9e8e);
      box(63, 27, 120, 99, 12, 0xff69cab1);
    });
    turned(5, 140, 75, () {
      box(75, 14, 129, 115, 15, 0xfff7fffc);
      box(119, 9, 43, 12, 6, 0xffb2f8db);
      for (final (j, color) in const [0xfff4c47b, 0xff91ddc8, 0xffb9b4fa].indexed) {
        canvas
          ..save()
          ..translate(0, j * 29);
        canvas.drawCircle(const Offset(97, 42), 10.6, Paint()..color = Color(color));
        final dark = Paint()..color = const Color(0xff194e50);
        canvas.drawCircle(const Offset(97, 39), 3.6, dark);
        canvas.drawPath(svgPath('M91 48Q97 38 103 48'), dark);
        box(115, 36, j == 1 ? 38 : 49, 5, 2.5, 0xff34635e);
        box(115, 45, 30, 4, 2, 0xffbcded3);
        canvas.drawPath(svgPath('M177 41l3 3 7-7'), strokePaint(const Color(0xff008774), 3));
        canvas.restore();
      }
    });
    canvas
      ..drawCircle(const Offset(203, 102), 28, Paint()..color = const Color(0xffa4f5ce))
      ..drawCircle(const Offset(203, 102), 28, strokePaint(const Color(0xff07665b), 4))
      ..drawPath(svgPath('M191 102l8 8 16-17'), strokePaint(const Color(0xff07534a), 5))
      ..drawPath(svgPath('M30 73h15m-7-7v15M225 30h12m-6-6v12'), strokePaint(const Color(0xffe5b86d), 3));
  }

  @override
  bool shouldRepaint(_Art old) => false;
}
