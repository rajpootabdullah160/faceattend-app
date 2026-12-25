import 'dart:async';


import 'package:flutter/widgets.dart' hide Text;

import '../../app/app.dart';
import '../../domain/csv.dart';
import '../bulk.dart';
import '../forms.dart';
import '../sheets.dart';
import '../widgets.dart';
import 'admin.dart';
import 'session.dart';
import 'student.dart';

const programs = {
  'BCS': 'Computer Science',
  'BDS': 'Data Science',
  'BCY': 'Cyber Security',
  'BAI': 'Artificial Intelligence',
  'BCE': 'Computer Engineering',
};

int _termNow() {
  final d = clockSource();
  return (d.year % 100) * 2 + (d.month >= 8 ? 1 : 0);
}

String _termCode(int t) => '${t.isOdd ? 'FA' : 'SP'}${pad(t ~/ 2)}';
String _termLabel(int t) => '${t.isOdd ? 'Fall' : 'Spring'} ${2000 + t ~/ 2}';

/// Degrees, then intakes, then the courses and students of one batch.
List<Widget> batchesPage(BuildContext context) {
  final app = context.app, b = app.page.batch!, batch = b.batch, code = b.code;
  final top = [
    Head(batch ?? programs[code] ?? 'Student management'),
    const Pill('Administration').inline,
  ];
  if (batch == null) {
    top.add(section('Academic term',
        Btn.small(_termLabel(b.term), app._changeTerm, icon: 'calendar', look: Look.secondary)));
    if (code == null) {
      return [
        ...top,
        ListBox([
          for (final MapEntry(:key, :value) in programs.entries)
            ActionRow(value, '$key · Spring & Fall', 'book-open',
                () => app.go(Place('batches', cid: app.page.cid, batch: b.copy(code: key)))),
        ]),
        const P('Choose a degree, then open one intake. Semester numbers follow the selected term.').mt,
      ];
    }
    final rows = {
      for (var j = 0; j < 8; j++) '${_termCode(b.term - j)}-$code': 'Semester ${j + 1} · ${_termLabel(b.term - j)}',
    };
    final extras = b.counts.keys.where((k) => k.endsWith('-$code') && !rows.containsKey(k)).toList()..sort();
    return [
      ...top,
      ListBox([
        for (final MapEntry(:key, :value) in rows.entries)
          ActionRow(key, '$value · ${b.counts[key] ?? 0} students', 'users-round', () => app._openBatch(key)),
      ]),
      if (extras.isNotEmpty) ...[
        section('Other intakes'),
        ListBox([
          for (final k in extras) ActionRow(k, '${b.counts[k]} students', 'users-round', () => app._openBatch(k)),
        ]),
      ],
    ];
  }
  top
    ..add(section('Batch workspace'))
    ..add(Segments({'courses': 'Courses', 'students': 'Students (${b.items.length})'}, b.panel, (v) {
      b.panel = v;
      app.render();
    }));
  if (b.panel == 'courses') {
    return [
      ...top,
      section('Assigned courses', Btn.small('Add course', app._addCourse, icon: 'plus')),
      _CourseCards(batch),
    ];
  }
  final list = b.items.where((x) => b.sec.isEmpty || x['section'] == b.sec).toList();
  final groups = {for (final x in b.items) x['section'] as String}.toList()..sort();
  return [
    ...top,
    ListBox([
      ActionRow('Add students', 'Manual entry or CSV · $batch', 'user-round-plus', app._addStudents),
      ActionRow('Review teacher records', 'Approve students from an existing register', 'clipboard-check', app._review),
      if (list.isNotEmpty)
        ActionRow('Student sign-ins', 'Create usernames and first passwords', 'graduation-cap', () => app.createSignIns(list)),
    ]).mt,
    section('Sections', Pill('${list.where((x) => x['ready'] == true).length} / ${list.length} enrolled')),
    SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(spacing: 8, children: [
        for (final g in ['', ...groups])
          Btn.small(g.isEmpty ? 'All sections' : g, () {
            b.sec = g;
            app.render(preserve: true);
          }, look: b.sec == g ? Look.primary : Look.secondary),
      ]),
    ),
    section('Students', Pill('${list.length}')),
    if (list.isEmpty)
      const Empty('users-round', 'No students yet', 'This batch has its own student list.')
    else
      _StudentList(list),
  ];
}

