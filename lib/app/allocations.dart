part of 'app.dart';

/// One teacher's register, opened by the administrator to assign courses and students.
class Allocation {
  Allocation(this.owner, this.batch, this.data, this.teacher, this.subject)
    : register = Register.fromRows((data['rows'] as Json?) ?? {});
  final String owner, batch, subject;
  final Json data;
  final Account teacher;
  final Register register;

  List<Course> get courses => register.courses.values.where((c) => batch.isEmpty || c.batch == batch).toList();
}

/// A student who can be put on a course: from the campus batch, the old roster or typed in.
class Candidate {
  Candidate(this.name, this.roll, {this.section = '', this.batch = '', this.label, required this.fromBatch});
  Candidate.campus(Json x, {this.fromBatch = true})
    : name = x['name'],
      roll = x['roll'],
      section = x['section'] ?? '',
      batch = x['batch'] ?? '',
      label = null;
  final String name, roll, section, batch;
  final String? label;
  final bool fromBatch;
}

class CourseForm {
  const CourseForm(this.name, this.group, this.room, this.day, this.time);
  final String name, group, room, day, time;
}

/// Roster and course management. Every edit uses the administrator's own token
/// and the target teacher's revision.
extension Allocations on App {
  Future<Allocation> allocation(String owner, [String batch = '', String subject = '']) async {
    adminOnly();
    return Allocation(owner, batch, await rpc('inspect', {'owner': owner}), teacher(owner)!, subject);
  }

  Future<void> saveAllocation(Allocation a, Map<String, String?> diff,
      {String done = 'Assignment saved · Existing sessions preserved'}) async {
    await _commitTo(a, diff);
    closeSheet();
    await reloadAdmin();
    toast(done);
  }

  Future<void> _commitTo(Allocation a, Map<String, String?> diff) async {
    adminOnly();
    if ((a.data['rows'] as Json?)?['prefs'] == null) {
      diff['prefs'] = jsonEncode({...freshPrefs(), 'name': a.teacher.name});
    }
    await rpc('commit', {'owner': a.owner, 'revision': (a.data['me'] as Json)['revision'], 'diff': diff});
  }

  /// Reads the register of every teacher who has courses, a few at a time, for lists and reports only.
  /// Registers that have not changed since the last time are not fetched again. [found] gets the
  /// teacher's place in the list; the register is null when it could not be read. [only] leaves teachers out.
  Future<void> eachRegister(void Function(int index, Account teacher, Register? register) found, //
      {required bool Function() stop, Set<String> first = const {}, bool Function(Account t)? only}) async {
    adminOnly();
    setAccounts(await rpc('home'));
    final list = accounts.indexed.where((e) => only?.call(e.$2) ?? e.$2.classes > 0).toList();
    final waiting = [...list.where((e) => first.contains(e.$2.user)), ...list.where((e) => !first.contains(e.$2.user))];
    var next = 0;
    Future<void> worker() async {
      while (next < waiting.length && unlocked && !stop()) {
        final (i, t) = waiting[next++];
        final stamp = '${t.json['created']}/${t.json['revision']}', known = _loaded[t.user];
        Register? register = known?.$1 == stamp ? known!.$2 : null;
        for (var tries = 0; register == null && tries < 2 && unlocked && !stop(); tries++) {
          try {
            final data = await rpc('inspect', {'owner': t.user});
            register = Register.fromRows((data['rows'] as Json?) ?? {});
            _loaded[t.user] = ('${t.json['created']}/${(data['me'] as Json)['revision']}', register);
          } on AppError {
            continue;
          }
        }
        if (unlocked && !stop()) found(i, t, register);
      }
    }

    await Future.wait([for (var n = 0; n < 6; n++) worker()]);
  }

  /// Teachers whom the timetable gives a course in [batch]. Only used to look there first.
  Future<Set<String>> likelyTeachers(String batch) async {
    try {
      return {
        for (final t in (await readTimetable(Timetable.fall2026)).teachers)
          if ((t['courses'] as List).any((c) => (c as Json)['batch'] == batch)) ...[
            t['user'] as String, ...((t['existing'] as List?) ?? const []).cast<String>(), //
          ],
      };
    } catch (_) {
      return {};
    }
  }

