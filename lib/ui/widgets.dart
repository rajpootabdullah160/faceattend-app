import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Text;

import '../app/app.dart';
import 'css.dart';
import 'icons.dart';
import 'lucide.dart';

export 'css.dart';
export 'icons.dart' show Ico;

typedef Run = FutureOr<void> Function();

/// Gives screens the running app and redraws them when it changes.
class AppScope extends InheritedNotifier<App> {
  const AppScope({required App app, required super.child, super.key}) : super(notifier: app);
  static App of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

extension AppOf on BuildContext {
  App get app => AppScope.of(this);
}

/// Anything that can be tapped. It dims and shrinks a little while pressed.
class Press extends StatefulWidget {
  const Press({required this.onTap, required this.child, this.label, this.selected, this.inGate = false, //
      this.faded = true, super.key});
  final Run? onTap;
  final Widget child;
  final String? label;
  final bool? selected;

  /// Allowed while student mode has locked the app.
  final bool inGate;

  /// Half transparent when disabled.
  final bool faded;

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false, _ring = false;

  void _tap() {
    final run = widget.onTap;
    if (run != null) unawaited(context.app.act(run, inGate: widget.inGate));
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    Widget child = Type(weight: 650, child: widget.child);
    if (_down && enabled) {
      child = Transform.scale(
        scale: .987,
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix([.94, 0, 0, 0, 0, 0, .94, 0, 0, 0, 0, 0, .94, 0, 0, 0, 0, 0, 1, 0]),
          child: child,
        ),
      );
    }
    if (!enabled && widget.faded) child = Opacity(opacity: .5, child: child);
    if (_ring) {
      child = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
            border: Border.all(color: const Color(0xff39ba93), width: 3, strokeAlign: BorderSide.strokeAlignOutside)),
        child: child,
      );
    }
    return Semantics(
      button: true,
      enabled: enabled,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: widget.label != null,
      onTap: enabled ? _tap : null,
      child: FocusableActionDetector(
        enabled: enabled,
        onShowFocusHighlight: (on) => setState(() => _ring = on),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _tap())},
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: (_) => setState(() => _down = true),
          onTapUp: (_) => setState(() => _down = false),
          onTapCancel: () => setState(() => _down = false),
          onTap: enabled ? _tap : null,
          child: child,
        ),
      ),
    );
  }
}

enum Look {
  primary(Ink.teal, Ink.white),
  secondary(Ink.white, Ink.teal, Color(0xffd6e4e1)),
  pale(Ink.soft, Color(0xff006557)),
  mint(Color(0xffa5f5d6), Color(0xff06483d)),
  danger(Color(0xffb73444), Ink.white);

  const Look(this.back, this.text, [this.border]);
  final Color back, text;
  final Color? border;
}

/// The original's btn, sbtn and text buttons.
class Btn extends StatelessWidget {
  const Btn(this.label, this.onTap, {this.icon, this.look = Look.primary, this.full = false, this.inGate = false, //
      this.minHeight, this.padding, this.iconSize = 19, super.key}) : _kind = 0, color = null, fontSize = null;
  const Btn.small(this.label, this.onTap, {this.icon, this.look = Look.primary, this.full = false, this.inGate = false, //
      this.minHeight, this.padding, this.fontSize, super.key}) : _kind = 1, iconSize = 19, color = null;
  const Btn.text(this.label, this.onTap, {this.icon, this.color = Ink.teal, this.full = false, this.inGate = false, //
      this.iconSize = 16, super.key}) : _kind = 2, look = Look.primary, minHeight = null, padding = null, fontSize = null;

  final String label;
  final Run? onTap;
  final String? icon;
  final Look look;
  final bool full, inGate;
  final double iconSize;
  final Color? color;
  final double? minHeight, fontSize;
  final EdgeInsets? padding;
  final int _kind;

  @override
  Widget build(BuildContext context) => Press(onTap: onTap, inGate: inGate, child: face(context));