class _StudentList extends StatefulWidget {
  const _StudentList(this.list);
  final List<Json> list;
  @override
  State<_StudentList> createState() => _StudentListState();
}

class _StudentListState extends State<_StudentList> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    String detail(Json x) =>
        '${x['roll']} · Section ${x['section']} · ${x['ready'] == true ? 'Face enrolled' : 'Face pending'}';
    return Blocks([
      SearchBox('Search this batch', onChanged: (v) => setState(() => _query = v.toLowerCase().trim())),
      Builder(builder: (context) {
        final app = context.app;
        final shown = [for (final x in widget.list) if ('${x['name']}${detail(x)}'.toLowerCase().contains(_query)) x];
        final ready = [for (final x in shown) if (x['ready'] == true) x];
        return Stacked(gap: 0, [
          if (app.modern)
            BulkButtons(shown.length, verb: 'Delete', select: () => app._selectStudents(shown),
                all: () => app._confirmStudents(shown)),
          BulkButtons(ready.length, verb: 'Remove faces', select: () => app._selectFaces(ready),
              all: () => app._confirmFaces(ready)),
        ]);
      }),
      ListBox([
        for (final x in widget.list)
          if ('${x['name']}${detail(x)}'.toLowerCase().contains(_query))
            ActionRow(x['name'], detail(x), x['ready'] == true ? 'scan-face' : 'user-round-plus',
                () => context.app._studentMenu(x)),
      ]).mt,
    ]);
  }
}

/// Courses of a batch. Each teacher's register is read on its own, so cards arrive as they load.
class _CourseCards extends StatefulWidget {
  const _CourseCards(this.batch);
  final String batch;
  @override
  State<_CourseCards> createState() => _CourseCardsState();
}

class _CourseCardsState extends State<_CourseCards> {
  final _found = <int, List<(Account, Course)>>{};
  bool _failed = false, _done = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final app = context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
    try {
      await app.eachRegister((i, t, reg) {
        if (reg == null) {
          _failed = true;
          return;
        }
        final list = [
          for (final c in reg.courses.values)
            if (c.batch == widget.batch && !c.archived) (t, c),
        ];
        if (list.isNotEmpty) setState(() => _found[i] = list);
      }, stop: () => !mounted, first: await app.likelyTeachers(widget.batch));
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() => _done = true);
  }

  @override
  Widget build(BuildContext context) {
    final all = [for (final i in _found.keys.toList()..sort()) ..._found[i]!], app = context.app;
    return Blocks([
      _list(context, all),
      if (_done && !_failed)
        BulkButtons(all.length, verb: 'Delete', select: () => app._selectBatchCourses(all),
            all: () => app._confirmBatchCourses(all)),
    ]);
  }

  Widget _list(BuildContext context, List<(Account, Course)> all) => ListBox([
    for (final (t, c) in all)
      ActionRow(c.name, '${t.name} · ${c.group.isEmpty ? 'All sections' : c.group} · ${c.ids.length} students', 'book-open',
          () => context.app.manageCourses(t.user, batch: widget.batch, open: c.id)),
    if (!_done) ListItem.text(_found.isEmpty ? 'Loading courses…' : 'Checking for more courses…'),
    if (_found.isEmpty && _done && !_failed)
      const Empty('book-open', 'No courses yet', 'Add a course, choose its teacher and confirm the student list.'),
    if (_done && _failed) const Info('Some courses could not load. Please refresh before adding a course.'),
  ]);
}

Tick campusConsent() => Tick('This student agrees to campus face matching in assigned courses. '
    'Manual attendance is available. Administrators can delete the template.', 'consent', required: true);