  /// Students in the campus directory or on an active course, each counted once. The server opens
  /// every register in one request and gives up when there are many teachers, so then the app
  /// collects the same IDs in small requests.
  Future<int> campusHeadcount() async {
    try {
      return ((await rpc('directory', {'cmd': 'headcount'}))['total'] as num).toInt();
    } on AppError {
      if (!unlocked) rethrow;
    }
    final seen = <String>{}, counts = (await rpc('directory', {'cmd': 'catalog'}))['counts'] as Json;
    for (final b in counts.keys.where((b) => (counts[b] as num) > 0)) {
      final items = (await rpc('directory', {'cmd': 'list', 'batch': b}))['items'] as List;
      seen.addAll(items.cast<Json>().map((x) => campusId(x['roll'])));
    }
    for (final t in accounts.where((t) => t.people > 0 && t.classes > 0)) {
      final reg = Register.fromRows((await rpc('inspect', {'owner': t.user}))['rows'] as Json);
      for (final c in reg.courses.values.where((c) => !c.archived)) {
        seen.addAll(c.ids.map((id) => campusId(reg.people[id]!.roll)));
      }
    }
    return seen.length;
  }

  /// Removes a course with its sessions. Student profiles stay in the teacher's register.
  Future<void> deleteCourse(Allocation a, Course c) => deleteCourses(a, [c]);

  Future<void> deleteCourses(Allocation a, List<Course> list) =>
      saveAllocation(a, _without(a, {for (final c in list) c.id}),
          done: list.length == 1 ? 'Course deleted' : '${list.length} courses deleted');

  Map<String, String?> _without(Allocation a, Set<String> courses) => {
    for (final s in a.register.sessions.values)
      if (courses.contains(s.cid)) 'sessions/${s.id}': null,
    for (final id in courses)
      if (a.register.courses.containsKey(id)) 'courses/$id': null,
  };

  /// Deletes courses of several teachers. Each register is read again first, so nothing newer is lost.
  Future<void> deleteCoursesOf(Map<String, Set<String>> courses) => _oneByOne(courses.keys.toList(), 'teacher', (user) async {
    final a = await allocation(user), diff = _without(a, courses[user]!);
    if (diff.isNotEmpty) await _commitTo(a, diff);
  }, done: 'Courses deleted');

  /// Takes students off a course. Their profiles and finished sessions stay.
  Future<void> removeFromCourse(Allocation a, Course c, Set<String> ids) => saveAllocation(a, {
    'courses/${c.id}': jsonEncode({...c.json, 'ids': [for (final id in c.ids) if (!ids.contains(id)) id]}),
  }, done: ids.length == 1 ? 'Student removed from the course' : '${ids.length} students removed from the course');

  Future<void> removeFaces(List<String> rolls) =>
      _oneByOne(rolls, 'face', (roll) => campusCall('remove', {'roll': roll}), done: 'Faces removed', reload: false);

  /// Runs one request after another. When one fails, the rest is left alone and the message says how far it came.
  Future<void> _oneByOne(List<String> items, String what, Future<void> Function(String) run, //
      {required String done, bool reload = true}) async {
    adminOnly();
    final stamp = generation;
    for (final (i, x) in items.indexed) {
      if (!unlocked || stamp != generation) return;
      if (items.length > 1) toast('Working · ${i + 1} of ${items.length}');
      try {
        await run(x);
      } on AppError catch (e) {
        if (!unlocked || stamp != generation) return;
        if (i > 0 && reload) setAccounts(await rpc('home'));
        throw AppError(i == 0 ? e.message : 'Stopped after $i of ${items.length} ${what}s. ${e.message}', e.code);
      }
    }
    if (reload) await reloadAdmin();
    closeSheet();
    toast(done);
  }

  /// Removes accounts of students. Their attendance stays in the registers.
  Future<void> deleteAccounts(List<String> users) =>
      _oneByOne(users, 'sign-in', (user) => rpc('remove', {'user': user}), done: 'Sign-ins deleted', reload: false);

