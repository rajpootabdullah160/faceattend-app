import 'package:flutter/widgets.dart' hide Text;

import '../../app/app.dart';
import '../forms.dart';
import '../sheets.dart';
import '../widgets.dart';
import 'classes.dart';
import 'reports.dart';
import 'trial.dart';

Session _open(App app) => app.db.sessions[app.page.id]!;

List<Widget> sessionPage(BuildContext context) {
  final app = context.app, db = app.db, s = _open(app), c = db.courses[s.cid]!, edit = app.canEdit(s), admin = app.me!.admin;
  final t = db.counts(s), n = s.ids.isEmpty ? 1 : s.ids.length, small = Screen.of(context).width <= 370;
  app.shownEditable = edit;
  final shown = [
    for (final id in s.ids) ?db.people[id],
  ]..sort(byRoll);
  shown.retainWhere((p) =>
      (app.page.status == 'all' || db.state(s, p.id) == app.page.status) && looksLike(p, app.page.query));
  Widget half(String label, Run run, String icon) => Btn.small(label, run, icon: icon, look: Look.secondary, full: true, //
      minHeight: 44, padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6), fontSize: small ? 12 : null);
  Widget note(String text) => Small(text, size: small ? 12 : 12.5, line: 1.5);
  return [
    Head(admin ? 'Attendance record' : s.closed ? 'Session record' : 'Take attendance',
        end: Circle('ellipsis', app.sessionMenu, 'Session options')),
    Stacked(gap: 8, [
      Row(spacing: 8, children: [
        Pill(s.closed ? 'Finished' : 'In progress', tone: s.closed ? Tone.teal : Tone.amber),
        Flexible(child: Small('${shortDay(s.date)} · ${timeText(s.start)}')),
      ]),
      H2(c.title),
      if (s.topic.isNotEmpty) P(s.topic),
      CardBox(
        child: Blocks([
          Line(
            B('${t.here} here · ${t.absent} absent').pad(bottom: 4),
            Pill(s.closed ? '${rateLabel(t.rate)} attended' : '${t.unmarked} left',
                tone: t.unmarked > 0 ? Tone.amber : Tone.teal),
          ),
          Progress([(100 * t.here / n, const Color(0xff00947d)), (100 * t.absent / n, const Color(0xffe86c6b))]).mt,
        ]),
      ),
    ]).mb,
    Container(
      padding: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(border: Border(bottom: edge(Ink.line))),
      child: Stacked(gap: 10, [
        Line(
          gap: small ? 5 : 12,
          Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
            Ico(edit ? 'clock-3' : 'lock', size: 15, color: Ink.muted),
            Flexible(child: note(admin
                ? 'Administrator · No time limit'
                : edit ? 'Edit until ${accessDate(app.editUntil(s))}' : 'Read only · 72 hours have passed')),
          ]),
          edit
              ? Btn.text('Delete', app.discardSession, icon: small ? null : 'trash-2', color: const Color(0xffb13943))
                    .pad(left: 1, right: 1)
              : const SizedBox(),
        ),
        if (!edit)
          note('Ask your administrator to make changes.')
        else if (s.closed) ...[
          Btn('Reopen session', app.reopenSession, icon: 'scan-face', full: true),
          note('Tap a student to correct their attendance.'),
        ] else if (admin)
          half('Bulk mark', app.bulkMark, 'list-checks')
        else ...[
          Btn('Student mode', app.studentMode, icon: 'scan-face', full: true),
          Columns([
            half('Teacher scan', app.scanStart, 'camera'),
            half('Bulk mark', app.bulkMark, 'list-checks'),
          ]),
          if (s.date != today())
            note('Rescans mark present without a check-in time. You can enter the actual time by hand.'),
        ],
        if (s.closed || !edit)
          Columns([
            half('Change log', app.changeLog, 'history'),
            half('Export', app.sessionExport, 'file-down'),
          ]),
      ]),
    ).mb,
    SearchBox('Find a student or ID', value: app.page.query, onChanged: (v) {
      app.page.query = v;
      app.touch();
    }),
    Options(const {'all': 'All', 'U': 'Unmarked', 'P': 'Present', 'A': 'Absent'}, app.page.status, (v) {
      app.page.status = v;
      app.touch();
    }).mtb,
    ListBox([
      for (final p in shown) _MarkRow(s, p),
      if (shown.isEmpty) ListItem.text('No students in this view.', align: TextAlign.center),
    ]),
    if (!s.closed && edit) const SizedBox(height: 68),
  ];
}