extension Batches on App {
  BatchPage get _batch => page.batch!;

  Select _staff() => Select('Teacher', 'user', {for (final x in accounts) x.user: '${x.name} · @${x.user}'});
  Input _section([String? value]) => Input('Section', 'section',
      value: value ?? (_batch.sec.isEmpty ? 'A' : _batch.sec), hint: 'A', required: true, maxLength: 12);

  Future<void> openBatches([String? cid]) async {
    adminOnly();
    final counts = (await campusCall('catalog'))['counts'] as Json;
    go(Place('batches', cid: cid, batch: BatchPage(term: _termNow(), //
        counts: counts.map((k, v) => MapEntry(k, (v as num).toInt())))));
  }

  void _changeTerm() => dialog('Academic term', (_) => [
    Select('Semester 1 intake', 'term', {for (var j = 7; j < 127; j++) '$j': _termLabel(j)}, value: '${_batch.term}'),
    const Submit('Show semesters'),
  ], (f) {
    _batch.term = int.parse(f['term']!);
    render();
  });

  Future<void> _openBatch(String batch) async {
    final reply = await campusCall('list', {'batch': batch});
    go(Place('batches', cid: page.cid, batch: _batch.copy(batch: batch, items: (reply['items'] as List).cast<Json>(), //
        rights: (reply['rights'] as Json?) ?? {})));
  }

  Future<void> reloadBatch() async {
    final reply = await campusCall('list');
    _batch
      ..items = (reply['items'] as List).cast<Json>()
      ..rights = (reply['rights'] as Json?) ?? {};
    for (final x in stack) {
      x.batch?.counts[_batch.batch!] = _batch.items.length;
    }
    render(preserve: true);
  }

  // ---------------------------------------------------------------- Students of a batch

  void _addStudents() => panel(_batch.batch!, () => [
    ListBox([
      ActionRow('One student', 'Name and registration number', 'user-round-plus', () => _studentForm(csv: false)),
      ActionRow('Import CSV', 'One section at a time', 'file-up', () => _studentForm(csv: true)),
    ]),
  ]);

  void _studentForm({required bool csv}) => dialog('Add to ${_batch.batch}', (f) => [
    _section(),
    if (csv) ...[
      Btn.small('Choose file', () => pickFile((t) => f.set('roster', t)), icon: 'file-up', look: Look.secondary, full: true),
      Input('Registration number, Name', 'roster', hint: 'Student ID,Name', required: true, rows: 5),
    ] else ...[
      Input('Registration number', 'roll', hint: '${_batch.batch}-001', required: true, maxLength: 64),
      Input('Full name', 'name', required: true, maxLength: 100),
    ],
    const Submit('Review students'),
  ], (f) => _confirm(csv ? readRoster(f['roster']!) : [RosterRow(f['roll']!, f['name']!)], f['section']!));

  void _confirm(List<RosterRow> items, String section) {
    if (items.isEmpty) throw const AppError('No new matching IDs for this batch.');
    dialog('${_batch.batch} · $section', (_) => [
      const P('Confirm these students. Matching records will be kept.'),
      ListBox([for (final x in items) ListItem([Text('${x.roll} · ${x.name}')])]),
      Submit('Approve ${items.length}'),
    ], (_) async {
      await campusCall('add', {
        'items': [for (final x in items) {'roll': x.roll, 'name': x.name}],
        'section': section,
      });
      _batch.sec = '';
      await reloadBatch();
    });
  }

  void _review() {
    if (accounts.isEmpty) return toast('No teacher registers yet.');
    dialog('Review · ${_batch.batch}', (_) => [
      _staff(),
      _section(),
      Info('Only new IDs starting with ${_batch.batch} are included. Review one section at a time. '
          'No face data is copied.'),
      const Submit('Find students'),
    ], (f) async {
      final items = ((await campusCall('pending', f))['items'] as List).cast<Json>();
      if (items.isEmpty) throw const AppError('No pending students for this batch.');
      dialog('Select section ${f['section']}', (f) => [
        SelectAll(f, [for (var i = 0; i < items.length; i++) 'id$i'], on: (_) => false),
        for (final (i, x) in items.indexed) Tick('${x['roll']} · ${x['name']}', 'id$i'),
        const Submit('Review selected'),
      ], (data) => _confirm([
        for (final (i, x) in items.indexed)
          if (data['id$i'] != null) RosterRow(x['roll'], x['name']),
      ], f['section']!));
    });
  }

