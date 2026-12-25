import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart' hide Text;
import 'package:flutter/widgets.dart' as flutter show Text;

/// Colours, type and layout rules carried over from the original stylesheets.
abstract final class Ink {
  static const text = Color(0xff132d32);
  static const muted = Color(0xff607276);
  static const teal = Color(0xff007566);
  static const line = Color(0xffe0e8e8);
  static const soft = Color(0xffe1f5ee);
  static const page = Color(0xfff5f8f8);
  static const red = Color(0xffae3644);
  static const faded = Color(0xff869799);
  static const divider = Color(0xffeaf0ef);
  static const white = Color(0xffffffff);
}

/// Physical pixels per logical pixel, set by the shell.
double screenRatio = 1;

/// Borders are whole screen pixels in the original, rounded down.
double hair(double width) => math.max(1, (width * screenRatio + .001).floorToDouble()) / screenRatio;
BorderSide edge(Color color) => BorderSide(color: color, width: hair(1));

/// Background and text colour pairs, by class name.
class Tone {
  const Tone(this.back, this.text);
  final Color back, text;

  static const teal = Tone(Color(0xffdbf6ed), Color(0xff006453));
  static const violet = Tone(Color(0xffeee9ff), Color(0xff6446ae));
  static const amber = Tone(Color(0xfffff0d6), Color(0xff905407));
  static const blue = Tone(Color(0xffe4efff), Color(0xff255d9d));
  static const pink = Tone(Color(0xfffce6ef), Color(0xffa43568));
  static const olive = Tone(Color(0xffebf1d6), Color(0xff526a26));
  static const red = Tone(Color(0xffffe7e7), Ink.red);
  static const neutral = Tone(Color(0xffedf1f1), Color(0xff566b70));

  static Tone course(String colour) => switch (colour) {
    'violet' => violet,
    'amber' => amber,
    'blue' => blue,
    'pink' => pink,
    'olive' => olive,
    _ => teal,
  };

  static Tone status(String v) => switch (v) {
    'P' => teal,
    'A' => red,
    'E' => violet,
    'L' => amber,
    _ => neutral,
  };
}

/// Type with the body defaults of the original: 15 px, 1.42 lines, slightly tight.
TextStyle css({double size = 15, double weight = 400, double line = 1.42, double spacing = -.18, //
    Color color = Ink.text, bool tabular = false}) => TextStyle(
  fontFamily: 'DM',
  fontSize: size,
  height: line,
  letterSpacing: spacing,
  color: color,
  fontVariations: [ui.FontVariation('wght', weight)],
  fontFeatures: tabular ? const [ui.FontFeature.tabularFigures()] : null,
  leadingDistribution: TextLeadingDistribution.even,
  decoration: TextDecoration.none,
);

/// Text whose lines keep their fractional height, as in the original. Flutter rounds each
/// line to a whole pixel, which would move everything below it.
class Text extends StatelessWidget {
  const Text(String this.data, {this.style, this.textAlign, this.maxLines, this.overflow, this.softWrap, super.key})
    : span = null;
  const Text.rich(InlineSpan this.span, {this.style, this.textAlign, this.maxLines, this.overflow, this.softWrap, super.key})
    : data = null;

  final String? data;
  final InlineSpan? span;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    final size = MediaQuery.textScalerOf(context).scale(style.fontSize ?? 15), line = size * (style.height ?? 1.42);
    return _Lines(
      line: line,
      baseline: _baseline(size, line, MediaQuery.devicePixelRatioOf(context)),
      spacing: style.letterSpacing ?? 0,
      child: flutter.Text.rich(span ?? TextSpan(text: data), style: this.style, textAlign: textAlign, maxLines: maxLines,
          overflow: overflow, softWrap: softWrap),
    );
  }
}

/// Where Chrome puts the first baseline: font height and leading are whole screen pixels.
double _baseline(double size, double line, double ratio) {
  final up = (size * .992 * ratio).roundToDouble(), down = (size * .31 * ratio).roundToDouble();
  return (up + ((line * ratio - up - down) / 2).floorToDouble()) / ratio;
}

class _Lines extends SingleChildRenderObjectWidget {
  const _Lines({required this.line, required this.baseline, required this.spacing, required super.child});
  final double line, baseline, spacing;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLines(line, baseline, spacing);
  @override
  void updateRenderObject(BuildContext context, _RenderLines renderObject) => renderObject.set(line, baseline, spacing);
}

class _RenderLines extends RenderShiftedBox {
  _RenderLines(this._line, this._baseline, this._spacing) : super(null);
  double _line, _baseline, _spacing;

  void set(double line, double baseline, double spacing) {
    if (line == _line && baseline == _baseline && spacing == _spacing) return;
    _line = line;
    _baseline = baseline;
    _spacing = spacing;
    markNeedsLayout();
  }

