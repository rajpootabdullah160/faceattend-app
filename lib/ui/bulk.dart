import 'dart:async';

import 'package:flutter/widgets.dart' hide Text;

import '../app/app.dart';
import 'forms.dart';
import 'sheets.dart';
import 'widgets.dart';

const _red = Color(0xffb13943);

String counted(int n, String one) => '$n $one${n == 1 ? '' : 's'}';

/// Ticks or clears a whole list of checkboxes and shows how many are on.
class SelectAll extends StatelessWidget {
  const SelectAll(this.form, this.names, {required this.on, super.key});
  final FormModel form;
  final List<String> names;

  /// Whether a checkbox starts ticked. Used until it is on screen.
  final bool Function(int i) on;

  void _set(bool value) {
    for (final n in names) {
      form[n]?.checked = value;
    }
    form.changed();
  }

  @override
  Widget build(BuildContext context) {
    final n = [for (final (i, name) in names.indexed) if (form[name]?.checked ?? on(i)) name].length;
    return Stacked(gap: 8, [
      if (names.isNotEmpty)
        Columns([
          Btn.small('Select all', () => _set(true), icon: 'check-check', look: Look.secondary, full: true),
          Btn.small('Clear all', () => _set(false), icon: 'x', look: Look.secondary, full: true),
        ]),
      Small('$n selected'),
    ]);
  }
}

/// Two buttons under a list: choose some of it, or take all of it.
class BulkButtons extends StatelessWidget {
  const BulkButtons(this.count, {required this.verb, required this.select, required this.all, super.key});
  final int count;
  final String verb;
  final Run select, all;

  @override
  Widget build(BuildContext context) => count == 0
      ? const SizedBox()
      : Columns([
          Btn.small('Select', select, icon: 'list-checks', look: Look.secondary, full: true),
          Btn.text('$verb all ($count)', all, icon: 'trash-2', color: _red, full: true),
        ]).mt;
}

extension BulkSheets on App {
  /// Lists [items] with checkboxes, then hands over the chosen ones.
  void choose<T>(String title, List<(String, T)> items, String action, void Function(List<T> chosen) next) =>
      dialog(title, (f) => [
        SelectAll(f, [for (var i = 0; i < items.length; i++) 'x$i'], on: (_) => false),
        CardBox(child: Stacked([for (final (i, x) in items.indexed) Tick(x.$1, 'x$i')])),
        Submit(action, icon: 'trash-2', danger: true),
      ], (f) {
        final chosen = [for (final (i, x) in items.indexed) if (f['x$i'] != null) x.$2];
        if (chosen.isEmpty) throw const AppError('Select at least one.');
        next(chosen);
      });

  /// Asks before something that cannot be undone. The word has to be typed.
  void askDelete(String title, List<Widget> message, String action, Future<void> Function() run) => dialog(title, (_) => [
    ...message,
    Input('Type DELETE to confirm', 'confirm', hint: 'DELETE', required: true, maxLength: 10),
    Submit(action, icon: 'trash-2', danger: true),
  ], (f) async {
    if (f['confirm']!.trim().toUpperCase() != 'DELETE') throw const AppError('Type DELETE to confirm.');
    await run();
  });
}
