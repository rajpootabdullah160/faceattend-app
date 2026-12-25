import 'dart:async';

import 'package:flutter/widgets.dart' hide Text;

import '../app/app.dart';
import 'forms.dart';
import 'widgets.dart';

extension Sheets on App {
  /// Opens a sheet without a form.
  void panel(String title, List<Widget> Function() body) => openSheet(Sheet(title, (_) => Blocks(body())));

  /// Opens a sheet whose controls are sent together.
  void dialog(String title, List<Widget> Function(FormModel f) body, FutureOr<void> Function(Map<String, String> f) send) =>
      openSheet(Sheet(title, (f) => ListenableBuilder(listenable: f, builder: (_, _) => FormBody(body(f))), (f) async => send(f)));

  void ask(String title, String message, String label, FutureOr<void> Function() run, {bool risk = false}) => dialog(
    title,
    (_) => [P(message), Submit(label, icon: risk ? 'trash-2' : 'check', danger: risk)],
    (_) async {
      await run();
      closeSheet();
    },
  );

  Future<void> showDraftReview() async {
    final review = await draftReview();
    if (review == null) return;
    panel('Review saved changes', () => [
      Info(review.reason, icon: 'circle-alert', tone: Tone.amber),
      ListBox([for (final line in review.lines.take(15)) ListItem([Text(line)])]),
      P('${review.lines.length} saved changes. Using this phone will replace the affected campus records. '
          'Keeping campus will discard the unsent changes.'),
      Btn('Use edits on this phone', () => ask('Apply saved edits?',
              'Use this phone’s versions of the listed records. Time limits still apply.', 'Apply edits',
              () => pushDraft(override: true, expected: review.expected)),
          icon: 'file-up', full: true).pad(top: 14),
      Btn('Keep campus records', () => ask('Discard unsent edits?',
              'The campus copy will replace all unsent changes on this phone.', 'Discard edits',
              () => pushDraft(discard: true, expected: review.expected), risk: true),
          icon: 'refresh-cw', look: Look.secondary, full: true).pad(top: 14),
    ]);
  }

  void changePasswordSheet() => dialog('Change password', (_) => [
    Input.password('Current password', 'current'),
    ...newPassword,
    const Submit('Update password', icon: 'check'),
  ], changePassword);
}

List<Widget> get newPassword => [
  Input.password('New password', 'password', fresh: true),
  Input.password('Confirm new password', 'again', fresh: true),
];

/// Present, absent and rate of a student or class. The second part sits below the first.
List<Widget> statGrid(Tally t) => [
  Columns([
    for (final (i, (value, label)) in [
      (rateLabel(t.rate), 'Attendance'),
      ('${t.here} / ${t.total}', 'Attended'),
      ('${t.absent}', 'Absent'),
    ].indexed)
      Builder(builder: (context) => Container(
        decoration: i == 0 ? null : BoxDecoration(border: Border(left: edge(Ink.line))),
        child: Column(children: [
          B(value, size: context.narrow ? 18 : 21, spacing: -.65),
          Small(label, size: 11.5, align: TextAlign.center).pad(top: 4),
        ]),
      )),
  ]),
  t.unmarked > 0 ? Small(' · ${t.unmarked} unmarked', align: TextAlign.center) : const SizedBox(),
];

/// Text with links to a session that is still open.
class LiveSession extends StatelessWidget {
  const LiveSession(this.session, {super.key});
  final Session session;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return ListBox([
      ActionRow(app.db.courses[session.cid]!.name,
          '${shortDay(session.date)} · ${timeText(session.start)} · ${app.db.counts(session).unmarked} unmarked',
          'clipboard-check', () => app.showSession(session.id), tone: Tone.amber),
    ]);
  }
}

/// Moves between records. Campus enrolment is refreshed first where the original does so.
extension Routes on App {
  Future<void> _faces() async {
    if (!online || me!.admin) return;
    try {
      await refreshFaces();
    } catch (_) {}
  }

  void showSession(String id) => go(Place('session', id: id));

  Future<void> showCourse(String id) async {
    await _faces();
    go(Place('course', id: id));
  }

  Future<void> showStudent(String id, [String? cid]) async {
    await _faces();
    go(Place('student', id: id, cid: cid));
  }

  Future<void> beforeSession() => _faces();
  void tab(String name) => go(Place(name), reset: true);
}