/// The bar at the bottom of an open session.
class SessionBar extends StatelessWidget {
  const SessionBar({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app, s = app.db.sessions[app.page.id];
    if (s == null || s.closed || !app.canEdit(s)) return const SizedBox();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 18),
      decoration: BoxDecoration(
        color: Ink.white,
        border: Border(top: edge(Ink.line)),
        boxShadow: [shadow(const Color(0x06183639), -4, 20)],
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 660),
          child: Line(
            IconText('check-check', app.pending ? 'On device' : 'Auto-saved', size: 17, color: Ink.teal, weight: 650),
            Btn('Finish session', app.finishSession, icon: 'check'),
          ),
        ),
      ),
    );
  }
}

class _MarkRow extends StatelessWidget {
  const _MarkRow(this.session, this.person);
  final Session session;
  final Person person;

  @override
  Widget build(BuildContext context) {
    final app = context.app, s = session, p = person, v = app.db.state(s, p.id), m = s.mark(p.id), edit = app.canEdit(s);
    final detail = [
      p.roll,
      if ((m?.t ?? '').isNotEmpty) ' · ${timeText(m!.t)}',
      if ((m?.o ?? '').isNotEmpty) ' – ${timeText(m!.o)}',
    ].join();
    return Padding(
      padding: context.narrow
          ? const EdgeInsets.symmetric(vertical: 13, horizontal: 9)
          : const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Press(
          onTap: edit ? () => app.editMark(p.id) : null,
          faded: false,
          child: Row(spacing: context.narrow ? 9 : 8, children: [
            Expanded(child: Blocks([B(p.name), Small(detail).tiny])),
            if (m?.byFace ?? false) const Ico('scan-face', size: 16),
            statusPill(v),
            if (edit) const Ico('pencil', size: 15),
          ]),
        ),
        if ((m?.n ?? '').isNotEmpty) Small(m!.n).pad(top: 4),
        if (!s.closed && edit)
          Row(spacing: context.narrow ? 4 : 5, children: [
            for (final k in const ['P', 'A'])
              Expanded(
                child: Press(
                  onTap: () => app.markStudent(p.id, k),
                  selected: v == k,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 41),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: v == k ? Tone.status(k).back : null,
                      border: Border.all(width: hair(1), color: v == k ? Tone.status(k).text : const Color(0xffdfe7e6)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(states[k]!, style: css(size: context.narrow ? 11.5 : 12, weight: v == k ? 800 : 650, //
                        color: v == k ? Tone.status(k).text : const Color(0xff50666a))),
                  ),
                ),
              ),
          ]).pad(top: 11),
      ]),
    );
  }
}

/// The value of a control, or [first] before it is on screen.
String chosen(FormModel f, String name, String first) => f[name]?.text.text ?? first;

extension SessionSheets on App {
  Future<void> newSessionTap([String? cid, String? time]) async {
    await beforeSession();
    _sessionForm(cid, time);
  }

  Future<void> sessionForm([String? cid, String? time]) => newSessionTap(cid, time);

