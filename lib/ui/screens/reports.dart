import 'package:flutter/widgets.dart' hide Text;

import '../../app/app.dart';
import '../../domain/outlook.dart';
import '../../domain/reports.dart';
import '../bulk.dart';
import '../forms.dart';
import '../sheets.dart';
import '../widgets.dart';
import 'classes.dart';
import 'session.dart';

String classLabel(Course c) => '${c.title}${c.archived ? ' (archived)' : ''}';

Widget _dateFilters(App app) {
  final page = app.page, byClass = const ['reports', 'adminRecords'].contains(page.name);
  void pick(bool from, String v) {
    from ? page.from = v.isEmpty ? null : v : page.to = v.isEmpty ? null : v;
    if ((page.from ?? app.monthStart).compareTo(page.to ?? today()) > 0) from ? page.to = page.from : page.from = page.to;
    app.render(preserve: true);
  }

  return Stacked(gap: 8, [
    Select('', 'filter', {
      '': byClass ? 'Choose a class' : 'All classes',
      for (final c in app.db.allCourses) c.id: classLabel(c),
    }, value: page.cid ?? '', onChanged: (v) {
      if (byClass) return app.reportClass(v);
      page
        ..cid = v
        ..query = '';
      app.render(preserve: true);
    }),
    Options(periodNames, page.period, reveal: true, (v) {
      page.period = v;
      app.render(preserve: true);
    }),
    if (page.period == 'range')
      Columns([
        Input('From', 'from', value: page.from ?? app.monthStart, kind: 'date', max: today(), onChanged: (v) => pick(true, v)),
        Input('Through', 'to', value: page.to ?? today(), kind: 'date', max: today(), onChanged: (v) => pick(false, v)),
      ]),
  ]).mb;
}

Widget _search(App app, String hint) => SearchBox(hint, value: app.page.query, onChanged: (v) {
  app.page.query = v;
  app.touch();
});

List<Widget> historyPage(BuildContext context) {
  final app = context.app;
  return [
    Bar([const H1('History'), Circle('plus', app.sessionForm, 'New session')]),
    ..._history(app, 'Find a class, topic, name or student ID'),
  ];
}

List<Widget> _history(App app, String hint) {
  final db = app.db, q = app.page.query.toLowerCase().trim(), out = <Widget>[];
  final open = <Session>[];
  var last = '';
  for (final s in app.filtered(all: true)) {
    final c = db.courses[s.cid]!;
    final who = q.isEmpty ? <Person>[] : [for (final id in s.ids) db.people[id]!].where((p) => looksLike(p, q)).toList();
    if (q.isNotEmpty && who.isEmpty && !'${c.title} ${s.topic}'.toLowerCase().contains(q)) continue;
    if (app.canEdit(s)) open.add(s);
    if (last != s.date) {
      last = s.date;
      out.add(section(s.date == today() ? 'Today' : datedDay(s.date)));
    }
    out.add(_SessionCard(s, who.take(3).toList()).mb);
  }
  return [
    _dateFilters(app),
    _search(app, hint),
    if (out.isEmpty)
      const Empty('history', 'No matching sessions', 'Try another period, class or search term.').mt
    else ...[
      BulkButtons(open.length, verb: 'Delete', select: () => app.selectSessions(open), all: () => app.confirmSessions(open)),
      ...out,
    ],
  ];
}

class _SessionCard extends StatelessWidget {
  const _SessionCard(this.session, this.who);
  final Session session;
  final List<Person> who;

  @override
  Widget build(BuildContext context) {
    final app = context.app, s = session, t = app.db.counts(s), edit = app.canEdit(s);
    return Press(
      onTap: () => app.showSession(s.id),
      child: CardBox(
        child: Stacked(gap: 8, align: CrossAxisAlignment.center, [
          _wide(IconText('clock-3', timeText(s.start)),
              Pill(!edit ? 'Read only' : s.closed ? 'Finished' : 'In progress',
                  tone: !edit ? Tone.neutral : s.closed ? Tone.teal : Tone.amber)),
          H3(app.db.courses[s.cid]!.title),
          if (s.topic.isNotEmpty) P(s.topic),
          _wide(Small('${t.here} attended · ${t.absent} absent'), const Chevron(16, color: null)),
          for (final p in who)
            Container(
              padding: const EdgeInsets.only(top: 8),
              decoration: BoxDecoration(border: Border(top: edge(Ink.divider))),
              child: _wide(Small('${p.name} · ${p.roll}'), statusPill(app.db.state(s, p.id))),
            ),
        ]),
      ),
    );
  }

