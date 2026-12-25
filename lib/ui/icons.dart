import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'lucide.dart';

final _paths = <String, Path>{};

/// An outline icon in the colour of the surrounding text.
class Ico extends StatelessWidget {
  const Ico(this.name, {this.size = 20, this.color, super.key});
  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: StrokePainter(
      _paths[name] ??= svgPaths(lucide[name] ?? lucide['info']!),
      color ?? DefaultTextStyle.of(context).style.color!,
    ),
  );
}

/// Draws a path from a 24 by 24 box.
class StrokePainter extends CustomPainter {
  const StrokePainter(this.path, this.color, {this.stroke = 1.9});
  final Path path;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    canvas.drawPath(path, strokePaint(color, stroke));
  }

  @override
  bool shouldRepaint(StrokePainter old) => old.color != color || old.path != path;
}

Paint strokePaint(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

Path svgPaths(Iterable<String> data) {
  final path = Path();
  for (final d in data) {
    path.addPath(svgPath(d), Offset.zero);
  }
  return path;
}

final _token = RegExp(r'[a-zA-Z]|[-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?');

/// Reads the path language of SVG.
Path svgPath(String d) {
  final path = Path();
  var at = 0, command = 'M';
  var pen = Offset.zero, start = Offset.zero, control = Offset.zero;

  bool numberNext() => at < d.length && RegExp(r'[\s,]*[-+.\d]').matchAsPrefix(d, at) != null;
  double number() {
    final m = _token.allMatches(d, at).first;
    at = m.end;
    return double.parse(m[0]!);
  }

  // The two flags of an arc may be written without a space.
  bool flag() {
    while (d[at] != '0' && d[at] != '1') {
      at++;
    }
    return d[at++] == '1';
  }

  while (true) {
    while (at < d.length && ' ,\n\t'.contains(d[at])) {
      at++;
    }
    if (at >= d.length) return path;
    if (!numberNext()) command = d[at++];
    final relative = command == command.toLowerCase(), from = relative ? pen : Offset.zero;
    Offset point() {
      final x = number();
      return from + Offset(x, number());
    }

    final before = pen;
    var smooth = false;
    switch (command.toUpperCase()) {
      case 'M':
        pen = start = point();
        path.moveTo(pen.dx, pen.dy);
        command = relative ? 'l' : 'L';
      case 'L':
        pen = point();
        path.lineTo(pen.dx, pen.dy);
      case 'H':
        pen = Offset(from.dx + number(), pen.dy);
        path.lineTo(pen.dx, pen.dy);
      case 'V':
        pen = Offset(pen.dx, from.dy + number());
        path.lineTo(pen.dx, pen.dy);
      case 'C' || 'S':
        final a = command.toUpperCase() == 'C' ? point() : pen * 2 - control, b = point();
        pen = point();
        control = b;
        smooth = true;
        path.cubicTo(a.dx, a.dy, b.dx, b.dy, pen.dx, pen.dy);
      case 'Q' || 'T':
        final a = command.toUpperCase() == 'Q' ? point() : pen * 2 - control;
        pen = point();
        control = a;
        smooth = true;
        path.quadraticBezierTo(a.dx, a.dy, pen.dx, pen.dy);
      case 'A':
        final radius = Radius.elliptical(number(), number()), turn = number(), large = flag(), sweep = flag();
        pen = point();
        path.arcToPoint(pen, radius: radius, rotation: turn, largeArc: large, clockwise: sweep);
      case 'Z':
        path.close();
        pen = start;
      default:
        throw FormatException('Unknown path command $command');
    }
    if (!smooth) control = pen;
    // A dot is a line without length. It only shows with a round cap when it moves.
    if (pen == before && command.toUpperCase() != 'Z') path.lineTo(pen.dx + .001, pen.dy);
  }
}

double radians(double degrees) => degrees * math.pi / 180;