  void _sessionForm(String? cid, String? time) {
    final list = db.courseList().where((c) => c.ids.isNotEmpty).toList();
    if (cid != null && db.courses[cid]!.ids.isEmpty) return toast('Contact the administrator for roster changes.');
    if (list.isEmpty) return toast('Ask the administrator to assign a course and roster.');
    final first = cid ?? list[0].id, start = time ?? clock();
    Session? openFor(String id) => openSessions(id).firstOrNull;
    dialog('Start session', (f) {
      final id = chosen(f, 'cid', first), c = db.courses[id]!, live = openFor(id);
      return [
        Select('Class', 'cid', {for (final k in list) k.id: k.title}, value: first),
        if (live != null)
          Info('There is an open session from ${shortDay(live.date)} at ${timeText(live.start)}. '
              'Finish it before starting another.', icon: 'clock-3', tone: Tone.amber)
        else
          Pill('${c.ids.length} students · ${db.roster(c).where(enrolled).length} faces ready', icon: 'users-round').inline,
        Columns([
          Input('Date', 'date', value: today(), kind: 'date', required: true, min: '2000-01-01', max: today(),
              disabled: live != null),
          Input('Start time', 'start', value: start, kind: 'time', required: true, disabled: live != null),
        ]),
        Input('Topic (optional)', 'topic', hint: 'e.g. Lecture 4 · UI design', maxLength: 100, disabled: live != null),
        Submit(live != null ? 'Resume open session' : 'Open register'),
      ];
    }, (f) async {
      final c = db.courses[f['cid']]!, live = openFor(c.id);
      if (live != null) {
        showSession(live.id);
        return toast('Resumed the open session');
      }
      if (!validDay(f['date']) || !validTime(f['start'])) throw const AppError('Check the date and start time.');
      await requireCampus();
      final s = newSession(c, f['date']!, f['start']!, f['topic']!.trim());
      await save();
      showSession(s.id);
    });
  }

  Future<void> markStudent(String id, String v) async {
    final s = _open(this);
    checkEdit(s);
    if (s.closed) return;
    final old = s.mark(id);
    if (old != null && old.v == v) return;
    if (old != null && (old.o.isNotEmpty || old.n.isNotEmpty || old.byFace)) return editMark(id, v);
    mark(s, id, v);
    await save(s);
    touch();
  }

