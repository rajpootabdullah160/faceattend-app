import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' show InputBorder, InputDecoration, Material, MaterialType, TextField;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Text;

import '../app/app.dart';
import 'widgets.dart';

class FormScope extends InheritedNotifier<FormModel> {
  const FormScope({required FormModel form, required super.child, super.key}) : super(notifier: form);
  static FormModel of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FormScope>()!.notifier!;
  static FormModel read(BuildContext context) => context.getInheritedWidgetOfExactType<FormScope>()!.notifier!;
}

mixin _Registered<T extends StatefulWidget> on State<T> {
  late final FormModel form;
  late final Field field;

  Field create();

  @override
  void initState() {
    super.initState();
    form = FormScope.read(context);
    field = create();
    form.add(field);
    field.focus.addListener(_redraw);
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    form.remove(field);
    // The form may still read the text in this frame.
    scheduleMicrotask(field.dispose);
    super.dispose();
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text, this.child);
  final String text;
  final Widget child;

  @override
  Widget build(BuildContext context) => text.isEmpty
      ? child
      : Stacked(gap: 7, [Text(text, style: css(size: 13, weight: 650)), child]);
}

BoxDecoration _frame(bool focused, {Color back = Ink.white}) => BoxDecoration(
  color: back,
  border: Border.all(width: hair(1), color: focused ? const Color(0xff41a898) : const Color(0xffd2dfde)),
  borderRadius: BorderRadius.circular(13),
  boxShadow: focused ? const [BoxShadow(color: Color(0x1600806b), spreadRadius: 3)] : null,
);

final _inputStyle = css(size: 16, weight: 450, line: 1.4);
const _hint = Color(0xff819396);

/// A labelled text box. Dates and times open the phone's pickers.
class Input extends StatefulWidget {
  Input(this.label, this.name, {this.value = '', this.hint = '', this.kind = 'text', this.required = false, //
      this.minLength = 0, this.maxLength, this.min, this.max, this.rows = 1, this.back = Ink.white, this.onChanged,
      this.disabled = false, Key? key}) : super(key: key ?? ValueKey<String>(name));
  Input.password(this.label, this.name, {bool fresh = false, this.back = Ink.white, Key? key})
    : value = '', hint = fresh ? 'At least 10 characters' : 'Enter password', kind = 'password', required = true, //
      minLength = fresh ? 10 : 0, maxLength = 128, min = null, max = null, rows = 1, onChanged = null, disabled = false, super(key: key ?? ValueKey<String>(name));

  final String label, name, value, hint, kind;
  final bool required;
  final int minLength, rows;
  final int? maxLength;

  /// Limits: numbers for number fields, days for date fields.
  final Object? min, max;
  final Color back;
  final ValueChanged<String>? onChanged;

  final bool disabled;

  @override
  State<Input> createState() => _InputState();
}

class _InputState extends State<Input> with _Registered {
  bool _revealed = false;
  bool get _secret => widget.kind == 'password' || widget.kind == 'pin';
  bool get _picks => widget.kind == 'date' || widget.kind == 'time';

  @override
  Field create() => Field(widget.name, value: widget.value, required: widget.required, minLength: widget.minLength, //
      kind: widget.kind, min: widget.min is num ? widget.min! as num : null, max: widget.max is num ? widget.max! as num : null);