  void _studentMenu(Json x) => panel(x['name'], () => [
    P('${x['roll']} · ${x['batch']} · ${x['section']}'),
    ListBox([
      ActionRow('Edit profile', 'Name and section', 'pencil', () => _editStudent(x)),
      ActionRow(x['ready'] == true ? 'Replace face' : 'Enroll face', 'Campus attendance', 'scan-face',
          () => centralCamera(x)),
      if (x['ready'] == true) ...[
        ActionRow('Check duplicate face', 'Compare with other campus IDs', 'scan-face', () => _checkFace(x)),
        ActionRow('Remove campus face', 'Keep all attendance marks', 'trash-2', () => _removeFace(x), tone: Tone.red),
      ] else
        ActionRow('Reuse earlier enrollment', 'Requires fresh permission', 'users-round', () => _reuse(x)),
      if (modern)
        ActionRow('Delete student', 'Remove from this batch', 'trash-2', () => _confirmStudents([x]), tone: Tone.red),
    ]),
  ]);

  Future<void> _checkFace(Json x) async {
    final hit = (await campusCall('checkFace', {'roll': x['roll']}))['match'] as Json?;
    panel('Duplicate check', () => [
      Info('${x['name']} · ${x['roll']}'),
      Info(hit != null
          ? 'Possible match: ${hit['name']} · ${hit['roll']} · ${hit['batch']}. '
                'Verify both IDs before removing any template.'
          : 'No similar enrollment found under another campus ID.'),
      const Info('No records changed.'),
    ]);
  }

  void _editStudent(Json x) => dialog('Edit profile', (_) => [
    Input('Name', 'name', value: x['name'], required: true, maxLength: 100),
    _section(x['section']),
    const Info('For a name correction, update matching teacher records too.'),
    const Submit('Save'),
  ], (f) async {
    await campusCall('edit', {'roll': x['roll'], ...f});
    _batch.sec = '';
    await reloadBatch();
    toast('Profile updated. Re-save affected course rosters to apply the new name.');
  });

  void _removeFace(Json x) => ask('Remove campus face?', 'Recognition stops for this campus ID. '
      'Separate older local copies must also be removed in their original registers.', 'Remove face', () async {
    await campusCall('remove', {'roll': x['roll']});
    await reloadBatch();
  }, risk: true);

  void _selectStudents(List<Json> list) => choose('Select students',
      [for (final x in list) ('${x['name']} · ${x['roll']}', x)], 'Delete selected', _confirmStudents);

  void _confirmStudents(List<Json> list) => askDelete('Delete ${counted(list.length, 'student')}?', [
    P('${counted(list.length, 'student')} will be removed from ${_batch.batch}, with the face template and the student '
        'sign-in. This cannot be undone.'),
    const Info('Course rosters and attendance already taken stay as they are.'),
  ], 'Delete ${counted(list.length, 'student')}', () async {
    try {
      await deleteStudents([for (final x in list) x['roll'] as String]);
    } finally {
      if (unlocked && page.batch?.batch != null) await reloadBatch();
    }
  });

  void _selectFaces(List<Json> list) => choose('Select faces to remove',
      [for (final x in list) ('${x['name']} · ${x['roll']}', x)], 'Remove selected', _confirmFaces);

