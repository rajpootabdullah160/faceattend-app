import 'package:flutter/widgets.dart';

/// Keeps the state of one form control. Controls add themselves while on screen.
class Field {
  Field(this.name, {String value = '', this.checked, this.required = false, this.minLength = 0, this.kind = 'text',
      this.min, this.max})
      : text = TextEditingController(text: value);

  final String name;
  final TextEditingController text;
  final focus = FocusNode();
  final key = GlobalKey();

  /// Null for anything but a checkbox.
  bool? checked;
  bool required, disabled = false, obscured = false;
  int minLength;
  String kind;
  num? min, max;

  /// What Chrome shows when a form is not ready to be sent.
  String? get problem {
    if (disabled) return null;
    if (checked != null) return required && !checked! ? 'Please check this box if you want to proceed.' : null;
    final v = text.text;
    if (v.isEmpty) return required ? (kind == 'select' ? 'Please select an item in the list.' : 'Please fill out this field.') : null;
    if (kind == 'pin' && !RegExp(r'^[0-9]{6}$').hasMatch(v)) return 'Please match the requested format.';
    if (v.length < minLength) {
      return 'Please lengthen this text to $minLength characters or more (you are currently using '
          '${v.length} character${v.length == 1 ? '' : 's'}).';
    }
    if (kind == 'url' && !(Uri.tryParse(v)?.hasScheme ?? false)) return 'Please enter a URL.';
    if (kind == 'number') {
      final n = num.tryParse(v);
      if (n == null) return 'Please enter a number.';
      if (min != null && n < min!) return 'Value must be greater than or equal to $min.';
      if (max != null && n > max!) return 'Value must be less than or equal to $max.';
      if (n != n.roundToDouble()) {
        return 'Please enter a valid value. The two nearest valid values are ${n.floor()} and ${n.ceil()}.';
      }
    }
    return null;
  }

  void dispose() {
    text.dispose();
    focus.dispose();
  }
}

typedef Submit = Future<void> Function(Map<String, String> f);

/// The controls, error text and progress of one form.
class FormModel extends ChangeNotifier {
  FormModel([this.onSubmit]);
  Submit? onSubmit;

  final Map<String, Field> _fields = {};
  String error = '';
  bool sending = false;
  Field? invalid;
  Object? errorSerial;

  Field? operator [](String name) => _fields[name];
  String value(String name) => _fields[name]?.text.text ?? '';

  void add(Field f) => _fields[f.name] = f;

  void remove(Field f) {
    if (identical(_fields[f.name], f)) _fields.remove(f.name);
    if (identical(invalid, f)) invalid = null;
  }

  void set(String name, String value) {
    _fields[name]?.text.text = value;
    changed();
  }

  void check(String name, bool on) {
    _fields[name]?.checked = on;
    changed();
  }

  void changed() => notifyListeners();

  void fail(String message) {
    error = message;
    errorSerial = Object();
    changed();
  }

  /// The same entries a browser form would send: no disabled controls or clear checkboxes.
  Map<String, String> get values => {
    for (final f in _fields.values)
      if (!f.disabled && f.checked != false) f.name: f.checked == true ? 'on' : f.text.text,
  };

  /// Finds the first control on screen that is not ready.
  bool validate() {
    Offset place(Field f) => (f.key.currentContext?.findRenderObject() as RenderBox?)?.localToGlobal(Offset.zero) ?? Offset.zero;
    final bad = _fields.values.where((f) => f.problem != null).toList()
      ..sort((a, b) {
        final p = place(a), q = place(b);
        return p.dy != q.dy ? p.dy.compareTo(q.dy) : p.dx.compareTo(q.dx);
      });
    invalid = bad.firstOrNull;
    invalid?.focus.requestFocus();
    changed();
    return invalid == null;
  }
}
