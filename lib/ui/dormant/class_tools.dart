import 'package:flutter/widgets.dart' hide Text;

import '../../app/app.dart';
import '../../domain/csv.dart';
import '../forms.dart';
import '../screens/batches.dart';
import '../screens/classes.dart';
import '../screens/reports.dart';
import '../sheets.dart';
import '../widgets.dart';

/// Class and roster tools that version 6.3 keeps in its source but no longer opens: it removes
/// their buttons for teachers, and administrators cannot reach the pages that hold them.
/// They are carried over unchanged and, as in the original, nothing links to them.
List<Widget> directoryPage(BuildContext context) {
  final app = context.app, list = app.db.peopleList;
  final shown = list.where((p) => looksLike(p, app.page.query)).toList();
  return [
    Head('Student directory', end: Circle('user-round-plus', app.studentForm, 'Register student')),
    const Info('One student ID can belong to several classes. Face enrollment is optional.', icon: 'contact-round').mb,
    SearchBox('Search by name or ID', value: app.page.query, onChanged: (v) {
      app.page.query = v;
      app.touch();
    }),
    section('${list.length} students', Btn.text('Register', app.studentForm, icon: 'plus')),
    ListBox([
      for (final p in shown) StudentItem(p),
      if (shown.isEmpty && list.isNotEmpty) ListItem.text('No students found.'),
    ]),
    if (list.isEmpty)
      const Empty('users-round', 'No registered students', 'Add a student here or import a roster inside a class.'),
  ];
}

extension ClassTools on App {
  void courseMenu(String id) {
    adminOnly();
    final c = db.courses[id]!;
    panel('Class options', () => [
      ListBox([
        ActionRow('Edit class', 'Name, room, times', 'pencil', () => classForm(id)),
        ActionRow('Export roster', 'CSV with student ID and name', 'file-down', () => _exportRoster(c), tone: Tone.blue),
        ActionRow(c.archived ? 'Restore class' : 'Archive class', 'Keep saved attendance and reports', 'archive',
            () => archiveClass(id), tone: Tone.amber),
        if (!db.sessions.values.any((s) => s.cid == id))
          ActionRow('Delete empty register', 'Remove class only', 'trash-2', () => _deleteClass(id), tone: Tone.red),
      ]),
    ]);
  }