  void _confirmFaces(List<Json> list) => askDelete('Remove ${counted(list.length, 'campus face')}?', [
    P('Recognition stops for ${counted(list.length, 'student')} of ${_batch.batch}. The students and all attendance '
        'marks are kept. To use recognition again, each student must be enrolled again.'),
  ], 'Remove ${counted(list.length, 'face')}', () async {
    try {
      await removeFaces([for (final x in list) x['roll'] as String]);
    } finally {
      if (unlocked && page.batch?.batch != null) await reloadBatch();
    }
  });

  void _reuse(Json x) {
    if (accounts.isEmpty) return toast('No teacher registers yet.');
    dialog('Reuse enrollment', (_) => [_staff(), campusConsent(), const Submit('Copy matching template')], (f) async {
      await campusCall('face', {'roll': x['roll'], 'consent': f['consent'] != null, 'source': f['user']});
      await reloadBatch();
    });
  }

  void centralCamera(Json profile, [String? pid]) => dialog('Campus enrollment', (_) => [
    Info('${profile['name']} · ${profile['roll']}'),
    const Info('Look straight ahead. Slowly trace a circle with your nose, then return to center. '
        'Only numerical templates are sent to campus. Make sure the student is really here.'),
    campusConsent(),
    const Submit('Open camera', icon: 'camera'),
  ], (f) {
    if (f['consent'] != null) {
      scanner.launch(ScanJob(mode: 'enroll', front: true, central: true, profile: profile, pid: pid));
    }
  });

  // ---------------------------------------------------------------- Course assignments

  void _addCourse() {
    adminOnly();
    final batch = _batch.batch!, active = accounts.where((t) => t.active).toList(), first = active.isEmpty ? '+' : '';
    dialog('Add course · $batch', (f) => [
      Input('Course name', 'subject', hint: 'Web Development', required: true, maxLength: 100),
      Select('Assign teacher', 'owner', {
        if (active.isNotEmpty) '': 'Choose a teacher',
        for (final t in active) t.user: '${t.name} · @${t.user}',
        '+': 'Create a teacher portal',
      }, value: first),
      // Without a new portal the original leaves an empty box here.
      Stacked([
        if (chosen(f, 'owner', first) == '+') ...[
          Input('Teacher name', 'name', hint: 'Full name', required: true, maxLength: 80),
          usernameField('Username'),
          Input.password('Temporary password', 'password', fresh: true),
          Input.password('Confirm password', 'again', fresh: true),
          const Info('The next step creates the portal. Give the teacher their temporary password privately.'),
        ],
      ]),
      const Submit('Choose students', icon: 'arrow-right'),
    ], (f) async {
      final subject = f['subject']!.trim();
      var owner = f['owner']!;
      if (subject.isEmpty || owner.isEmpty) throw const AppError('Enter a course and choose a teacher.');
      if (owner == '+') {
        if (f['password'] != f['again']) throw const AppError('Passwords do not match.');
        owner = f['user']!.trim().toLowerCase();
        setAccounts(await rpc('create', {'user': owner, 'name': f['name']!.trim(), 'password': f['password']}));
        toast('Portal created. Save the course to assign it.');
      }
      await manageCourses(owner, batch: batch, create: true, subject: subject);
    });
  }

  Future<void> manageCourses(String owner, {String batch = '', bool create = false, String open = '', //
      String subject = ''}) async {
    final a = await allocation(owner, batch, subject), list = a.courses;
    if (create || open.isNotEmpty) return _assignmentForm(a, a.register.courses[open]);
    panel('Course assignments', () => [
      H3(a.teacher.name),
      P(batch.isEmpty ? 'All assigned courses' : batch),
      if (batch.isNotEmpty || !online)
        Btn('Assign course', () => _assignmentForm(a, null), icon: 'plus', full: true).pad(top: 14)
      else
        const Info('For a new course open Student management, choose a degree and batch, then Courses.'),
      ListBox([
        for (final c in list)
          ActionRow(c.name, '${c.section} · ${c.ids.length} students · ${c.archived ? 'Archived' : 'Active'}', 'book-open',
              () => _assignmentForm(a, c)),
      ]).mt,
      if (list.isEmpty) const Info('No courses assigned here yet.'),
      BulkButtons(list.length, verb: 'Delete', select: () => choose('Select courses', [
        for (final c in list) ('${c.name} · ${c.section} · ${c.ids.length} students', c),
      ], 'Delete selected', (some) => _confirmCourses(a, some)), all: () => _confirmCourses(a, list)),
    ]);
  }