  static Widget _wide(Widget a, Widget b) => SizedBox(width: double.infinity, child: Line(a, b));
}

class _Trend extends StatelessWidget {
  const _Trend(this.sessions);
  final List<Session> sessions;

  @override
  Widget build(BuildContext context) {
    final app = context.app, db = app.db, size = context.narrow ? 9.0 : 10.5;
    Widget label(Widget child) => FittedBox(fit: BoxFit.none, clipBehavior: Clip.none, child: child);
    return CardBox(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Line(const H3('Recent attendance'), Pill('Target ${db.prefs.target}%', tone: Tone.neutral)),
        Container(
          constraints: const BoxConstraints(minHeight: 136),
          margin: const EdgeInsets.only(top: 20),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, spacing: 6, children: [
            for (final s in sessions.take(7).toList().reversed)
              Expanded(
                child: Builder(builder: (context) {
                  final t = db.counts(s), below = db.low(t);
                  return Press(
                    onTap: () => app.showSession(s.id),
                    label: '${db.courses[s.cid]!.title} ${s.date} ${s.start}',
                    child: Column(spacing: 5, children: [
                      label(B(rateLabel(t.rate == null ? null : roundHalfUp(t.rate!)), size: size)),
                      LayoutBuilder(builder: (context, box) => Container(
                        width: box.maxWidth * .68 > 42 ? 42 : box.maxWidth * .68,
                        height: 93,
                        alignment: Alignment.bottomCenter,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(color: const Color(0xffedf3f2), borderRadius: BorderRadius.circular(7)),
                        child: Container(
                          height: 93 * (t.rate ?? 0) / 100,
                          decoration: BoxDecoration(
                            gradient: below
                                ? const CssGradient(180, Color(0xfff4bb6a), Color(0xffdd8e33))
                                : const CssGradient(180, Color(0xff24b19a), Color(0xff007869)),
                            borderRadius: BorderRadius.circular(7),
                          ),
                        ),
                      )),
                      label(Small(dayMonth(s.date), size: size)),
                    ]),
                  );
                }),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _ReportStudent extends StatelessWidget {
  const _ReportStudent(this.row, [this.outlook]);
  final StudentRate row;

  /// Shown for a member of a running class.
  final Outlook? outlook;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final StudentRate(person: p, course: c, tally: t) = row;
    return ActionRow.custom(p.name, '${p.roll} · ${t.total > 0 ? '${t.here}/${t.total} attended' : 'No counted marks'}',
        () => app.me!.admin ? app.recordStudent(p.id, c.id) : app.showStudent(p.id, c.id),
        leading: Avatar(p.name), more: Small(outlook?.advice ?? c.title, weight: 450), end: [
      Pill(rateLabel(t.rate), tone: app.db.low(t) ? Tone.red : outlook?.level == Risk.risk ? Tone.amber : Tone.teal),
      const Chevron(15),
    ]);
  }
}

Widget _summary(App app, List<Session> list, String label) {
  final t = app.db.allMarks(list);
  Widget cell(String name, int n) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [B('$n', size: 21), Small(name)]);
  return HeroBox([
    HeroEyebrow(label),
    HeroStat(rateLabel(t.rate)),
    Small('${list.length} finished ${list.length == 1 ? 'session' : 'sessions'} · ${t.here} of ${t.total} attended'),
    Columns([cell('Present', t.here), cell('Absent', t.absent)]).mt,
  ]);
}

Widget _classCard(Register db, Course c, List<Session> list, Run open) {
  final t = db.allMarks(list);
  return ActionRow(classLabel(c),
      '${c.ids.length} students · ${list.length} finished ${list.length == 1 ? 'session' : 'sessions'}', 'book-open', open,
      tone: Tone.course(c.colour),
      end: [Pill(rateLabel(t.rate), tone: t.total > 0 ? Tone.teal : Tone.neutral), const Chevron(16)]);
}

List<Widget> reportsPage(BuildContext context) {
  final app = context.app, db = app.db, page = app.page, c = db.courses[page.cid], list = app.filtered();
  if (c == null) {
    final groups = db.allCourses, admin = app.me!.admin;
    return [
      Bar([const H1('Class reports'), Pill('${groups.length} classes', tone: Tone.neutral)]),
      _dateFilters(app),
      if (groups.isNotEmpty) ...[
        const P('Choose a class to see its students and attendance.').mb,
        ListBox([
          for (final k in groups)
            _classCard(db, k, list.where((s) => s.cid == k.id).toList(), () => app.reportClass(k.id)),
        ]),
      ] else
        Empty('book-open', 'No classes yet',
            admin ? 'No classes are registered for this teacher.' : 'Your administrator will assign your courses.'),
      if (admin && groups.isNotEmpty) ...[
        section('Combined overview'),
        _summary(app, list, 'All classes · ${app.rangeText}'),
      ],
    ];
  }
  final rows = classRows(db, c, list), risk = rows.where((x) => db.low(x.tally)).length;
  // The outlook always uses the whole course, whatever dates are chosen.
  final done = db.closed(c.id), outlooks = c.archived
      ? const <String, Outlook>{}
      : {for (final x in rows) x.person.id: Outlook.of(db, done, x.person.id)};
  bool falling(StudentRate x) => outlooks[x.person.id]?.level == Risk.risk;
  final soon = rows.where(falling).length, risky = page.status == 'risk';
  final shown = rows.where((x) => (!page.low || db.low(x.tally)) && (!risky || falling(x)) && looksLike(x.person, page.query)).toList();
  return [
    Bar([
      Circle('arrow-left', app.stack.isNotEmpty ? app.goBack : () => app.reportClass(''), 'Class reports'),
      const Expanded(child: H1('Report')),
      if (list.isNotEmpty) Btn.small('Export', app.exportReport, icon: 'file-down'),
    ]),
    _dateFilters(app),
    Stacked([
      _summary(app, list, c.title),
      if (list.isNotEmpty) ...[
        _Trend(list),
        const Small('Only finished sessions count.'),
      ] else
        const P('No finished sessions in this period. Students without marks have no rate.'),
    ]),
    section('Class roster', Pill('${rows.length} students', tone: Tone.neutral)),
    Segments({'all': 'All', 'low': 'Below target ($risk)', 'risk': 'At risk ($soon)'},
        page.low ? 'low' : risky ? 'risk' : 'all', (k) {
      page
        ..low = k == 'low'
        ..status = k == 'risk' ? 'risk' : 'all'
        ..query = '';
      app.render(preserve: true);
    }),
    _search(app, 'Search this class by name or ID').mt,
    ListBox([
      for (final x in shown) _ReportStudent(x, outlooks[x.person.id]),
      if (shown.isEmpty)
        ListItem.text(page.query.isNotEmpty
            ? 'No matching students.'
            : page.low ? 'No students below target.' : risky ? 'No one is heading below the target.' : 'No students in this class.'),
    ]).mt,
  ];
}

List<Widget> alertsPage(BuildContext context) {
  final app = context.app, db = app.db, list = db.alerts();
  final soon = [
    for (final c in db.courseList())
      if (db.closed(c.id) case final done)
        for (final x in classRows(db, c, done))
          if (Outlook.of(db, done, x.person.id) case final o when o.level == Risk.risk) (x, o),
  ];
  final live = app.db.sessionList.where((s) => !s.closed).toList();
  return [
    const Head('Attendance alerts'),
    Info('Students below ${app.db.prefs.target}% across all finished sessions in an active class appear here. '
        'These alerts stay on your device.', icon: 'bell'),
    if (live.isNotEmpty) ...[
      section('Unfinished sessions'),
      Stacked([for (final s in live) LiveSession(s)]),
    ],
    // Only the administrator may change the target. The original shows the button all the same.
    section('Below target (${list.length})', Btn.text('Change target', app.adminOnly, icon: 'settings-2')),
    if (list.isEmpty)
      const Empty('circle-check', 'No students flagged',
          'Attendance is checked whenever a session is finished or corrected.')
    else
      ListBox([for (final x in list) _ReportStudent(x, Outlook.of(db, db.closed(x.course.id), x.person.id))]),
    section('At risk soon (${soon.length})'),
    const P('Still on target, but the last five classes point below it.').mb,
    if (soon.isNotEmpty) ListBox([for (final (x, o) in soon) _ReportStudent(x, o)]) else const P('No one at the moment.'),
  ];
}

List<Widget> adminRecordsPage(BuildContext context) {
  final app = context.app, page = app.page, c = app.db.courses[page.cid];
  return [
    Header([
      const Eyebrow('Attendance records'),
      H1(app.me!.ownerName!),
      Small('Teacher · @${app.me!.owner}'),
    ]),
    ListBox([
      ActionRow('Session history', c?.title ?? 'Review all classes, including open sessions', 'history',
          () => app.go(Place('adminHistory', cid: page.cid, period: page.period, from: page.from, to: page.to)),
          tone: Tone.blue),
    ]).mb,
    ...reportsPage(context),
  ];
}

List<Widget> adminHistoryPage(BuildContext context) =>
    [const Head('Session history'), ..._history(context.app, 'Find a session or student')];

extension ReportSheets on App {
  void recordStudent(String id, String cid) {
    final p = db.people[id], c = db.courses[cid];
    if (!me!.admin || p == null || c == null || cid != page.cid || !c.ids.contains(id)) return;
    final list = filtered().where((s) => s.ids.contains(id)).toList();
    panel('Attendance record', () => [
      CardBox(child: Blocks([H3(p.name), Small('${p.roll} · ${c.title}'), ...statGrid(db.missed(list, id))])),
      section(rangeText, null, 21),
      ListBox([
        for (final s in list)
          ActionRow('${shortDay(s.date)} · ${timeText(s.start)}', s.topic.isEmpty ? c.title : s.topic, 'calendar-days',
              () => showSession(s.id), tone: Tone.course(c.colour), end: [statusPill(db.state(s, id))]),
        if (list.isEmpty) ListItem.text('No finished sessions in this period.'),
      ]),
    ]);
  }

  /// Reads each teacher separately and keeps only totals for the combined view.
  Future<void> campusReports() async {
    if (!me!.isAdmin || waitingForView) return;
    var status = 'Loading classes…';
    panel('Campus reports', () => [P(status)]);
    final shown = sheet, stamp = generation;
    bool gone() => !identical(sheet, shown) || stamp != generation;
    void say(String text) {
      status = text;
      touch();
    }

    waitingForView = true;
    try {
      final teams = <Widget>[], all = <String>[];
      var sessionCount = 0, classCount = 0;
      final found = <int, (Account, Register)>{};
      var missing = 0;
      await eachRegister((i, a, reg) {
        reg == null ? missing++ : found[i] = (a, reg);
        say('Loading classes · ${found.length} teachers…');
      }, stop: gone);
      if (gone()) return;
      if (missing > 0) throw const AppError('Check the connection and try again.');
      for (final i in found.keys.toList()..sort()) {
        final (a, reg) = found[i]!;
        if (reg.courses.isEmpty) continue;
        final done = reg.sessions.values.where((s) => s.closed && s.date.compareTo(today()) <= 0).toList();
        for (final s in done) {
          all.addAll(s.ids.map((i) => reg.state(s, i)));
        }
        classCount += reg.courses.length;
        sessionCount += done.length;
        teams
          ..add(section('${a.name} · @${a.user}', null, 21))
          ..add(ListBox([
            for (final c in reg.courses.values.toList()..sort(byName))
              _classCard(reg, c, done.where((s) => s.cid == c.id).toList(), () => inspect(a.user, c.id)),
          ]));
      }
      if (gone()) return;
      final t = Tally(all);
      panel('Campus reports', () => [
        CardBox(child: Blocks([
          const Small('All classes · All time'),
          H2('${rateLabel(t.rate)} attendance', size: 21),
          P('$classCount classes · $sessionCount finished sessions'),
          Small('${t.here} present · ${t.absent} absent'),
        ])),
        if (teams.isEmpty) const P('No classes yet.'),
        ...teams,
      ]);
    } catch (e) {
      if (!gone()) say('Could not load all classes. ${messageOf(e)}');
    } finally {
      waitingForView = false;
    }
  }

  void selectSessions(List<Session> list) => choose('Select sessions', [
    for (final s in list) ('${shortDay(s.date)} · ${timeText(s.start)} · ${db.courses[s.cid]!.title}', s.id),
  ], 'Delete selected', (ids) => confirmSessions([for (final id in ids) ?db.sessions[id]]));

  /// Only sessions the signed-in person may still edit are offered, and each is checked again.
  void confirmSessions(List<Session> list) => askDelete('Delete ${counted(list.length, 'session')}?', [
    P('${counted(list.length, 'attendance session')} in this view will be permanently removed from reports, with all '
        'marks and logs. This cannot be undone. Classes and students stay.'),
  ], 'Delete ${counted(list.length, 'session')}', () async {
    final some = [for (final s in list) ?db.sessions[s.id]];
    some.forEach(checkEdit);
    for (final s in some) {
      db.sessions.remove(s.id);
    }
    await save();
    render();
    toast(pending ? 'Deletion saved on device · Waiting for sync' : '${counted(some.length, 'session')} deleted');
  });

  void exportReport() {
    if (!db.courses.containsKey(page.cid)) return;
    panel('Export report', () => [
      Stacked([
        const Info('Exports this class’s session records for the selected dates, including former members. '
            'Search and below-target filters apply on screen only. '
            'Protect exported files, which include names and IDs.', icon: 'file-lock-2', tone: Tone.amber),
        ListBox([
          ActionRow('Summary CSV', 'Totals and percentage per student', 'file-spreadsheet', () => download('summary')),
          ActionRow('Class register CSV', 'One column per session · P, A, L, E', 'calendar-days',
              () => download('matrix'), tone: Tone.violet),
          ActionRow('Detailed CSV', 'All marks, times and notes', 'file-text', () => download('detail'), tone: Tone.blue),
          ActionRow('Print or save PDF', device.system == 'iOS' ? 'Use the iPhone print dialog' : 'Use the Android print dialog', 'printer', () => download('print')),
        ]),
      ]),
    ]);
  }

  void sessionExport() => panel('Export session', () => [
    ListBox([
      ActionRow('Register CSV', 'Status, check-in, check-out and note', 'file-spreadsheet', () => download('one')),
      ActionRow('Print or save PDF', 'This session only', 'printer', () => download('sheet'), tone: Tone.blue),
      ActionRow('Change log CSV', 'Time, teacher and reason', 'file-clock', () => download('audit'), tone: Tone.violet),
    ]),
    const Small('Keep student reports private. These exports are not encrypted.').mt,
  ]);

  void download(String mode) {
    final s = db.sessions[page.id], list = s != null ? [s] : filtered();
    switch (mode) {
      case 'print':
        final c = db.courses[page.cid], n = list.length;
        printTable(c?.title ?? 'All classes',
            '$rangeText · $n${n == 1 ? ' session · ' : ' sessions · '}${rateLabel(db.allMarks(list).rate)} attendance',
            printSummary(db, list)).ignore();
      case 'sheet':
        printTable(db.courses[s!.cid]!.title,
            '${s.date} · ${timeText(s.start)} · ${s.closed ? 'Finished' : 'Open'} · ${s.topic}',
            [for (final r in detailTable(db, list)) r.sublist(6, 11)]).ignore();
      default:
        final rows = switch (mode) {
          'audit' => [
            ['Date / time', 'Teacher', 'Change'],
            for (final e in s!.log) [fullStamp(e['at']), e['by'], e['msg']],
          ],
          'matrix' => matrixTable(db, list),
          'summary' => summaryTable(db, list),
          _ => detailTable(db, list),
        };
        saveCsv(mode == 'audit' ? 'changes' : mode, rows).ignore();
        closeSheet();
    }
  }
}