  Future<void> _pick() async {
    if (field.disabled) return;
    field.focus.requestFocus();
    final app = context.app, value = field.text.text;
    final picked = widget.kind == 'date'
        ? await app.device.pickDate(value, min: widget.min as String?, max: widget.max as String?)
        : await app.device.pickTime(value);
    if (picked == null || !mounted || picked == value) return;
    field.text.text = picked;
    form.changed();
    widget.onChanged?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    final model = FormScope.of(context), app = context.app;
    field.disabled = widget.disabled;
    if (model.sending) _revealed = false;
    final focused = field.focus.hasFocus, eye = _secret && widget.kind == 'password' && !app.inKiosk;
    final Widget box;
    if (_picks) {
      box = Semantics(
        button: true,
        label: widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _pick,
          child: Focus(
            focusNode: field.focus,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
              alignment: Alignment.centerLeft,
              decoration: _frame(focused, back: widget.back),
              child: ListenableBuilder(
                listenable: field.text,
                builder: (context, _) => Text(
                  widget.kind == 'date'
                      ? displayDate(field.text.text, app.device.datePattern)
                      : displayTime(field.text.text, app.device.timePattern),
                  style: _inputStyle,
                ),
              ),
            ),
          ),
        ),
      );
    } else {
      box = Container(
        constraints: BoxConstraints(
            minHeight: widget.rows > 1 ? math.max(96, widget.rows * 22.4 + 22 + 2 * hair(1)) : 48),
        alignment: widget.rows > 1 ? Alignment.topLeft : Alignment.centerLeft,
        decoration: _frame(focused, back: widget.back),
        child: Material(
          type: MaterialType.transparency,
          child: TextField(
            controller: field.text,
            focusNode: field.focus,
            enabled: !field.disabled,
            obscureText: _secret && !_revealed,
            obscuringCharacter: '•',
            autocorrect: false,
            enableSuggestions: !_secret,
            minLines: widget.rows > 1 ? widget.rows : null,
            maxLines: widget.rows > 1 ? null : 1,
            keyboardType: switch (widget.kind) {
              'number' || 'pin' => TextInputType.number,
              'url' => TextInputType.url,
              'password' => TextInputType.visiblePassword,
              _ => widget.rows > 1 ? TextInputType.multiline : TextInputType.text,
            },
            textInputAction: widget.rows > 1 ? TextInputAction.newline : TextInputAction.go,
            inputFormatters: [
              if (widget.maxLength != null) LengthLimitingTextInputFormatter(widget.maxLength),
            ],
            cursorColor: Ink.text,
            cursorWidth: 1.5,
            style: _inputStyle,
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.fromLTRB(12, 11, eye ? 47 : 12, 11),
              hintText: widget.hint,
              hintStyle: _inputStyle.copyWith(color: _hint),
              hintMaxLines: widget.rows > 1 ? widget.rows : 1,
            ),
            onChanged: (v) {
              if (identical(model.invalid, field)) {
                model
                  ..invalid = null
                  ..changed();
              }
              widget.onChanged?.call(v);
            },
            onSubmitted: widget.rows > 1 ? null : (_) => app.submit(model),
          ),
        ),
      );
    }
    final control = Bubble(
      message: identical(model.invalid, field) ? field.problem : null,
      child: KeyedSubtree(key: field.key, child: box),
    );
    return _Label(
      widget.label,
      eye
          ? Stack(alignment: Alignment.centerRight, children: [
              control,
              Positioned(
                right: 2,
                bottom: 2,
                child: Press(
                  onTap: () => setState(() => _revealed = !_revealed),
                  label: _revealed ? 'Hide password' : 'Show password',
                  child: SizedBox.square(
                    dimension: 44,
                    child: Center(child: Ico(_revealed ? 'eye-off' : 'eye', size: 18, color: const Color(0xff49716c))),
                  ),
                ),
              ),
            ])
          : control,
    );
  }
}

/// Text in the style of a date pattern such as MM/dd/yyyy.
String displayDate(String value, String pattern) {
  if (value.isEmpty) return '';
  final parts = {'y': value.substring(0, 4), 'M': value.substring(5, 7), 'd': value.substring(8, 10)};
  return pattern.replaceAllMapped(RegExp('y+|M+|d+'), (m) => parts[m[0]![0]]!);
}

String displayTime(String value, String pattern) {
  if (value.isEmpty) return '';
  final hour = int.parse(value.substring(0, 2)), twelve = hour % 12 == 0 ? 12 : hour % 12;
  // Chrome puts a narrow space before the day period.
  return pattern.replaceAll(' ', '\u202f').replaceAllMapped(RegExp('H+|h+|m+|a+|B+|b+'), (m) => switch (m[0]![0]) {
    'H' => pad(hour),
    'h' => pad(twelve),
    'm' => value.substring(3, 5),
    _ => hour < 12 ? 'AM' : 'PM',
  });
}

/// A list of choices, opened as the phone's own list.
class Select extends StatefulWidget {
  Select(this.label, this.name, this.choices, {this.value = '', this.size = 16, this.weight = 450, //
      this.color = Ink.text, this.back = Ink.white, this.onChanged, Key? key}) : super(key: key ?? ValueKey<String>(name));
  final String label, name;
  final Map<String, String> choices;
  final String value;
  final double size, weight;
  final Color color, back;
  final ValueChanged<String>? onChanged;

  @override
  State<Select> createState() => _SelectState();
}

class _SelectState extends State<Select> with _Registered {
  @override
  Field create() => Field(widget.name, kind: 'select',
      value: widget.choices.containsKey(widget.value) ? widget.value : widget.choices.keys.firstOrNull ?? '');

  Future<void> _open() async {
    field.focus.requestFocus();
    final keys = widget.choices.keys.toList(), before = keys.indexOf(field.text.text);
    final i = await context.app.device.pickOne(widget.choices.values.toList(), before);
    if (i == null || !mounted || i == before) return;
    form.set(widget.name, keys[i]);
    widget.onChanged?.call(keys[i]);
  }

