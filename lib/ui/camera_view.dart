import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' hide Text;

import '../app/app.dart';
import '../face/frame.dart';
import '../face/orbit.dart';
import 'css.dart';

/// The captured frame with a numbered box on each face. It is never saved.
class StillView extends StatefulWidget {
  const StillView(this.frame, this.matches, {super.key});
  final Frame frame;
  final List<Match> matches;
  @override
  State<StillView> createState() => _StillViewState();
}

class _StillViewState extends State<StillView> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void didUpdateWidget(StillView old) {
    super.didUpdateWidget(old);
    if (!identical(old.frame, widget.frame)) _decode();
  }

  void _decode() {
    final frame = widget.frame, rgb = frame.pixels, out = Uint8List(frame.width * frame.height * 4);
    for (var i = 0, o = 0; i < rgb.length; i += 3, o += 4) {
      out[o] = rgb[i];
      out[o + 1] = rgb[i + 1];
      out[o + 2] = rgb[i + 2];
      out[o + 3] = 255;
    }
    ui.decodeImageFromPixels(out, frame.width, frame.height, ui.PixelFormat.rgba8888, (image) {
      if (!mounted || !identical(frame, widget.frame)) return image.dispose();
      setState(() {
        _image?.dispose();
        _image = image;
      });
    });
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(widget.frame.width.toDouble(), widget.frame.height.toDouble()),
    painter: _StillPainter(_image, widget.matches),
  );
}

class _StillPainter extends CustomPainter {
  _StillPainter(this.image, this.matches);
  final ui.Image? image;
  final List<Match> matches;

  @override
  void paint(Canvas canvas, Size size) {
    if (image != null) canvas.drawImage(image!, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
    final k = math.max(22, (size.width / 21).round()).toDouble();
    for (final m in matches) {
      final b = m.face.box, color = Color(m.open ? 0xff7fffc8 : 0xffffcf72);
      canvas
        ..drawRect(Rect.fromLTWH(b.x, b.y, b.w, b.h), Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(3, k / 9))
        ..drawRect(Rect.fromLTWH(b.x, b.y, k, k), Paint()..color = color);
      final text = TextPainter(
        text: TextSpan(text: '${m.index}', style: TextStyle(fontSize: (k * .73).floorToDouble(), //
            fontWeight: FontWeight.bold, fontFamily: 'sans-serif', color: const Color(0xff07342f))),
        textDirection: TextDirection.ltr,
      )..layout();
      final base = text.computeDistanceToActualBaseline(TextBaseline.alphabetic);
      text.paint(canvas, Offset(b.x + k * .29, b.y + k * .75 - base));
    }
  }

  @override
  bool shouldRepaint(_StillPainter old) => old.image != image || !identical(old.matches, matches);
}

/// A dashed ellipse, with an optional shade over everything outside it.
class DashedOval extends CustomPainter {
  const DashedOval(this.color, {this.radius = .49, this.shade});
  final Color color;
  final double radius;
  final Color? shade;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size, corner = Radius.elliptical(size.width * radius, size.height * radius);
    if (shade != null) {
      canvas.drawPath(
          Path.combine(PathOperation.difference, Path()..addRect(box.inflate(400)),
              Path()..addRRect(RRect.fromRectAndRadius(box, corner))),
          Paint()..color = shade!);
    }
    final width = hair(2), wide = width * screenRatio >= 3, dash = width * (wide ? 2 : 3), gap = width * (wide ? 1 : 2);
    final line = Path()
      ..addRRect(RRect.fromRectAndRadius(box.deflate(width / 2),
          Radius.elliptical(corner.x - width / 2, corner.y - width / 2)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    for (final m in line.computeMetrics()) {
      // Whole dashes only, with the gap nearest to the one wanted, as Chrome does.
      final few = (m.length / (dash + gap)).floor(), more = few + 1;
      final loose = m.length / few - dash, tight = m.length / more - dash;
      final step = dash + (tight <= 0 || (loose - gap).abs() < (tight - gap).abs() ? loose : tight);
      for (var at = 0.0; at < m.length - 1; at += step) {
        canvas.drawPath(m.extractPath(at, at + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(DashedOval old) => old.color != color;
}

/// Forty ticks around the face and a gold dot at the angle still needed.
class OrbitPainter extends CustomPainter {
  OrbitPainter(Orbit orbit)
    : _lit = [for (var i = 1; i <= 8; i++) orbit.lit(i)], _next = orbit.next;
  final List<bool> _lit;
  final int _next;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 220);
    void ring({required bool shadow}) {
      for (var i = 0; i < 40; i++) {
        final k = 1 + ((i + 2) % 40) ~/ 5;
        canvas
          ..save()
          ..translate(110, 110)
          ..rotate(i * math.pi / 20)
          ..translate(-110, -110);
        const dark = Color(0x99000000);
        final blur = shadow ? const MaskFilter.blur(BlurStyle.normal, 1.5) : null;
        canvas.drawLine(const Offset(110, 6), const Offset(110, 16), Paint()
          ..color = shadow ? dark : _lit[k - 1] ? const Color(0xff63ffd2) : const Color(0xaaffffff)
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..maskFilter = blur);
        if (_next == k && i % 5 == 0) {
          canvas.drawCircle(const Offset(110, 11), 8, Paint()
            ..color = shadow ? dark : const Color(0xffffce57)
            ..maskFilter = blur);
          if (!shadow) {
            canvas.drawCircle(const Offset(110, 11), 8, Paint()
              ..color = const Color(0xff19312c)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2);
          }
        }
        canvas.restore();
      }
    }

    canvas
      ..save()
      ..translate(0, 1);
    ring(shadow: true);
    canvas.restore();
    ring(shadow: false);
  }

  @override
  bool shouldRepaint(OrbitPainter old) => old._next != _next || !_same(old._lit, _lit);
  static bool _same(List<bool> a, List<bool> b) => Iterable<int>.generate(8).every((i) => a[i] == b[i]);
}

/// Rebuilds with the scanner.
class OnScan extends StatelessWidget {
  const OnScan(this.scanner, this.build_, {super.key});
  final Scanner scanner;
  final Widget Function(BuildContext) build_;
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: scanner, builder: (context, _) => build_(context));
}

const camBack = Color(0xff10272a);

Text camText(String text, {double size = 12, double weight = 600}) =>
    Text(text, style: css(size: size, weight: weight, color: Ink.white));