  /// Removes students from the open batch, with their faces and sign-ins. Attendance in registers stays.
  Future<void> deleteStudents(List<String> rolls) => _oneByOne([
    for (var i = 0; i < rolls.length; i += 40) '$i',
  ], 'group', (i) => campusCall('delete', {'rolls': rolls.skip(int.parse(i)).take(40).toList()}),
      done: rolls.length == 1 ? 'Student deleted' : '${rolls.length} students deleted', reload: false);

  /// Removes a teacher with all records. An earlier campus server cannot remove an account, so there
  /// sign-in is blocked first and the emptied account stays in the list as disabled.
  Future<void> deleteTeachers(List<String> users) => _oneByOne(users, 'teacher', _eraseTeacher,
      done: !modern ? 'Records deleted · Sign-in blocked' : users.length == 1 ? 'Teacher deleted' : '${users.length} teachers deleted');

  Future<void> _eraseTeacher(String user) async {
    if (modern) return setAccounts(await rpc('remove', {'user': user}));
    if (teacher(user)!.active) setAccounts(await rpc('status', {'user': user, 'active': false}));
    final data = await rpc('inspect', {'owner': user}), rows = (data['rows'] as Json?) ?? {};
    if (rows.isNotEmpty) {
      await rpc('commit', {
        'owner': user, 'revision': (data['me'] as Json)['revision'], 'diff': {for (final k in rows.keys) k: null}, //
      });
    }
  }

  Future<void> saveCourse(Allocation a, Course? c, String batch, CourseForm f, List<Candidate> selected) async {
    if (f.name.trim().isEmpty) throw const AppError('Enter a course name.');
    final ids = <String>[], old = (c?.json['slots'] as List?) ?? const [];
    final course = <String, dynamic>{
      ...(c?.json ?? {'id': uid(), 'colour': 'teal'}),
      'name': f.name.trim(), 'batch': batch, 'group': f.group, //
      'section': [batch, f.group].where((x) => x.isNotEmpty).join(' · '),
      'room': f.room.trim(), 'grace': 0, 'ids': ids,
      'slots': [
        if (f.day.isNotEmpty) {'day': int.parse(f.day), 'time': f.time},
        ...old.skip(1),
      ],
    };
    final diff = <String, String?>{}, known = {for (final p in a.register.people.values) campusId(p.roll): p};
    for (final x in selected) {
      final key = campusId(x.roll), before = known[key];
      if (before != null && batch.isEmpty && before.name.toLowerCase() != x.name.toLowerCase()) {
        throw AppError('Review the existing name for ${x.roll}');
      }
      final profile = Person({...(before?.json ?? {'id': uid()}), 'roll': x.roll, 'name': x.name});
      known[key] = profile;
      if (before == null || before.name != profile.name || before.roll != profile.roll) {
        diff['people/${profile.id}'] = jsonEncode(profile);
      }
      if (!ids.contains(profile.id)) ids.add(profile.id);
    }
    if (batch.isNotEmpty) {
      for (final key in {batch, ...selected.map((x) => x.batch).where((b) => b.isNotEmpty)}) {
        await campusCall('grant', {'batch': key, 'user': a.owner, 'level': 'roster'});
      }
    }
    diff['courses/${course['id']}'] = jsonEncode(course);
    await saveAllocation(a, diff);
  }

  /// Saves a face for a register that stays on this device, after checking every teacher's register.
  Future<void> saveDeviceFace(
    Allocation a, String pid, Json profile, List<List<double>> pair, bool Function() current) async {
    for (final t in accounts) {
      final register = Register.fromRows((await rpc('inspect', {'owner': t.user}))['rows'] as Json);
      for (final x in register.people.values) {
        if (x.face != null && campusId(x.roll) != campusId(profile['roll']) && similarPair(pair, x.face!)) {
          throw AppError('Possible duplicate: ${x.name} · ${x.roll}. Check ID before saving.');
        }
      }
    }
    if (!current()) return;
    await saveAllocation(a, {'people/$pid': jsonEncode({...profile, 'face': pair, 'consent': today()})});
    goBack();
  }
}

String jsonText(Object value) => jsonEncode(value);