  Widget face(BuildContext context, {Widget? trailing}) {
    final narrow = context.narrow, text = _kind == 2, small = _kind == 1;
    final content = Type(
      size: fontSize ?? (text ? 13.5 : small ? 13 : narrow ? 14 : 15),
      weight: 700,
      line: text ? 1.42 : 1.25,
      spacing: -.18,
      color: text ? color : look.text,
      align: TextAlign.center,
      child: Row(
        mainAxisSize: full ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: text ? 4 : 7,
        children: [
          if (icon != null) Ico(icon!, size: iconSize),
          Flexible(child: Text(label)),
          ?trailing,
        ],
      ),
    );
    if (text) return ConstrainedBox(constraints: const BoxConstraints(minHeight: 32), child: _middle(content));
    return Container(
      constraints: BoxConstraints(minHeight: minHeight ?? (small ? 38 : 49)),
      padding: padding ??
          (small
              ? EdgeInsets.symmetric(vertical: 8, horizontal: narrow ? 10 : 13)
              : narrow ? const EdgeInsets.all(11) : const EdgeInsets.symmetric(vertical: 12, horizontal: 15)),
      decoration: BoxDecoration(
        color: look.back,
        border: look.border == null ? null : Border.all(width: hair(1), color: look.border!),
        borderRadius: BorderRadius.circular(small ? 11 : 14),
      ),
      child: _middle(content),
    );
  }

  Widget _middle(Widget child) => Align(widthFactor: full ? null : 1, heightFactor: 1, child: child);
}

/// A square icon button.
class Circle extends StatelessWidget {
  const Circle(this.icon, this.onTap, this.label, {this.dot = false, this.dark = false, this.inGate = false, super.key});
  final String icon, label;
  final Run onTap;
  final bool dot, dark, inGate;

  @override
  Widget build(BuildContext context) {
    final size = !dark && Screen.of(context).width <= 360 && _inBar(context) ? 36.0 : 40.0;
    return Press(
      onTap: onTap,
      label: label,
      inGate: inGate,
      child: Stack(children: [
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: dark ? const Color(0xba082925) : Ink.white,
            border: Border.all(width: hair(1), color: dark ? const Color(0x44ffffff) : Ink.line),
            borderRadius: BorderRadius.circular(dark ? 20 : 13),
          ),
          child: Ico(icon, color: dark ? Ink.white : Ink.text),
        ),
        if (dot)
          Positioned(
            top: 7,
            right: 8,
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                  color: const Color(0xffef835f), shape: BoxShape.circle, border: Border.all(color: Ink.white, width: hair(2))),
            ),
          ),
      ]),
    );
  }

  static bool _inBar(BuildContext context) => context.findAncestorWidgetOfExactType<Bar>() != null;
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {this.big = false, this.size, super.key});
  final String name;
  final bool big;
  final double? size;

  @override
  Widget build(BuildContext context) => Container(
    width: size ?? (big ? 66 : 41),
    height: size ?? (big ? 66 : 41),
    alignment: Alignment.center,
    decoration: const BoxDecoration(color: Color(0xffd7f2e9), shape: BoxShape.circle),
    child: Text(initials(name),
        style: css(size: big ? 24 : 14, weight: 750, spacing: -.3, color: const Color(0xff095c51))),
  );
}

class Tile extends StatelessWidget {
  const Tile(this.icon, {this.tone = Tone.teal, this.width = 44, this.height, this.radius, super.key});
  const Tile.list(this.icon, {this.tone = Tone.teal, super.key}) : width = 37, height = 37, radius = 12;
  final String icon;
  final Tone tone;
  final double width;
  final double? height, radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height ?? width,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: tone.back, borderRadius: BorderRadius.circular(radius ?? 14)),
    child: Ico(icon, size: 21, color: tone.text),
  );
}

class Pill extends StatelessWidget {
  const Pill(this.label, {this.tone = Tone.teal, this.icon, super.key});
  final String label;
  final Tone tone;
  final String? icon;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 24),
    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 9),
    decoration: BoxDecoration(color: tone.back, borderRadius: BorderRadius.circular(100)),
    child: Align(
      widthFactor: 1,
      heightFactor: 1,
      child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
        if (icon != null) Ico(icon!, size: 13, color: tone.text),
        Flexible(child: Text(label, textAlign: TextAlign.center, //
            style: css(size: 11.5, weight: 700, spacing: 0, line: 1.2, color: tone.text))),
      ]),
    ),
  );
}

/// A white panel.
class CardBox extends StatelessWidget {
  const CardBox({required this.child, this.padding, this.radius = 19, super.key});
  final Widget child;
  final EdgeInsets? padding;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding ?? EdgeInsets.all(context.wide ? 19 : 16),
    decoration: BoxDecoration(
      color: Ink.white,
      border: Border.all(width: hair(1), color: Ink.line),
      borderRadius: BorderRadius.circular(radius),
      boxShadow: cardShadow,
    ),
    child: child,
  );
}