  Future<void> _assignmentForm(Allocation a, Course? c) async {
    adminOnly();
    final reg = a.register, batch = c != null && c.batch.isNotEmpty ? c.batch : a.batch;
    final items = batch.isEmpty
        ? const <Json>[]
        : ((await campusCall('list', {'batch': batch}))['items'] as List).cast<Json>();
    final sec = c != null ? c.group : page.batch?.panel == 'students' ? _batch.sec : '';
    final byId = {for (final x in items) campusId(x['roll']): Candidate.campus(x)};
    final previous = <String>{};
    for (final id in c?.ids ?? const <String>[]) {
      final x = reg.people[id]!, key = campusId(x.roll);
      previous.add(key);
      byId.putIfAbsent(key, () => Candidate(x.name, x.roll, fromBatch: false));
    }
    final choices = byId.values.toList(), initial = choices.length;
    final sections = {for (final x in items) x['section'] as String}.toList()..sort();
    final slot = c?.slots.firstOrNull;
    bool on(int i) => i >= initial ||
        (c != null ? previous.contains(campusId(choices[i].roll)) : sec.isEmpty || sec == choices[i].section);
    Tick tick(int i) {
      final x = choices[i];
      return Tick(x.label ?? '${x.name} · ${x.roll}${x.section.isEmpty ? '' : ' · ${x.section}'}', 'p$i', on: on(i));
    }

    dialog(c != null ? 'Edit assignment' : 'Assign course', (f) => [
      Info([a.teacher.name, batch].where((x) => x.isNotEmpty).join(' · ')),
      Input('Course name', 'name', value: c?.name ?? a.subject, hint: 'Mobile Application Development', required: true,
          maxLength: 100),
      if (batch.isNotEmpty)
        Select('Section', 'group', {'': 'All sections', for (final x in sections) x: x, if (sec.isNotEmpty) sec: sec},
            value: sec, onChanged: (g) {
          for (var i = 0; i < items.length; i++) {
            f['p$i']?.checked = g.isEmpty || choices[i].section == g;
          }
          f.changed();
        })
      else
        Input('Batch and section', 'group', value: c?.section ?? '', hint: 'SP24-BAI A', required: true, maxLength: 60),
      Input('Room', 'room', value: c?.room ?? '', maxLength: 60),
      Select('Weekly meeting', 'day', {'': 'On demand', for (final (i, d) in longDays.indexed) '$i': d},
          value: '${slot?.day ?? ''}'),
      Input('Start time', 'time', value: slot?.time ?? '09:00', kind: 'time', required: true),
      if (c != null) ...[
        if (c.ids.isNotEmpty)
          Btn.small('Remove students', () => _dropStudents(a, c), icon: 'user-round-x', look: Look.secondary, full: true),
        Btn.small('View roster / edit names', () => _roster(a, c), icon: 'users-round', look: Look.secondary, full: true),
        Btn.text(c.archived ? 'Restore' : 'Archive course', () => _archive(a, c), icon: 'archive', full: true),
        Btn.text('Delete course', () => _deleteCourse(a, c), icon: 'trash-2', color: const Color(0xffb13943), full: true),
      ],
      if (batch.isNotEmpty)
        CardBox(child: Stacked([
          const B('Add a repeater'),
          const Small('Enter a registration number from any batch. For a new ID, include the name. '
              'This adds the student to this course only.'),
          Input('Registration number', 'extraRoll', hint: 'FA23-BAI-001', maxLength: 64),
          Input('Full name if new', 'extraName', maxLength: 100),
          Btn.small('Add to list', () => _addRepeater(a, f, choices), icon: 'plus', look: Look.secondary, full: true),
        ])),
      const B('Assigned students'),
      SelectAll(f, [for (var i = 0; i < choices.length; i++) 'p$i'], on: on),
      CardBox(child: Stacked([
        for (var i = choices.length - 1; i >= initial; i--) tick(i),
        for (var i = 0; i < initial; i++) tick(i),
      ])),
      if (batch.isNotEmpty)
        const Info('Changing the section resets the selection. Untick anyone who is not taking this course.')
      else ...[
        Btn.small('Choose CSV', () => pickFile((t) => f.set('roster', t)), icon: 'file-up', look: Look.secondary, full: true),
        Input('Add students by ID, Name', 'roster', hint: 'Student ID,Name', rows: 4),
      ],
      const Submit('Save assignment', icon: 'check'),
    ], (f) async {
      if (batch.isNotEmpty && (f['extraRoll']!.trim().isNotEmpty || f['extraName']!.trim().isNotEmpty)) {
        throw const AppError('Choose Add to list or clear the repeater fields.');
      }
      await saveCourse(a, c, batch, CourseForm(f['name']!, f['group']!, f['room']!, f['day']!, f['time']!), [
        for (final (i, x) in choices.indexed)
          if (f['p$i'] != null) x,
        if (batch.isEmpty && f['roster']!.trim().isNotEmpty)
          for (final x in readRoster(f['roster']!)) Candidate(x.name, x.roll, fromBatch: false),
      ]);
    });
  }