  void classForm([String? id]) {
    adminOnly();
    final old = db.courses[id], slots = [...?old?.slots];
    var colour = old?.colour ?? colours[db.courseList().length % 6];
    dialog(id != null ? 'Edit class' : 'New class', (f) => [
      Input('Class or subject', 'name', value: old?.name ?? '', hint: 'e.g. Artificial Intelligence', required: true,
          maxLength: 80),
      Columns([
        Input('Semester / section', 'section', value: old?.section ?? '', hint: 'AI-6 · A', maxLength: 45),
        Input('Room', 'room', value: old?.room ?? '', hint: 'Lab 2', maxLength: 40),
      ]),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const B('Class colour').pad(bottom: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in colours)
            Press(
              onTap: () {
                colour = c;
                f.changed();
              },
              label: c,
              selected: c == colour,
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Tone.course(c).back,
                  shape: BoxShape.circle,
                  border: Border.all(width: hair(2), color: c == colour ? Tone.course(c).text : const Color(0x00000000)),
                ),
                child: c == colour ? Ico('check', color: Tone.course(c).text) : null,
              ),
            ),
        ]),
      ]),
      CardBox(child: Stacked([
        const H3('Weekly timetable'),
        Stacked(gap: 6, [
          if (slots.isEmpty) const Small('Optional. You can start an unscheduled session anytime.'),
          for (final x in slots.toList())
            Line(B('${days[x.day]} · ${timeText(x.time)}'), Circle('x', () {
              slots.remove(x);
              f.changed();
            }, 'Remove time')),
        ]),
        Row(crossAxisAlignment: CrossAxisAlignment.end, spacing: 8, children: [
          Expanded(child: Select('Day', 'day', {for (final (i, d) in days.indexed) '$i': d},
              value: '${weekday(clockSource())}')),
          Expanded(child: Input('Start time', 'time', value: '09:00', kind: 'time')),
          Circle('plus', () => _addSlot(f, slots), 'Add weekly time').pad(bottom: 4),
        ]),
        const Small('Tap + to add each weekly meeting.'),
      ])),
      Submit(id != null ? 'Save changes' : 'Create class', icon: 'check'),
    ], (f) async {
      final name = f['name']!.trim(), group = f['section']!.trim();
      if (name.isEmpty) throw const AppError('Enter a class name.');
      if (db.courseList().any((k) => k.id != id && k.name.toLowerCase() == name.toLowerCase() && //
          k.section.toLowerCase() == group.toLowerCase())) {
        throw const AppError('Use a different section or class name.');
      }
      final c = db.courses[id] ?? Course(<String, dynamic>{'id': uid(), 'ids': <String>[]});
      db.courses[c.id] = c;
      c.json.addAll({'name': name, 'section': group, 'room': f['room']!.trim(), 'grace': 0, 'colour': colour, //
          'slots': slots});
      await save();
      id != null ? render(preserve: true) : go(Place('course', id: c.id));
      toast(id != null ? 'Class updated' : 'Class created');
    });
  }

  void _addSlot(FormModel f, List<Slot> slots) {
    final day = int.parse(f.value('day')), time = f.value('time');
    if (!validTime(time)) throw const AppError('Choose a time.');
    if (slots.any((x) => x.day == day && x.time == time)) throw const AppError('This time is already scheduled.');
    slots
      ..add(Slot(<String, dynamic>{'day': day, 'time': time}))
      ..sort((a, b) {
        final c = (a.day + 6) % 7 - (b.day + 6) % 7;
        return c != 0 ? c : a.time.compareTo(b.time);
      });
    f.changed();
  }

  Future<void> _exportRoster(Course c) async {
    saveCsv('roster', [
      ['Student ID', 'Name'],
      for (final p in db.roster(c)) [p.roll, p.name],
    ]).ignore();
    closeSheet();
  }

  void _deleteClass(String id) =>
      ask('Delete this class?', 'Student profiles will stay in your directory.', 'Delete class', () async {
        if (db.sessions.values.any((s) => s.cid == id)) throw const AppError('Archive a class with sessions.');
        db.courses.remove(id);
        await save();
        tab('classes');
      }, risk: true);

  void archiveClass(String id) {
    adminOnly();
    final c = db.courses[id]!;
    if (openSessions(id).isNotEmpty) throw const AppError('Finish open sessions first.');
    ask(c.archived ? 'Restore this class?' : 'Archive this class?',
        c.archived
            ? 'It will return to your active timetable.'
            : 'This hides it from the timetable. Reports and history stay available.',
        c.archived ? 'Restore' : 'Archive', () async {
      final c = db.courses[id]!, archived = !c.archived;
      c.json['archived'] = archived;
      await save();
      go(Place('classes', archived: archived), reset: true);
    });
  }

  void addPeople(String id) {
    adminOnly();
    panel('Add students', () => [
      ListBox([
        if (online)
          ActionRow('Campus directory', 'Choose a batch, section or student', 'landmark', () => openBatches(id)),
        ActionRow('New student', 'Name, ID and optional face', 'user-round-plus', () => studentForm(cid: id)),
        ActionRow('From directory', 'Select students or copy a class roster', 'users-round', () => _choosePeople(id),
            tone: Tone.violet),
        ActionRow('Import CSV or paste', 'One student ID and name per row', 'file-spreadsheet', () => _importRoster(id),
            tone: Tone.blue),
      ]),
      const P('New students join future sessions. Existing session lists stay unchanged.').mt,
    ]);
  }

  void _choosePeople(String id) {
    final c = db.courses[id]!, available = db.peopleList.where((p) => !c.ids.contains(p.id)).toList();
    if (available.isEmpty) return toast('Everyone in the directory is already in this class.');
    var query = '';
    // Hidden students keep their tick, so choices are remembered here.
    final picked = <String>{};
    dialog('From directory', (f) {
      final source = db.courses[f.value('source')];
      final shown = available
          .where((p) => (source == null || source.ids.contains(p.id)) && looksLike(p, query))
          .toList();
      return [
        Select('Filter by class', 'source', {
          '': 'All students',
          for (final k in db.allCourses)
            if (k.id != id) k.id: k.title,
        }),
        SearchBox('Search students', onChanged: (v) {
          query = v;
          f.changed();
        }),
        Btn.text('Select all shown', () {
          for (final p in shown) {
            picked.add(p.id);
            f[p.id]?.checked = true;
          }
          f.changed();
        }, full: true),
        CardBox(child: Stacked(gap: 6, [
          for (final p in shown)
            Tick('${p.name} · ${p.roll}', p.id, on: picked.contains(p.id),
                onChanged: (on) => on ? picked.add(p.id) : picked.remove(p.id)),
        ])),
        const Submit('Add selected', icon: 'check'),
      ];
    }, (_) async {
      if (picked.isEmpty) throw const AppError('Select one or more students.');
      final c = db.courses[id]!;
      c.ids = [...c.ids, for (final p in available) if (picked.contains(p.id)) p.id];
      await save();
      render();
      toast('${picked.length} students added');
    });
  }

  void studentForm({String? cid, String? id}) {
    adminOnly();
    final old = db.people[id];
    dialog(id != null ? 'Edit student' : 'New student', (_) => [
      Input('Full name', 'name', value: old?.name ?? '', hint: 'Student name', required: true, maxLength: 100),
      Input('Student ID or roll number', 'roll', value: old?.roll ?? '', hint: 'e.g. BAI-001', required: true,
          maxLength: 64),
      if (cid == null && id == null)
        Select('Add to class', 'cid', {'': 'Directory only', for (final c in db.courseList()) c.id: classLabel(c)}),
      if (id != null)
        const Info('Changes apply to every class and past register.')
      else
        Tick('Set up face recognition after saving', 'enroll'),
      Submit(id != null ? 'Save changes' : 'Save student', icon: 'check'),
    ], (f) async {
      final c = db.courses[cid ?? f['cid']], roll = f['roll']!.trim(), name = f['name']!.trim();
      if (name.isEmpty || roll.isEmpty) throw const AppError('Enter a name and ID.');
      if (db.people.values.any((k) => k.id != id && campusId(k.roll) == campusId(roll))) {
        throw const AppError('That ID exists. Add this student from the directory.');
      }
      final p = db.people[id] ?? Person(<String, dynamic>{'id': uid()});
      if (id == null) {
        db.people[p.id] = p;
        if (c != null) c.ids = [...c.ids, p.id];
      }
      p.json.addAll({'name': name, 'roll': roll});
      await save();
      page.query = '';
      render(preserve: true);
      toast('Student saved');
      if (f['enroll'] != null) await enrollFace(p.id);
    });
  }

  void _importRoster(String id) {
    final target = db.courses[id];
    if (target == null || target.archived) throw const AppError('Select an active class.');
    dialog('Import roster', (f) => [
      CardBox(child: Blocks([const Small('Import only into'), H3(target.title)])),
      const P('Paste two columns or choose a CSV file. Include a header for any order. '
          'Existing IDs with matching names are reused.'),
      Columns([
        Btn.small('Choose file', () => pickFile((t) => f.set('roster', t)), icon: 'file-up', look: Look.secondary,
            full: true),
        Btn.small('Template', () => saveCsv('template', [['Student ID', 'Name']]), icon: 'file-down',
            look: Look.secondary, full: true),
      ]),
      Input('Student ID, Name', 'roster', hint: 'Student ID,Name\nBAI-001,Ali Khan\nBAI-002,Noor Ali', required: true,
          rows: 6),
      const Submit('Review roster', icon: 'arrow-right'),
    ], (f) {
      final rows = readRoster(f['roster']!), c = db.courses[id]!;
      final known = {for (final p in db.people.values) campusId(p.roll): p};
      final add = <Person>[];
      var fresh = 0;
      for (final x in rows) {
        final old = known[campusId(x.roll)];
        if (old != null && old.name.toLowerCase() != x.name.toLowerCase()) {
          throw AppError('ID ${x.roll} belongs to ${old.name}. Check the file.');
        }
        if (old != null && c.ids.contains(old.id)) continue;
        if (old == null) fresh++;
        add.add(old ?? Person(<String, dynamic>{'roll': x.roll, 'name': x.name, 'id': uid()}));
      }
      if (add.isEmpty) throw const AppError('All students are already in this class.');
      dialog('Review roster', (_) => [
        H3(c.title),
        P('$fresh new profiles · ${add.length - fresh} from the directory · ${rows.length - add.length} already in class'),
        ListBox([for (final p in add.take(12)) ListItem([B(p.name).pad(bottom: 3), Small(p.roll)])]),
        if (add.length > 12) Small('And ${add.length - 12} more'),
        Submit('Add ${add.length} students', icon: 'check'),
      ], (_) async {
        final c = db.courses[id];
        if (c == null || c.archived) throw const AppError('Class changed. Open the roster again.');
        c.ids = {...c.ids, ...add.map((p) => p.id)}.toList();
        for (final p in add) {
          db.people.putIfAbsent(p.id, () => p);
        }
        await save();
        page.query = '';
        render();
        toast('Added ${add.length} to ${c.title}');
      });
    });
  }

  void withdraw(String cid, String id) => ask('Remove from class?', 'The student stays in the directory and earlier '
      'sessions. Future sessions will exclude them.', 'Remove', () async {
    adminOnly();
    final c = db.courses[cid]!;
    c.ids = c.ids.where((x) => x != id).toList();
    await save();
    go(Place('course', id: cid), reset: true);
  }, risk: true);

  void removeFace(String id) => ask('Delete face template?',
      'Future scans will no longer match this student. Attendance records will remain.', 'Delete template', () async {
    adminOnly();
    db.people[id]!.json
      ..remove('face')
      ..remove('consent');
    await save();
    render(preserve: true);
  }, risk: true);

  void deletePerson(String id) => ask('Delete student permanently?', 'This removes their face, directory entry and '
      'individual attendance from every session. Class totals will change. To preserve history, remove them from the '
      'class instead.', 'Delete student', () async {
    adminOnly();
    final p = db.people[id]!;
    for (final c in db.courses.values) {
      c.ids = c.ids.where((x) => x != id).toList();
    }
    for (final s in db.sessions.values.where((s) => s.ids.contains(id)).toList()) {
      s.json['ids'] = s.ids.where((x) => x != id).toList();
      s.marks.remove(id);
      s.json['log'] = s.log.where((e) => !(e['msg'] as String).startsWith('${p.roll} · ')).toList();
      event(s, 'One student profile deleted');
    }
    db.people.remove(id);
    await save();
    go(Place('directory'), reset: true);
  }, risk: true);

  void enrollmentList(String cid) {
    adminOnly();
    final group = db.roster(db.courses[cid]!), left = group.where((p) => !enrolled(p)).toList();
    final done = group.length - left.length;
    panel('Face enrollment', () => [
      Stacked([
        CardBox(child: Blocks([
          B('$done of ${group.length} enrolled'),
          Progress([((pct(done, group.length) ?? 0).toDouble(), const Color(0xff00947d))]).mt,
        ])),
        const P('Choose a student, confirm permission and follow the guided circle. '
            'You can take attendance manually for students who opt out.'),
        if (left.isEmpty)
          const Info('All faces are ready for student mode.', icon: 'check-check')
        else
          ListBox([for (final p in left) ListItem.text('${p.name} · ${p.roll}')]),
        Btn('Back to class', closeSheet, icon: 'arrow-left', look: Look.secondary, full: true),
      ]),
    ]);
  }

  Future<void> enrollFace(String id) async {
    adminOnly();
    final p = db.people[id]!;
    if (online) {
      await refreshFaces();
      final x = campusStates[id] as Json?;
      if (x == null || x['blocked'] == true) {
        return toast('Ask the administrator to approve this ID and grant batch access.');
      }
      if (x['ready'] == true) return toast('Already enrolled for campus attendance.');
      if (x['enroll'] != true) return toast('Ask the administrator for enrollment access.');
      return centralCamera(x, id);
    }
    dialog('Enroll face', (_) => [
      Row(spacing: 12, children: [
        Avatar(p.name),
        Flexible(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [H3(p.name), Small(p.roll)])),
      ]),
      const P('Look forward, then slowly trace a small circle with your nose. Move slowly in either direction. '
          'The camera captures each new angle automatically. Follow the gold dot for any missing angles, then return '
          'to center. Keep the phone still. Numerical face templates are saved on this device. '
          'You can delete them from the student profile at any time.'),
      const Info('Use manual attendance if permission is missing. A photo can fool face matching.', icon: 'shield-check',
          tone: Tone.amber),
      Tick('I have permission to enroll this student for attendance and have explained how to remove the template.',
          'consent', required: true),
      const Submit('Open camera', icon: 'camera'),
    ], (_) => scanner.launch(ScanJob(mode: 'enroll', front: true, pid: id)));
  }

  /// Copies students of an open campus batch into the teacher's own class.
  void joinBatch([int? index]) {
    final b = page.batch!, c = db.courses[page.cid]!;
    final rows = index != null ? [b.items[index]] : b.items.where((x) => b.sec.isEmpty || x['section'] == b.sec).toList();
    ask('Add to ${c.title}?', '${index != null ? rows[0]['name'] : '${rows.length} students from ${b.batch}'} · '
        'Future sessions only.', 'Add to class', () async {
      adminOnly();
      final c = db.courses[page.cid];
      if (c == null || c.archived) throw const AppError('Reopen the active class.');
      final known = {for (final p in db.people.values) campusId(p.roll): p};
      final add = [
        for (final x in rows)
          () {
            final old = known[campusId(x['roll'])];
            if (old != null && old.name.trim().toLowerCase() != (x['name'] as String).trim().toLowerCase()) {
              throw AppError('Check the name for ${x['roll']} in your register.');
            }
            return old ?? Person(<String, dynamic>{'id': uid(), 'name': x['name'], 'roll': x['roll']});
          }(),
      ];
      for (final p in add) {
        db.people[p.id] = p;
      }
      c.ids = {...c.ids, ...add.map((p) => p.id)}.toList();
      await save();
      await refreshFaces();
      while (stack.isNotEmpty && stack.last.name == 'batches') {
        stack.removeLast();
      }
      page = stack.isEmpty ? Place('course', id: c.id) : stack.removeLast();
      render();
      toast('Roster updated');
    });
  }

  /// Gives a teacher direct access to a batch. Saving an assignment does this in 6.3.
  void batchAccess() {
    if (accounts.isEmpty) return toast('Create a teacher first.');
    final rights = page.batch!.rights;
    String level(String user) => rights['@$user'] as String? ?? 'none';
    dialog('Access · ${page.batch!.batch}', (f) => [
      Select('Teacher', 'user', {for (final x in accounts) x.user: '${x.name} · @${x.user}'},
          onChanged: (user) => f.set('level', level(user))),
      Select('Permissions', 'level', const {
        'none': 'No access',
        'roster': 'Roster and attendance',
        'enroll': 'Roster, attendance and initial enrollment',
      }, value: level(accounts.first.user)),
      const Info('Only an administrator may replace or remove a campus face.'),
      const Submit('Save permissions'),
    ], (f) async {
      await campusCall('grant', f);
      await reloadBatch();
    });
  }
}