/// A white panel of rows with lines between them.
class ListBox extends StatelessWidget {
  const ListBox(this.children, {super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => children.isEmpty
      ? const SizedBox()
      : CardBox(
          padding: EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, child) in children.indexed)
                  i == 0
                      ? child
                      : Container(
                          decoration: BoxDecoration(border: Border(top: edge(Ink.divider))),
                          child: child,
                        ),
              ],
            ),
          ),
        );
}

const _itemPadding = EdgeInsets.all(15);

/// A row with an icon, two texts and a chevron.
class ActionRow extends StatelessWidget {
  const ActionRow(this.title, this.detail, this.icon, this.onTap, {this.tone = Tone.teal, this.end, super.key}) : leading = null, more = null;
  const ActionRow.custom(this.title, this.detail, this.onTap, {required this.leading, this.more, this.end, super.key})
    : icon = '', tone = Tone.teal;
  final String title, icon;
  final String? detail;
  final Run onTap;
  final Tone tone;
  final Widget? leading, more;

  /// Replaces the chevron.
  final List<Widget>? end;

  @override
  Widget build(BuildContext context) => Press(
    onTap: onTap,
    child: Container(
      padding: context.narrow ? const EdgeInsets.all(13) : _itemPadding,
      child: Row(spacing: 12, children: [
        leading ?? Tile.list(icon, tone: tone),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            B(title).pad(bottom: 3),
            if ((detail ?? '').isNotEmpty) Small(detail!, weight: 450),
            ?more,
          ]),
        ),
        ...end ?? const [Chevron(17)],
      ]),
    ),
  );
}

class Chevron extends StatelessWidget {
  const Chevron(this.size, {this.color = Ink.faded, super.key});
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) => Ico('chevron-right', size: size, color: color);
}

/// A row of plain text in a list.
class ListItem extends StatelessWidget {
  const ListItem(this.children, {super.key});
  ListItem.text(String text, {TextAlign? align, super.key}) : children = [P(text, align: align)];
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: _itemPadding,
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
  );
}

class Info extends StatelessWidget {
  const Info(this.message, {this.icon = 'info', this.tone = Tone.teal, super.key});
  final String message, icon;
  final Tone tone;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
    decoration: BoxDecoration(color: tone.back, borderRadius: BorderRadius.circular(14)),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [
      Ico(icon, size: 17, color: tone.text).pad(top: 1),
      Flexible(child: Type(size: 13, line: 1.5, color: tone.text, align: TextAlign.left, child: Text(message))),
    ]),
  );
}

class Empty extends StatelessWidget {
  const Empty(this.icon, this.title, this.message, {this.action, super.key});
  final String icon, title, message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => CardBox(
    padding: const EdgeInsets.symmetric(vertical: 25, horizontal: 19),
    child: Type(
      align: TextAlign.center,
      child: Stacked(gap: 9, align: CrossAxisAlignment.center, [
        Tile(icon, width: 54, radius: 18).pad(bottom: 4),
        H3(title),
        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 320), child: P(message)),
        if (action != null) action is Btn && (action! as Btn)._kind == 0 ? action!.pad(top: 8) : action!,
      ]),
    ),
  );
}

/// The top line of a main page.
class Bar extends StatelessWidget {
  const Bar(this.children, {super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 70,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      spacing: Screen.of(context).width <= 360 ? 4 : 12,
      children: children,
    ),
  );
}

/// The top line of a page with a way back.
class Head extends StatelessWidget {
  const Head(this.title, {this.end, super.key});
  final String title;
  final Widget? end;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 66),
    margin: const EdgeInsets.only(bottom: 6),
    child: Row(spacing: 9, children: [
      Circle('arrow-left', context.app.goBack, 'Back'),
      Expanded(child: H2(title, size: 19)),
      ?end,
    ]),
  );
}

/// A heading between parts of a page.
Widget section(String title, [Widget? end, double? size]) => Margin(
  top: 23,
  bottom: 12,
  child: ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 28),
    child: Builder(builder: (context) => Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      spacing: 12,
      children: [Flexible(child: H2(title, size: size ?? (context.narrow ? 17 : 18))), ?end],
    )),
  ),
);