  double _exact(double height) {
    final whole = _line.roundToDouble();
    return whole <= 0 ? height : (height / whole).round() * _line;
  }

  @override
  double computeMinIntrinsicHeight(double width) => _exact(super.computeMinIntrinsicHeight(width));
  @override
  double computeMaxIntrinsicHeight(double width) => _exact(super.computeMaxIntrinsicHeight(width));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final s = child!.getDryLayout(constraints.copyWith(minHeight: 0));
    return constraints.constrain(Size(s.width, _exact(s.height)));
  }

  @override
  double? computeDryBaseline(BoxConstraints constraints, TextBaseline baseline) {
    return _baseline;
  }

  @override
  void performLayout() {
    child!.layout(constraints.copyWith(minHeight: 0), parentUsesSize: true);
    final s = child!.size, height = _exact(s.height);
    size = constraints.constrain(Size(s.width, height));
    // CSS adds letter spacing after each letter. Flutter puts half on each side.
    final own = child!.getDistanceToBaseline(TextBaseline.alphabetic, onlyReal: true) ?? _baseline;
    (child!.parentData! as BoxParentData).offset = Offset(-_spacing / 2, _baseline - own);
  }
}

List<ui.FontVariation> wght(double w) => [ui.FontVariation('wght', w)];

/// A CSS shadow. The blur there is twice the standard deviation.
BoxShadow shadow(Color color, double y, double blur, [double spread = 0]) => BoxShadow(
  color: color,
  offset: Offset(0, y),
  blurRadius: math.max(0, (blur / 2 - .5) / .57735),
  spreadRadius: spread,
);

final cardShadow = [shadow(const Color(0x04193a41), 1, 2), shadow(const Color(0x06193a41), 3, 8)];

/// linear-gradient(angle, first, last)
class CssGradient extends LinearGradient {
  const CssGradient(this.angle, this.first, this.last) : super(colors: const []);
  final double angle;
  final Color first, last;

  @override
  Shader createShader(Rect rect, {TextDirection? textDirection}) {
    final a = angle * math.pi / 180, x = math.sin(a), y = -math.cos(a);
    final reach = (rect.width * x.abs() + rect.height * y.abs()) / 2;
    return ui.Gradient.linear(rect.center - Offset(x, y) * reach, rect.center + Offset(x, y) * reach, [first, last]);
  }

  @override
  CssGradient scale(double factor) => this;
  @override
  CssGradient withOpacity(double opacity) => this;

  @override
  bool operator ==(Object other) =>
      other is CssGradient && other.angle == angle && other.first == first && other.last == last;
  @override
  int get hashCode => Object.hash(angle, first, last);
}

/// Space above and below that merges with the neighbour's inside [Blocks].
class Margin extends StatelessWidget {
  const Margin({this.top = 0, this.bottom = 0, required this.child, super.key});
  final double top, bottom;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(padding: EdgeInsets.only(top: top, bottom: bottom), child: child);
}

extension Margins on Widget {
  Widget get mt => Margin(top: 14, child: this);
  Widget get mb => Margin(bottom: 14, child: this);
  Widget get mtb => Margin(top: 14, bottom: 14, child: this);
  Widget get tiny => Margin(top: 4, child: this);

  /// Space around an inline control. It does not merge.
  Widget pad({double top = 0, double bottom = 0, double left = 0, double right = 0}) =>
      Padding(padding: EdgeInsets.only(top: top, bottom: bottom, left: left, right: right), child: this);

  /// Keeps its own width inside a full width column.
  Widget get inline => Align(alignment: Alignment.centerLeft, heightFactor: 1, child: this);
  Widget get centered => Align(heightFactor: 1, child: this);
}

/// Blocks below each other, full width, with merging margins.
class Blocks extends StatelessWidget {
  const Blocks(this.children, {super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final out = <Widget>[];
    var gap = 0.0;
    for (final child in children) {
      final m = child is Margin ? child : null, space = math.max(gap, m?.top ?? 0);
      if (space > 0) out.add(SizedBox(height: space));
      out.add(m?.child ?? child);
      gap = m?.bottom ?? 0;
    }
    if (gap > 0) out.add(SizedBox(height: gap));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
  }
}

/// A column with equal gaps. Margins inside add to the gap.
class Stacked extends StatelessWidget {
  const Stacked(this.children, {this.gap = 12, this.align = CrossAxisAlignment.stretch, super.key});
  final List<Widget> children;
  final double gap;
  final CrossAxisAlignment align;

  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: align, spacing: gap, children: children);
}

/// Two things at opposite ends. The first gives way.
class Line extends StatelessWidget {
  const Line(this.start, this.end, {this.gap = 12, super.key});
  final Widget start, end;
  final double gap;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    spacing: gap,
    children: [Flexible(child: start), end],
  );
}