  Future<void> _addRepeater(Allocation a, FormModel f, List<Candidate> choices) async {
    adminOnly();
    final roll = f.value('extraRoll').trim().toUpperCase(), name = f.value('extraName').trim(), key = campusId(roll);
    final shown = sheet;
    if (key.isEmpty || !RegExp(r'^[A-Z0-9._ /-]+$').hasMatch(roll)) {
      throw const AppError('Enter a valid registration number.');
    }
    final student = (await campusCall('lookup', {'roll': roll}))['student'] as Json?;
    if (!identical(sheet, shown)) return;
    final old = a.register.people.values.where((x) => campusId(x.roll) == key).firstOrNull;
    final knownName = (student?['name'] as String?) ?? old?.name;
    if (knownName != null && name.isNotEmpty && knownName.toLowerCase() != name.toLowerCase()) {
      throw AppError('This ID belongs to $knownName. Check the number.');
    }
    if (knownName == null && name.isEmpty) throw const AppError('Enter the full name for this new ID.');
    var i = choices.indexWhere((x) => campusId(x.roll) == key);
    if (i < 0) {
      i = choices.length;
      final label = '${knownName ?? name} · $roll · Repeater';
      choices.add(Candidate(knownName ?? name, student?['roll'] ?? old?.roll ?? roll, //
          section: student?['section'] ?? '', batch: student?['batch'] ?? '', label: label, fromBatch: false));
    } else {
      f['p$i']!.checked = true;
      if (student != null) choices[i] = Candidate.campus(student);
    }
    f['extraRoll']!.text.clear();
    f['extraName']!.text.clear();
    f.changed();
    toast('Selected ${choices[i].name}');
  }

  void _archive(Allocation a, Course c) => ask(c.archived ? 'Restore course?' : 'Archive course?',
      'Keep all previous sessions and reports.', c.archived ? 'Restore' : 'Archive',
      () => saveAllocation(a, {'courses/${c.id}': jsonText({...c.json, 'archived': !c.archived})}));

  void _deleteCourse(Allocation a, Course c) {
    final n = a.register.sessions.values.where((s) => s.cid == c.id).length;
    ask('Delete course?', '${c.name} · ${c.section} · ${a.teacher.name}. '
        '${n == 0 ? 'It has no attendance sessions.' : 'Its $n attendance session${n == 1 ? '' : 's'} will also be deleted.'} '
        'This cannot be undone. Student profiles are kept. To keep attendance, archive the course instead.',
        'Delete course', () => deleteCourse(a, c), risk: true);
  }