class Header extends StatelessWidget {
  const Header(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(top: 9, bottom: 18), child: Blocks(children));
}

final _mark = svgPaths(lucide['scan-line']!.take(4))..addPath(svgPath('M7.5 12l3 3 6-6'), Offset.zero);

class Mark extends StatelessWidget {
  const Mark({this.back = const CssGradient(145, Color(0xff00a58b), Color(0xff006157)), this.color = Ink.white, super.key});
  Mark.flat(Color back, this.color, {super.key}) : back = CssGradient(0, back, back);
  final Gradient back;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 35,
    height: 35,
    alignment: Alignment.center,
    decoration: BoxDecoration(gradient: back, borderRadius: BorderRadius.circular(11)),
    foregroundDecoration: _Sheen(),
    child: CustomPaint(size: const Size.square(24), painter: StrokePainter(_mark, color, stroke: 2.35)),
  );
}

/// The one pixel highlight along the top of the logo.
class _Sheen extends Decoration {
  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _SheenPainter();
}

class _SheenPainter extends BoxPainter {
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final box = RRect.fromRectAndRadius(offset & configuration.size!, const Radius.circular(11));
    canvas.drawDRRect(box, box.shift(const Offset(0, 1)).intersect(box), Paint()..color = const Color(0x45ffffff));
  }
}

extension on RRect {
  /// The lower shape kept inside the upper one, so only the top edge remains.
  RRect intersect(RRect o) => RRect.fromLTRBAndCorners(left, top, right, math.min(bottom, o.bottom), //
      topLeft: tlRadius, topRight: trRadius, bottomLeft: blRadius, bottomRight: brRadius);
}

class Brand extends StatelessWidget {
  const Brand({this.mark = const Mark(), this.color, this.size, super.key});
  final Widget mark;
  final Color? color;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final tight = Screen.of(context).width <= 360 && context.findAncestorWidgetOfExactType<Bar>() != null;
    return Row(mainAxisSize: MainAxisSize.min, spacing: tight ? 6 : 9, children: [
      mark,
      Text('FaceAttend', style: css(size: size ?? (tight ? 18 : 21), weight: 800, spacing: -.9, color: color ?? Ink.text)),
    ]);
  }
}

/// Two or three equal choices.
class Segments extends StatelessWidget {
  const Segments(this.choices, this.selected, this.onPick, {this.minHeight = 36, this.size = 13, super.key});
  final Map<String, String> choices;
  final String selected;
  final FutureOr<void> Function(String) onPick;
  final double minHeight, size;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(color: const Color(0xffe5ecec), borderRadius: BorderRadius.circular(14)),
    child: IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 3, children: [
        for (final MapEntry(:key, :value) in choices.entries)
          Expanded(
            child: Press(
              onTap: () => onPick(key),
              selected: key == selected,
              child: Container(
                constraints: BoxConstraints(minHeight: minHeight),
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 3),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: key == selected ? Ink.white : null,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: key == selected ? [shadow(const Color(0x13193841), 1, 5)] : null,
                ),
                child: Text(value, textAlign: TextAlign.center,
                    style: css(size: size, weight: 650, color: key == selected ? Ink.teal : const Color(0xff52666b))),
              ),
            ),
          ),
      ]),
    ),
  );
}

/// Chips that scroll sideways.
class Options extends StatefulWidget {
  const Options(this.choices, this.selected, this.onPick, {this.reveal = false, super.key});
  final Map<String, String> choices;
  final String selected;
  final FutureOr<void> Function(String) onPick;

  /// Starts with the chosen chip in view.
  final bool reveal;

  @override
  State<Options> createState() => _OptionsState();
}

class _OptionsState extends State<Options> {
  final _scroll = ScrollController(), _active = GlobalKey(), _row = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.reveal) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final chip = _active.currentContext?.findRenderObject() as RenderBox?, row = _row.currentContext?.findRenderObject();
        if (chip == null || row == null || !_scroll.hasClients) return;
        final left = chip.localToGlobal(Offset.zero, ancestor: row).dx + (mounted && context.wide ? 27 : 18) - 190;
        _scroll.jumpTo(left.clamp(0, _scroll.position.maxScrollExtent));
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: _scroll,
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(key: _row, spacing: 7, children: [
      for (final MapEntry(:key, :value) in widget.choices.entries)
        Press(
          key: key == widget.selected ? _active : null,
          onTap: () => widget.onPick(key),
          selected: key == widget.selected,
          child: Container(
            constraints: const BoxConstraints(minHeight: 37),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 13),
            decoration: BoxDecoration(
              color: key == widget.selected ? const Color(0xff0b514d) : Ink.white,
              border: Border.all(width: hair(1), color: key == widget.selected ? const Color(0xff0b514d) : Ink.line),
              borderRadius: BorderRadius.circular(100),
            ),
            child: Center(widthFactor: 1, heightFactor: 1, child: Text(value, //
                style: css(size: 13, weight: 650, color: key == widget.selected ? Ink.white : Ink.text))),
          ),
        ),
    ]),
  );
}

