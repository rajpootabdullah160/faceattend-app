import 'dart:convert';

import '../core/format.dart';
import '../ui/lucide.dart';
import 'register.dart';

/// One row per student and class, ordered by class then student ID.
List<StudentRate> reportRows(Register db, List<Session> list) {
  final found = <String, (Course, Person, List<String>)>{};
  for (final s in list) {
    for (final id in s.ids) {
      found.putIfAbsent(s.cid + id, () => (db.courses[s.cid]!, db.people[id]!, [])).$3.add(db.state(s, id));
    }
  }
  return [for (final (c, p, values) in found.values) StudentRate(c, p, Tally(values))]..sort((a, b) {
    final c = byName(a.course, b.course);
    return c != 0 ? c : byRoll(a.person, b.person);
  });
}

/// Every current member of one class, including students without a counted mark.
List<StudentRate> classRows(Register db, Course? c, List<Session> list) {
  if (c == null) return [];
  final byId = {for (final x in reportRows(db, list)) x.person.id: x};
  return [for (final p in db.roster(c)) byId[p.id] ?? StudentRate(c, p, Tally(const []))];
}

typedef Rows = List<List<Object?>>;

Rows summaryTable(Register db, List<Session> list) => [
  ['Class', 'Section', 'Student ID', 'Name', 'Present', 'Absent', 'Attendance %', 'Below target'],
  for (final StudentRate(course: c, person: p, tally: t) in reportRows(db, list))
    [c.name, c.section, p.roll, p.name, t.here, t.absent, t.rate, t.total > 0 ? (db.low(t) ? 'Yes' : 'No') : ''],
];

Rows detailTable(Register db, List<Session> list, [String? onlyId]) => [
  [
    'Class', 'Section', 'Date', 'Start', 'Topic', 'Session', 'Student ID', 'Name', 'Status', 'Check-in', //
    'Check-out', 'Method', 'Note',
  ],
  for (final s in list)
    for (final p in s.ids.map((id) => db.people[id]!).toList()..sort(byRoll))
      if (onlyId == null || p.id == onlyId)
        () {
          final c = db.courses[s.cid]!, m = s.mark(p.id) ?? Mark({'v': 'U'});
          return [
            c.name, c.section, s.date, s.start, s.topic, s.closed ? 'Finished' : 'Open', p.roll, p.name, //
            states[m.v], m.t, m.o, m.m, m.n,
          ];
        }(),
];

Rows matrixTable(Register db, List<Session> list) {
  final oldestFirst = list.reversed.toList();
  return [
    ['Student ID', 'Name', for (final s in oldestFirst) '${s.date} ${s.start}', 'Attendance %'],
    for (final x in reportRows(db, list))
      [
        x.person.roll, x.person.name, //
        for (final s in oldestFirst) s.ids.contains(x.person.id) ? db.state(s, x.person.id) : '',
        x.tally.rate,
      ],
  ];
}

/// Rows shown on a printed class summary. The last column stays empty, as in the original
/// app, which reads a ninth summary column that does not exist.
Rows printSummary(Register db, List<Session> list) => [
  for (final (j, r) in summaryTable(db, list).indexed)
    ['${r[0]}${r[1] == '' ? '' : ' · ${r[1]}'}', ...r.sublist(2), j == 0 ? 'Rate' : rateLabel(null)],
];

String _esc(Object? v) => const HtmlEscape().convert('${v ?? ''}').replaceAll('&#47;', '/');

String printPage(Register db, String name, String description, Rows rows) {
  String row(List<Object?> cells, String tag) => '<tr>${cells.map((x) => '<$tag>${_esc(x)}</$tag>').join()}</tr>';
  final mark = lucide['scan-line']!.take(4).map((d) => '<path d="$d"/>').join();
  final by = [db.prefs.org, db.prefs.name].where((x) => x.isNotEmpty).join(' · ');
  return '''
<!doctype html><html lang="en"><head><meta charset="utf-8"><title>FaceAttend</title><style>
@font-face{font-family:DM;src:url(dm.ttf);font-weight:100 1000}
*{box-sizing:border-box}
body{font:11pt/1.42 DM,system-ui,sans-serif;color:#163c3b;letter-spacing:-.18px;margin:0;padding:10px;background:white;overflow-wrap:anywhere}
.logo{font-weight:800;font-size:21px;letter-spacing:-.9px;gap:9px;display:flex;align-items:center}
.mark{width:35px;height:35px;display:grid;place-items:center;border-radius:11px;color:white;background:linear-gradient(145deg,#00a58b,#006157)}
h1{font-size:22pt;margin:15px 0 6px;font-weight:700;line-height:1.22;letter-spacing:-1.1px}
p{margin:4px 0;color:#304849;line-height:1.5;font-size:14px}
table{border-collapse:collapse;width:100%;margin-top:18px;font-size:9pt}
thead{display:table-header-group}tr{break-inside:avoid}
th,td{text-align:left;border-bottom:1px solid #bccfca;padding:7px 5px;word-break:break-word}
th{background:#ebf4f3;color:#006457}
</style></head><body>
<div class="logo"><span class="mark"><svg width="24" height="24" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2.35" stroke-linejoin="round" stroke-linecap="round" fill="none">$mark<path d="M7.5 12l3 3 6-6"/></svg></span>FaceAttend</div>
<h1>${_esc(name)}</h1><p>${_esc(by)}</p><p>${_esc(description)}</p>
<p>Generated ${fmtDay(today())} · Target ${db.prefs.target}%</p>
<table><thead>${row(rows.first, 'th')}</thead><tbody>${rows.skip(1).map((r) => row(r, 'td')).join()}</tbody></table>
<p>Attendance = Present ÷ (Present + Absent).</p></body></html>''';
}
