import 'package:flutter/widgets.dart' hide Text;

import '../../app/app.dart';
import '../../domain/reports.dart';
import '../forms.dart';
import '../sheets.dart';
import '../widgets.dart';
import 'session.dart';

String slotsText(Course c) => c.slots.isEmpty
    ? 'No weekly schedule'
    : c.slots.map((x) => '${days[x.day]} ${timeText(x.time)}').join('  ·  ').replaceAll('  ', ' ');

String _parts(List<String> parts) => parts.where((x) => x.isNotEmpty).join(' · ');

// Teachers have no way into roster management, so these pages leave its buttons out.

List<Widget> classesPage(BuildContext context) {
  final app = context.app, db = app.db, old = app.page.archived, list = db.courseList(archived: old);
  return [
    const Bar([H1('Classes')]),
    Segments({
      'current': 'Active (${db.courseList().length})',
      'old': 'Archived (${db.courseList(archived: true).length})',
    }, old ? 'old' : 'current', (v) {
      app.page.archived = v == 'old';
      app.render();
    }),
    Stacked([
      if (list.isEmpty)
        Empty('book-open', old ? 'No archived classes' : 'No assigned courses',
            old ? 'Archived registers remain available for reports.' : 'Your administrator will assign your courses.'),
      for (final c in list) _ClassCard(c),
    ]).mt,
  ];
}

class _ClassCard extends StatelessWidget {
  const _ClassCard(this.course);
  final Course course;

  @override
  Widget build(BuildContext context) {
    final app = context.app, c = course, done = app.db.closed(c.id), t = app.db.allMarks(done);
    final detail = _parts([c.section, c.room]);
    return Press(
      onTap: () => app.showCourse(c.id),
      child: CardBox(
        child: Stacked(align: CrossAxisAlignment.center, [
          Row(spacing: context.narrow ? 9 : 12, children: [
            Tile('book-open', tone: Tone.course(c.colour)),
            Expanded(child: Blocks([
              H3(c.name),
              Small('${detail.isEmpty ? 'Class' : detail}${c.demo ? ' · Sample' : ''}').tiny,
            ])),
            const Chevron(18, color: null),
          ]),
          IconText('calendar-clock', slotsText(c)),
          Container(
            padding: const EdgeInsets.only(top: 12),
            decoration: BoxDecoration(border: Border(top: edge(Ink.divider))),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, spacing: 12, children: [
              Flexible(child: Small('${c.ids.length} students · ${done.length} sessions')),
              Pill('${rateLabel(t.rate)} attendance', tone: app.db.low(t) ? Tone.amber : Tone.teal),
            ]),
          ),
        ]),
      ),
    );
  }
}

class StudentItem extends StatelessWidget {
  const StudentItem(this.person, {this.cid, this.tally, super.key});
  final Person person;
  final String? cid;
  final Tally? tally;

  @override
  Widget build(BuildContext context) {
    final app = context.app, t = tally;
    return ActionRow.custom(person.name, '${person.roll}${app.enrolled(person) ? ' · Face enrolled' : ''}',
        () => app.showStudent(person.id, cid), leading: Avatar(person.name), end: [
      if (t != null && t.total > 0) Pill(rateLabel(t.rate), tone: app.db.low(t) ? Tone.red : Tone.teal),
      const Chevron(16),
    ]);
  }
}

List<Widget> coursePage(BuildContext context) {
  final app = context.app, db = app.db, c = db.courses[app.page.id]!, done = db.closed(c.id), live = app.openSessions(c.id);
  final shown = db.roster(c).where((p) => looksLike(p, app.page.query)).toList();
  return [
    const Head('Class details'),
    CardBox(
      child: Stacked([
        Row(spacing: context.narrow ? 9 : 12, children: [
          Tile('book-open', tone: Tone.course(c.colour)),
          Expanded(child: Blocks([
            H2(c.name),
            P(_parts([c.section, c.room, c.demo ? 'Sample' : '', c.archived ? 'Archived' : ''])).tiny,
          ])),
        ]),
        IconText('calendar-days', slotsText(c), size: 16).inline,
        if (!c.archived && c.ids.isNotEmpty)
          Btn('Start session', () => app.sessionForm(c.id), icon: 'plus', full: true),
        Columns([
          Btn.small('History (${done.length})', () => app.go(Place('history', cid: c.id)), icon: 'history',
              look: Look.secondary, full: true),
          Btn.small('Report', () => app.go(Place('reports', cid: c.id)), icon: 'chart-column', look: Look.secondary, full: true),
        ]),
      ]),
    ),
    if (live.isNotEmpty) ...[
      section('Open sessions'),
      Stacked([for (final s in live) LiveSession(s)]),
    ],
    section('Students (${c.ids.length})'),
    if (c.ids.isNotEmpty) ...[
      SearchBox('Search by name or ID', value: app.page.query, onChanged: (v) {
        app.page.query = v;
        app.touch();
      }),
      ListBox([
        for (final p in shown) StudentItem(p, cid: c.id, tally: db.missed(done, p.id)),
        if (shown.isEmpty) ListItem.text('No students found.'),
      ]).mt,
    ] else
      const Empty('users-round', 'No students yet', 'Ask your administrator to assign students.').mt,
  ];
}

List<Widget> studentPage(BuildContext context) {
  final app = context.app, db = app.db, p = db.people[app.page.id]!, c = db.courses[app.page.cid];
  final list = db.closed(app.page.cid).where((s) => s.ids.contains(p.id)).toList(), t = db.missed(list, p.id);
  final groups = db.courses.values.where((k) => k.ids.contains(p.id)).toList();
  return [
    const Head('Student profile'),
    CardBox(
      child: Type(
        align: TextAlign.center,
        child: Stacked([
          Avatar(p.name, big: true).centered,
          Blocks([H2(p.name), P(p.roll)]),
          Pill(c?.title ?? 'All classes', tone: Tone.neutral).centered,
          ...statGrid(t),
          if (db.low(t))
            Info('Below the ${db.prefs.target}% attendance target.', icon: 'triangle-alert', tone: Tone.amber),
          if (list.isNotEmpty)
            Btn.small('Export student record', () => app.saveCsv('student', detailTable(db, db.closed(app.page.cid), p.id)),
                icon: 'file-down', look: Look.secondary, full: true),
        ]),
      ),
    ),
    Info(app.enrolled(p) ? 'Face enrolled' : 'Manual attendance available · Contact the administrator for enrollment.'),
    section('Classes (${groups.length})'),
    ListBox([
      for (final k in groups)
        ActionRow(k.title, 'View class', 'book-open', () => app.showCourse(k.id), tone: Tone.course(k.colour)),
    ]),
    section('Attendance history'),
    ListBox([
      if (list.isEmpty) ListItem.text('No finished sessions yet.'),
      for (final s in list)
        ActionRow(db.courses[s.cid]!.name, '${shortDay(s.date)} · ${timeText(s.start)}', 'calendar-days',
            () => app.showSession(s.id), tone: Tone.course(db.courses[s.cid]!.colour), end: [statusPill(db.state(s, p.id))]),
    ]),
  ];
}

Widget statusPill(String v) => Pill(states[v]!, tone: Tone.status(v));