  @override
  Widget build(BuildContext context) {
    FormScope.of(context);
    return _Label(
      widget.label,
      Semantics(
        button: true,
        label: widget.label.isEmpty ? 'Class' : widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _open,
          child: Focus(
            focusNode: field.focus,
            child: Container(
              key: field.key,
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.only(left: 16, right: 4, top: 11, bottom: 11),
              decoration: _frame(field.focus.hasFocus, back: widget.back),
              child: Row(children: [
                Expanded(
                  child: Text(widget.choices[field.text.text] ?? '', maxLines: 1, overflow: TextOverflow.clip, softWrap: false,
                      style: css(size: widget.size, weight: widget.weight, line: 1.4, color: widget.color)),
                ),
                CustomPaint(size: const Size(9, 5), painter: _Arrow(widget.color)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Arrow extends CustomPainter {
  const _Arrow(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
      Path()
        ..moveTo(.5, .5)
        ..lineTo(size.width / 2, size.height - .5)
        ..lineTo(size.width - .5, .5),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1);
  @override
  bool shouldRepaint(_Arrow old) => old.color != color;
}

/// A box to tick, with its text.
class Tick extends StatefulWidget {
  Tick(this.text, this.name, {this.on = false, this.required = false, this.onChanged, Key? key}) : super(key: key ?? ValueKey<String>(name));
  final String text, name;
  final bool on, required;
  final ValueChanged<bool>? onChanged;

  @override
  State<Tick> createState() => _TickState();
}

class _TickState extends State<Tick> with _Registered {
  @override
  Field create() => Field(widget.name, checked: widget.on, required: widget.required);

  void _toggle() {
    field.checked = !field.checked!;
    if (identical(form.invalid, field)) form.invalid = null;
    form.changed();
    widget.onChanged?.call(field.checked!);
  }

  @override
  Widget build(BuildContext context) {
    final model = FormScope.of(context);
    return MergeSemantics(
      child: Semantics(
        checked: field.checked,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [
              Bubble(
                message: identical(model.invalid, field) ? field.problem : null,
                child: Focus(
                  focusNode: field.focus,
                  child: KeyedSubtree(key: field.key, child: CheckBox(field.checked!).pad(top: 1)),
                ),
              ),
              Flexible(child: Text(widget.text, style: css(size: 14, weight: 500))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The square itself, as Chrome draws it.
class CheckBox extends StatelessWidget {
  const CheckBox(this.on, {this.size = 20, super.key});
  final bool on;
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _Check(on));
}

class _Check extends CustomPainter {
  const _Check(this.on);
  final bool on;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 13, box = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(2 * s));
    if (!on) {
      canvas.drawRRect(box, Paint()..color = Ink.white);
      canvas.drawRRect(box.deflate(s / 2), Paint()
        ..color = const Color(0xff767676)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s);
      return;
    }
    canvas.drawRRect(box, Paint()..color = Ink.teal);
    canvas.drawPath(
        Path()
          ..moveTo(size.width * .20, size.height * .52)
          ..lineTo(size.width * .42, size.height * .73)
          ..lineTo(size.width * .80, size.height * .27),
        Paint()
          ..color = Ink.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * .14);
  }

  @override
  bool shouldRepaint(_Check old) => old.on != on;
}

/// The message Chrome shows under a field that is not ready.
class Bubble extends StatefulWidget {
  const Bubble({required this.message, required this.child, super.key});
  final String? message;
  final Widget child;

  @override
  State<Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<Bubble> {
  final _portal = OverlayPortalController(), _link = LayerLink();
  Timer? _timer;

  @override
  void didUpdateWidget(Bubble old) {
    super.didUpdateWidget(old);
    if (widget.message == old.message) return;
    _timer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.message == null ? _portal.hide() : _portal.show();
    });
    if (widget.message != null) {
      _timer = Timer(const Duration(seconds: 5), () {
        if (mounted) _portal.hide();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CompositedTransformTarget(
    link: _link,
    child: OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) => Positioned(
        left: 0,
        top: 0,
        child: IgnorePointer(
          child: CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.bottomCenter,
            followerAnchor: Alignment.topCenter,
            child: CustomPaint(
              painter: const _BubblePainter(),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 300),
                padding: const EdgeInsets.fromLTRB(8, 17, 9, 9),
                child: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                  Container(
                    width: 23,
                    height: 23,
                    color: const Color(0xfff06a0f),
                    alignment: Alignment.center,
                    child: const Text('!', style: TextStyle(fontSize: 17, height: 1, fontWeight: FontWeight.w900, //
                        color: Ink.white, decoration: TextDecoration.none, fontFamily: 'sans-serif')),
                  ),
                  Flexible(
                    child: Text(widget.message ?? '', style: const TextStyle(fontSize: 14, height: 1.3, //
                        color: Color(0xff000000), decoration: TextDecoration.none, fontFamily: 'sans-serif',
                        fontWeight: FontWeight.w400)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
      child: widget.child,
    ),
  );
}

class _BubblePainter extends CustomPainter {
  const _BubblePainter();
  @override
  void paint(Canvas canvas, Size size) {
    const tip = 18.0;
    final path = Path()
      ..addRRect(RRect.fromLTRBR(0, 8, size.width, size.height, const Radius.circular(3)));
    final shape = Path.combine(PathOperation.union, path, Path()
      ..moveTo(tip - 8, 9)
      ..lineTo(tip, 0)
      ..lineTo(tip + 8, 9)
      ..close());
    canvas.drawShadow(shape, const Color(0xff000000), 3, false);
    canvas.drawPath(shape, Paint()..color = Ink.white);
    canvas.drawPath(shape, Paint()
      ..color = const Color(0xffb0b0b0)
      ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_BubblePainter old) => false;
}

/// Error text and the button that sends the form.
class Submit extends StatelessWidget {
  const Submit(this.label, {this.icon, this.danger = false, super.key});
  final String label;
  final String? icon;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final form = FormScope.of(context), app = context.app;
    return Press(
      inGate: true,
      onTap: form.sending ? null : () => unawaited(app.submit(form)),
      child: Btn(label, null, icon: icon, full: true, look: danger ? Look.danger : Look.primary, iconSize: 18)
          .face(context, trailing: form.sending ? const Spinner() : null),
    );
  }
}

/// Shows the last problem of the form.
class ErrorText extends StatefulWidget {
  const ErrorText({super.key});
  @override
  State<ErrorText> createState() => _ErrorTextState();
}

class _ErrorTextState extends State<ErrorText> {
  Object? _seen;
  @override
  Widget build(BuildContext context) {
    final form = FormScope.of(context);
    if (form.errorSerial != _seen) {
      _seen = form.errorSerial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd));
        }
      });
    }
    return Semantics(liveRegion: true, child: Text(form.error, style: css(size: 13, weight: 600, color: Ink.red)));
  }
}

/// Lays out a form: controls 16 px apart, then the error if there is one.
class FormBody extends StatelessWidget {
  const FormBody(this.children, {this.gap = 16, super.key});
  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final failed = FormScope.of(context).error.isNotEmpty;
    return Stacked(gap: gap, [
      for (final c in children) ...[if (c is Submit && failed) const ErrorText(), c],
    ]);
  }
}

class Spinner extends StatefulWidget {
  const Spinner({super.key});
  @override
  State<Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<Spinner> with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(vsync: this, duration: const Duration(milliseconds: 750))..repeat();

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 7),
    child: RotationTransition(
      turns: _turn,
      child: CustomPaint(size: const Size.square(13), painter: _Arc(DefaultTextStyle.of(context).style.color!)),
    ),
  );
}

class _Arc extends CustomPainter {
  const _Arc(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawArc((Offset.zero & size).deflate(1), .785, 4.712, false, Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2);
  @override
  bool shouldRepaint(_Arc old) => old.color != color;
}

/// Filters the page as the user types.
class SearchBox extends StatefulWidget {
  const SearchBox(this.hint, {this.value = '', required this.onChanged, super.key});
  final String hint, value;
  final ValueChanged<String> onChanged;

  @override
  State<SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<SearchBox> {
  late final _text = TextEditingController(text: widget.value);
  late final _focus = FocusNode()..addListener(() => setState(() {}));

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = css(size: 14, weight: 450, line: 1.4);
    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      padding: const EdgeInsets.symmetric(horizontal: 13),
      decoration: _frame(_focus.hasFocus),
      child: Row(spacing: 9, children: [
        const Ico('search', size: 19, color: Color(0xff778b8e)),
        Expanded(
          child: Material(
            type: MaterialType.transparency,
            child: TextField(
              controller: _text,
              focusNode: _focus,
              style: style,
              cursorColor: Ink.text,
              cursorWidth: 1.5,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
                hintText: widget.hint,
                hintMaxLines: 1,
                hintStyle: style.copyWith(color: _hint),
              ),
              onChanged: widget.onChanged,
            ),
          ),
        ),
      ]),
    );
  }
}