  void editMark(String id, [String? wanted]) {
    final sid = _open(this).id, s = _open(this), p = db.people[id]!, m = s.mark(id);
    checkEdit(s);
    final first = wanted ?? db.state(s, id), now = s.date == today() && !s.closed;
    // The times stay as typed while the status hides them.
    var t = m?.t ?? '', o = m?.o ?? '';
    void fill(String v) {
      if (isPresent(v) && t.isEmpty && now) t = clock();
    }

    fill(first);
    dialog('Attendance details', (f) => [
      Row(spacing: 12, children: [
        Avatar(p.name),
        Flexible(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          H3(p.name),
          Small('${p.roll} · ${(m?.m ?? '').isEmpty ? 'No mark' : m!.m}'),
        ])),
      ]),
      Select('Status', 'v', {'P': 'Present', 'A': 'Absent', if (!s.closed) 'U': 'Unmarked'}, value: first, onChanged: (v) {
        fill(v);
        f.set('t', t);
      }),
      if (isPresent(chosen(f, 'v', first)))
        Stacked(gap: 8, [
          Columns([
            Input('Check-in', 't', value: t, kind: 'time', onChanged: (v) => t = v),
            Input('Check-out', 'o', value: o, kind: 'time', onChanged: (v) => o = v),
          ]),
          if (s.date == today())
            Btn.text('Check out now', () => f.set('o', o = clock()), icon: 'log-out', full: true),
          const Small('Leave times blank if unknown. Check-out requires a same-day check-in.'),
        ]),
      Input(s.closed ? 'Reason for correction' : 'Note (optional)', 'note', value: s.closed ? '' : m?.n ?? '',
          required: s.closed, maxLength: 240, rows: 2),
      const Submit('Save attendance', icon: 'check'),
    ], (f) async {
      final s = db.sessions[sid]!, old = s.mark(id);
      checkEdit(s);
      final v = f['v']!, note = f['note']!.trim(), here = isPresent(v), oldV = old?.v ?? 'U';
      if (here && o.isNotEmpty && (t.isEmpty || o.compareTo(t) < 0)) {
        throw const AppError('Check-out must follow a check-in on the same day.');
      }
      if (s.closed && note.isEmpty) throw const AppError('Enter a correction reason.');
      if (s.closed && oldV == v && (old?.t ?? '') == t && (old?.o ?? '') == o) {
        throw const AppError('Change the status or time before saving.');
      }
      final before = [states[oldV], old?.t ?? '', old?.o ?? ''].where((x) => x != '').join(' ');
      if (v == 'U') {
        s.marks.remove(id);
      } else {
        s.marks[id] = <String, dynamic>{
          'v': v, 't': here ? t : '', 'o': here ? o : '', 'm': s.closed ? 'Corrected' : 'Manual', 'n': note, //
        };
      }
      final next = s.mark(id), after = [states[next?.v ?? 'U'], next?.t ?? '', next?.o ?? ''].where((x) => x != '').join(' ');
      event(s, '${p.roll} · $before → $after${note.isEmpty ? '' : ' · $note'}');
      await save(s);
      closeSheet();
      toast('Attendance saved');
    });
  }

  void bulkMark() {
    final s = _open(this), left = db.counts(s).unmarked;
    checkEdit(s);
    if (left == 0) return toast('Everyone is marked. Tap a student to edit.');
    dialog('Mark remaining students', (_) => [
      Info('Applies to all $left unmarked students, including anyone hidden by search or filters. '
          'Existing marks stay the same.', icon: 'users-round'),
      Select('Status', 'v', const {'P': 'Present', 'A': 'Absent'}, value: 'P'),
      Submit('Mark $left students', icon: 'check'),
    ], (f) async {
      final s = _open(this), v = f['v']!;
      for (final id in s.ids.where((i) => db.state(s, i) == 'U').toList()) {
        mark(s, id, v, source: 'Bulk');
      }
      event(s, 'Bulk mark · $left ${states[v]!.toLowerCase()}');
      await save(s);
      closeSheet();
      toast('$left marked');
    });
  }

  void finishSession() {
    final s = _open(this), t = db.counts(s);
    Widget line(String label, int n, Tone tone) => Line(B(label), Pill('$n', tone: tone));
    dialog('Finish session?', (_) => [
      P('${db.courses[s.cid]!.title} · ${shortDay(s.date)}'),
      CardBox(child: Stacked([
        line('Attended', t.here, Tone.teal),
        line('Absent', t.absent + t.unmarked, Tone.red),
      ])),
      if (t.unmarked > 0)
        Info('${t.unmarked} unmarked students will be recorded as absent. Review the list before continuing.',
            icon: 'triangle-alert', tone: Tone.amber)
      else
        const Info('All students are marked. Further corrections will appear in the change log.', icon: 'check'),
      const Submit('Finish and save', icon: 'check'),
      Btn.text('Keep taking attendance', closeSheet, full: true),
    ], (_) async {
      final s = _open(this);
      checkEdit(s);
      finalize(s);
      await save(s);
      _allShown();
      toast('Session added to reports');
    });
  }

  void _allShown() {
    page
      ..query = ''
      ..status = 'all';
    render();
  }

  void changeLog() {
    final s = _open(this);
    panel('Change log', () => [
      ListBox([
        for (final e in s.log.reversed)
          ListItem([B(e['msg']), Small('${e['by']} · ${fullStamp(e['at'])}').pad(top: 4)]),
      ]),
    ]);
  }

  void sessionMenu() {
    final s = _open(this), edit = canEdit(s);
    panel('Session options', () => [
      ListBox([
        if (edit) ActionRow('Edit session details', 'Topic, date, start time', 'pencil', _editSession),
        if (edit && s.closed)
          ActionRow('Reopen session', 'Take attendance again in the same register', 'scan-face', reopenSession),
        ActionRow('Change log', 'Review corrections and session events', 'history', changeLog),
        ActionRow('Export register', 'CSV or print to PDF', 'file-down', sessionExport, tone: Tone.blue),
        if (edit && !s.closed && !me!.admin)
          ActionRow('Accuracy trial', 'Test recognition without marking', 'target', () => trialSheet(s.id)),
        if (edit)
          ActionRow('Delete session', 'Remove this attendance record from reports', 'trash-2', discardSession,
              tone: Tone.red),
      ]),
    ]);
  }

  void _editSession() {
    final s = _open(this);
    checkEdit(s);
    dialog('Edit session details', (_) => [
      Input('Topic', 'topic', value: s.topic, maxLength: 100),
      Columns([
        Input('Date', 'date', value: s.date, kind: 'date', required: true, min: '2000-01-01', max: today()),
        Input('Start time', 'start', value: s.start, kind: 'time', required: true),
      ]),
      const Info('Existing marks and the original editing deadline stay the same.', icon: 'clock-3'),
      const Submit('Save details', icon: 'check'),
    ], (f) async {
      final s = _open(this), date = f['date']!, start = f['start']!, topic = f['topic']!;
      checkEdit(s);
      if (!validDay(date) || date.compareTo(today()) > 0 || !validTime(start)) {
        throw const AppError('Check the date and start time.');
      }
      if (db.sessions.values.any((x) => x.id != s.id && x.cid == s.cid && x.date == date && x.start == start)) {
        throw const AppError('A session already exists at that time.');
      }
      event(s, 'Updated details · ${s.date} ${s.start} ${s.topic} → $date $start $topic');
      s.json.addAll({'date': date, 'start': start, 'topic': topic.trim(), 'grace': 0});
      await save(s);
      render();
      toast('Session details updated');
    });
  }

  void reopenSession() {
    final s = _open(this);
    checkEdit(s);
    if (!s.closed) return;
    dialog('Reopen session', (f) => [
      CardBox(child: Stacked(gap: 8, [
        B(db.courses[s.cid]!.title),
        Small('${fmtDay(s.date)} · ${timeText(s.start)} · ${s.ids.length} students'),
      ])),
      Select('Attendance to take', 'mode',
          const {'missing': 'Absent students only', 'all': 'Everyone · clear all marks'}, value: 'missing'),
      if (chosen(f, 'mode', 'missing') == 'all')
        Tick('Clear all current marks and times for this session. I want to take the full class again.', 'erase',
            required: true)
      else
        const Info('Keep existing present marks. Students marked absent can now check in again.', icon: 'users-round'),
      Input('Reason for reopening', 'note', hint: 'e.g. A student missed the camera', required: true, maxLength: 240,
          rows: 2),
      const Small('This session will return to reports when you finish it again. The editing deadline stays the same.'),
      const Submit('Reopen register', icon: 'refresh-cw'),
    ], (f) async {
      final s = _open(this), note = f['note']!.trim(), all = f['mode'] == 'all';
      checkEdit(s);
      if (note.isEmpty) throw const AppError('Enter a reason for reopening.');
      if (all && f['erase'] == null) throw const AppError('Confirm the full retake.');
      final before = db.counts(s);
      for (final id in s.ids) {
        if (all || db.state(s, id) == 'A') s.marks.remove(id);
      }
      s.json['closed'] = 0;
      event(s, 'Reopened · ${all ? 'Full retake' : 'Absent only'} · Previous total ${before.here} attended, '
          '${before.absent} absent · $note');
      await save(s);
      _allShown();
      toast(me!.admin ? 'Record reopened' : 'Ready for student mode or manual attendance');
    });
  }

  void discardSession() {
    final s = _open(this);
    checkEdit(s);
    ask('Delete session?', '${db.courses[s.cid]!.title} · ${fmtDay(s.date)} at ${timeText(s.start)}. '
        'All ${s.ids.length} entries and the session log will be permanently removed. '
        'The class and its students will stay.', 'Delete session', () async {
      checkEdit(s);
      db.sessions.remove(s.id);
      await save();
      go(Place(me!.admin ? 'adminRecords' : 'history', cid: s.cid), reset: true);
      toast(pending ? 'Deletion saved on device · Waiting for sync' : 'Session deleted');
    }, risk: true);
  }

  Future<void> scanStart() async {
    await refreshFaces();
    final s = _open(this), n = s.ids.where((id) => enrolled(db.people[id])).length;
    checkEdit(s);
    if (n == 0) {
      return panel('Set up recognition', () => [
        Empty('scan-face', 'No enrolled faces',
            'Ask your administrator to enroll students with permission. You can still mark attendance manually.',
            action: Btn('View students', () => showCourse(s.cid), icon: 'users-round')),
      ]);
    }
    dialog('Scan attendance', (_) => [
      P('$n of ${s.ids.length} students have a face template in this register.'),
      Select('Action', 'out',
          s.date == today() ? const {'in': 'Check in', 'out': 'Check out'} : const {'in': 'Mark present · Rescan'},
          value: 'in'),
      Select('Scan mode', 'mode', const {
        'group': 'Many students · up to 20',
        'single': 'One student',
      }, value: 'group'),
      Select('Camera', 'camera', const {'back': 'Back camera', 'front': 'Front camera'}, value: 'back'),
      const Info('Review every match in person. Photos and screens are checked, but no check is perfect.',
          icon: 'triangle-alert', tone: Tone.amber),
      Tick('Everyone in view has agreed to this scan.', 'consent', required: true),
      const Submit('Open camera', icon: 'camera'),
    ], (f) async {
      if (f['consent'] != null) {
        await requireCampus();
        scanner.launch(ScanJob(mode: f['mode']!, front: f['camera'] == 'front', sid: s.id, out: f['out'] == 'out'));
      }
    });
  }

  Future<void> studentMode() async {
    await refreshFaces();
    final s = _open(this), students = [for (final id in s.ids) db.people[id]!];
    final ready = students.where(enrolled).length, missing = students.where((p) => !enrolled(p)).toList();
    checkEdit(s);
    if (s.closed) throw const AppError('Reopen the session to take attendance.');
    if (pending) {
      throw const AppError('Sync saved changes before starting student mode. '
          'You can use Teacher scan or manual attendance now.');
    }
    final info = [
      if (missing.isNotEmpty)
        CardBox(child: Stacked(gap: 8, [
          B('${missing.length} without a face template'),
          const Small('Ask the administrator to enroll students, or mark by hand after unlocking.'),
          ListBox([for (final p in missing.take(3)) ListItem.text('${p.name} · ${p.roll}')]),
          if (missing.length > 3) Small('And ${missing.length - 3} more in the class roster.'),
        ])),
    ];
    if (ready == 0) {
      return panel('Enroll faces first', () => [
        ...info,
        Btn.text('Back to register', closeSheet, icon: 'arrow-left', full: true, iconSize: 19).pad(top: 14),
      ]);
    }
    dialog('Student mode', (_) => [
      Row(spacing: 12, children: [
        const Tile('scan-face'),
        Flexible(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          H3(db.courses[s.cid]!.title),
          Small('$ready of ${s.ids.length} faces ready'),
        ])),
      ]),
      const Info('Students look at the camera, alone or in a small group, and wait for Done. '
          'Only your password reopens the register.', icon: 'lock'),
      ...info,
      Select('Camera', 'camera', const {'front': 'Front camera', 'back': 'Back camera'}, value: 'front'),
      Small('Supervise the tablet. Photos and screens are checked, but no check is perfect. Check all results before finishing. '
          '${online ? 'Face vectors go to your campus server.' : 'Matching runs on this tablet.'}'),
      Tick('I have permission to scan the participants.', 'consent', required: true),
      const Submit('Lock & start check-in', icon: 'lock-keyhole'),
    ], (f) async {
      if (f['consent'] != null) await startGate(_open(this), front: f['camera'] != 'back');
    });
  }
}