/// Equal columns.
class Columns extends StatelessWidget {
  const Columns(this.children, {this.gap, super.key});
  final List<Widget> children;
  final double? gap;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: gap ?? 10,
      children: [for (final c in children) Expanded(child: c)],
    ),
  );
}

/// The page area without system bars and keyboard. Sizes and rules follow it, as in the original.
class Screen extends InheritedWidget {
  const Screen({required this.size, required super.child, super.key});
  final Size size;

  static Size of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<Screen>()!.size;

  @override
  bool updateShouldNotify(Screen old) => old.size != size;
}

extension Media on BuildContext {
  double get vw => Screen.of(this).width / 100;
  double get vh => Screen.of(this).height / 100;
  bool get wide => Screen.of(this).width >= 650;
  bool get narrow => Screen.of(this).width <= 365;
}

/// Colour of secondary text. Dark panels change it.
class Muted extends InheritedWidget {
  const Muted({required this.color, required super.child, super.key});
  final Color color;

  static Color of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Muted>()?.color ?? Ink.muted;

  @override
  bool updateShouldNotify(Muted old) => old.color != color;
}

/// Changes inherited text details for everything inside.
class Type extends StatelessWidget {
  const Type({this.size, this.weight, this.line, this.spacing, this.color, this.align, required this.child, super.key});
  final double? size, weight, line, spacing;
  final Color? color;
  final TextAlign? align;
  final Widget child;

  @override
  Widget build(BuildContext context) => DefaultTextStyle.merge(
    style: TextStyle(fontSize: size, height: line, letterSpacing: spacing, color: color,
        fontVariations: weight == null ? null : wght(weight!)),
    textAlign: align,
    child: child,
  );
}

class _Styled extends StatelessWidget {
  const _Styled(this.text, {this.size, this.weight, this.line, this.spacing, this.color, this.align, this.secondary = false, this.maxLines});
  final String text;
  final double? size, weight, line, spacing;
  final Color? color;
  final TextAlign? align;
  final bool secondary;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: align,
    maxLines: maxLines,
    softWrap: maxLines == null,
    style: TextStyle(
      fontSize: size,
      height: line,
      letterSpacing: spacing,
      color: color ?? (secondary ? Muted.of(context) : null),
      fontVariations: weight == null ? null : wght(weight!),
    ),
  );
}

class H1 extends StatelessWidget {
  const H1(this.text, {this.size, this.line = 1.22, super.key});
  final String text;
  final double? size;
  final double line;
  @override
  Widget build(BuildContext context) => Semantics(header: true, child: _Styled(text, //
      size: size ?? (context.narrow ? 25 : 28), weight: 700, line: line, spacing: -1.1));
}

class H2 extends StatelessWidget {
  const H2(this.text, {this.size = 20, super.key});
  final String text;
  final double size;
  @override
  Widget build(BuildContext context) =>
      Semantics(header: true, child: _Styled(text, size: size, weight: 700, line: 1.22, spacing: -.6));
}

class H3 extends StatelessWidget {
  const H3(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => _Styled(text, size: 17, weight: 700, line: 1.22, spacing: -.4);
}

class B extends StatelessWidget {
  const B(this.text, {this.size = 15, this.spacing = -.2, this.weight = 700, this.maxLines, super.key});
  final String text;
  final double size, spacing, weight;
  final int? maxLines;
  @override
  Widget build(BuildContext context) =>
      _Styled(text, size: size, weight: weight, line: 1.22, spacing: spacing, maxLines: maxLines);
}

class P extends StatelessWidget {
  const P(this.text, {this.color, this.align, this.size = 14, super.key});
  final String text;
  final Color? color;
  final TextAlign? align;
  final double size;
  @override
  Widget build(BuildContext context) =>
      _Styled(text, size: size, line: 1.5, color: color, secondary: true, align: align);
}

class Small extends StatelessWidget {
  const Small(this.text, {this.size = 12.5, this.weight, this.color, this.align, this.line = 1.45, this.maxLines, super.key});
  final String text;
  final double size, line;
  final double? weight;
  final Color? color;
  final TextAlign? align;
  final int? maxLines;
  @override
  Widget build(BuildContext context) => _Styled(text, size: size, line: line, spacing: 0, weight: weight, //
      color: color, secondary: true, align: align, maxLines: maxLines);
}

class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {this.size = 11, this.spacing = 1.35, this.color = Ink.teal, super.key});
  final String text;
  final double size, spacing;
  final Color color;
  @override
  Widget build(BuildContext context) =>
      _Styled(text.toUpperCase(), size: size, spacing: spacing, weight: 800, color: color);
}