/// The large green panel with rings.
class HeroBox extends StatelessWidget {
  const HeroBox(this.children, {super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      gradient: const CssGradient(120, Color(0xff0a4745), Color(0xff006558)),
      borderRadius: BorderRadius.circular(23),
      boxShadow: [shadow(const Color(0x18005349), 7, 16)],
    ),
    clipBehavior: Clip.antiAlias,
    child: CustomPaint(
      painter: const _Rings(),
      child: Padding(
        padding: EdgeInsets.all(context.narrow ? 16 : 20),
        child: Muted(color: const Color(0xffc0e3df), child: Type(color: Ink.white, child: Blocks(children))),
      ),
    ),
  );
}

class HeroEyebrow extends Eyebrow {
  const HeroEyebrow(super.text, {super.key}) : super(size: 10, color: const Color(0xffb8ece0));
}

class HeroStat extends StatelessWidget {
  const HeroStat(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Margin(top: 2, bottom: 2, child: Text(text, //
      style: TextStyle(fontSize: context.narrow ? 28 : 32, letterSpacing: -1.3, fontVariations: wght(750))));
}

class _Rings extends CustomPainter {
  const _Rings();
  @override
  void paint(Canvas canvas, Size size) {
    final box = Rect.fromLTWH(size.width + 126 - 335, -139, 335, 335), inner = Path()..addOval(box);
    for (final (spread, color) in const [(72.0, 0x09bcfff0), (48.0, 0x0bbcfff0), (24.0, 0x0cbcfff0)]) {
      final ring = Path.combine(PathOperation.difference, Path()..addOval(box.inflate(spread)), inner);
      canvas.drawPath(ring, Paint()..color = Color(color));
    }
    canvas.drawOval(box.deflate(.5), Paint()
      ..color = const Color(0x23a2fbde)
      ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_Rings old) => false;
}

/// Attendance as a circle.
class Ring extends StatelessWidget {
  const Ring(this.rate, {super.key});
  final num? rate;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 94,
    child: CustomPaint(
      painter: _RingPainter((rate ?? 0) * 2.576),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        B(rateLabel(rate == null ? null : roundHalfUp(rate!)), size: 20, spacing: -.9),
        const Small('Attendance', size: 10),
      ]),
    ),
  );
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.length);
  final double length;

  @override
  void paint(Canvas canvas, Size size) {
    const center = Offset(47, 47);
    canvas.drawCircle(center, 41, strokePaint(const Color(0x27ffffff), 7));
    if (length > 0) {
      canvas.drawArc(Rect.fromCircle(center: center, radius: 41), -math.pi / 2, math.min(length / 41, 2 * math.pi), false,
          strokePaint(const Color(0xffa4f7d8), 7));
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.length != length;
}

/// Shares of a whole, as coloured bars.
class Progress extends StatelessWidget {
  const Progress(this.parts, {super.key});
  final List<(double percent, Color color)> parts;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: Container(
      height: 8,
      color: const Color(0xffedf1f1),
      child: LayoutBuilder(builder: (context, box) => Row(children: [
        for (final (percent, color) in parts) Container(width: box.maxWidth * percent / 100, color: color),
      ])),
    ),
  );
}

/// Icon and small text in one line.
class IconText extends StatelessWidget {
  const IconText(this.icon, this.text, {this.size = 15, this.fontSize = 12.5, this.color, this.weight, super.key});
  final String icon, text;
  final double size, fontSize;
  final Color? color;
  final double? weight;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
    Ico(icon, size: size, color: color ?? Muted.of(context)),
    Flexible(child: Small(text, size: fontSize, color: color, weight: weight)),
  ]);
}

void hideKeyboard() {
  FocusManager.instance.primaryFocus?.unfocus();
  unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.hide'));
}