  static const _coursesGo = 'Their attendance sessions are deleted too. This cannot be undone. Student profiles are kept. '
      'To keep attendance, archive the courses instead.';

  void _confirmCourses(Allocation a, List<Course> list) {
    final ids = {for (final c in list) c.id}, n = a.register.sessions.values.where((s) => ids.contains(s.cid)).length;
    askDelete('Delete ${counted(list.length, 'course')}?', [
      P('${a.teacher.name} · ${counted(list.length, 'course')} with ${counted(n, 'attendance session')}. $_coursesGo'),
    ], 'Delete ${counted(list.length, 'course')}', () => deleteCourses(a, list));
  }

  void _selectBatchCourses(List<(Account, Course)> list) => choose('Select courses', [
    for (final x in list) ('${x.$2.name} · ${x.$2.group.isEmpty ? 'All sections' : x.$2.group} · ${x.$1.name}', x),
  ], 'Delete selected', _confirmBatchCourses);

  void _confirmBatchCourses(List<(Account, Course)> list) {
    final of = <String, Set<String>>{};
    for (final (t, c) in list) {
      (of[t.user] ??= {}).add(c.id);
    }
    askDelete('Delete ${counted(list.length, 'course')}?', [
      P('${_batch.batch} · ${counted(list.length, 'course')} of ${counted(of.length, 'teacher')}. $_coursesGo'),
      if (of.length > 5) const Info('Keep the app open until it finishes.'),
    ], 'Delete ${counted(list.length, 'course')}', () => deleteCoursesOf(of));
  }

  void _confirmRoster(Allocation a, Course c, List<String> ids) => ask('Remove ${counted(ids.length, 'student')}?',
      '${c.name} · ${c.section}. They will not be in new classes. Classes already started or finished keep them. You can add them again later.',
      'Remove from course', () => removeFromCourse(a, c, ids.toSet()), risk: true);

  /// For students who dropped the course.
  void _dropStudents(Allocation a, Course c) => choose('Remove from ${c.name}', [
    for (final p in a.register.roster(c)) ('${p.name} · ${p.roll}', p.id),
  ], 'Remove selected', (ids) => _confirmRoster(a, c, ids));

  void _roster(Allocation a, Course c) {
    adminOnly();
    panel(c.name, () => [
      const Info('Edits apply to this teacher’s shared profile. For campus profiles, correct the central name first '
          'and save each affected assignment.'),
      ListBox([
        for (final p in a.register.roster(c)) ActionRow(p.name, p.roll, 'pencil', () => _editAssigned(a, c, p)),
      ]),
      BulkButtons(c.ids.length, verb: 'Remove', select: () => _dropStudents(a, c), all: () => _confirmRoster(a, c, c.ids)),
    ]);
  }

  void _editAssigned(Allocation a, Course c, Person x) {
    adminOnly();
    dialog(x.roll, (_) => [
      Input('Name', 'name', value: x.name, required: true, maxLength: 100),
      if (!online)
        Btn.small('Enroll on device', () => _deviceFace(a, x), icon: 'scan-face', look: Look.secondary, full: true),
      if (x.face != null) Tick('Remove old register template', 'remove'),
      const Submit('Save name'),
      Btn.text('Remove from course', () => _confirmRoster(a, c, [x.id]), icon: 'user-round-x',
          color: const Color(0xffb13943), full: true),
    ], (f) async {
      final name = f['name']!.trim();
      if (name.isEmpty) throw const AppError('Enter a name.');
      final p = {...x.json, 'name': name};
      if (f['remove'] != null) {
        p
          ..remove('face')
          ..remove('consent');
      }
      await saveAllocation(a, {'people/${x.id}': jsonText(p)});
    });
  }

  void _deviceFace(Allocation a, Person x) => dialog('Enroll on device', (_) => [
    campusConsent(),
    const Submit('Open camera'),
  ], (_) => scanner.launch(
      ScanJob(mode: 'enroll', front: true, central: true, profile: x.json, pid: x.id, allocation: a)));
}

