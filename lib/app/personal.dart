part of 'app.dart';

/// The student's own record, the campus area and class reminders.
extension Personal on App {
  /// Loads a few teachers per request, because one request for all of them is too much for the server.
  Future<void> loadOwn() async {
    final stamp = generation, found = <OwnCourse>[];
    ownError = '';
    try {
      String? after;
      do {
        final reply = await rpc('mine', {'after': ?after});
        found.addAll([for (final x in reply['items'] as List) OwnCourse(x as Json)]);
        after = reply['next'] as String?;
      } while (after != null);
      own = found..sort((a, b) => a.active == b.active ? natural(a.name, b.name) : a.active ? -1 : 1);
      unawaited(updateReminders());
    } catch (e) {
      if (stamp != generation) return;
      ownError = messageOf(e);
    }
    if (stamp == generation) touch();
  }

  /// Where the phone is when an area is set, or an error when it is not inside. The administrator is not limited.
  Future<Json?> requireCampus() async {
    if (area == null || !isTeacher) return null;
    final at = await device.locate();
    requireOnCampus(area, at);
    return at;
  }

  Future<void> saveArea(Json? place) async {
    adminOnly();
    showStaff(await rpc('place', {'place': place}));
    toast(place == null ? 'Attendance is allowed anywhere' : 'Campus area saved');
  }

  List<Json> get _reminders => me!.isStudent
      ? classReminders([for (final c in own ?? const <OwnCourse>[]) if (c.active) (c.name, c.room, c.slots)], [
          for (final c in own ?? const <OwnCourse>[])
            if (c.active && const [Risk.low, Risk.risk].contains(c.outlook.level)) '${c.name} ${rateLabel(c.outlook.rate)}',
        ])
      : classReminders([for (final c in db.courseList()) (c.title, c.room, c.slots)]);

  /// Keeps the phone's reminders equal to the timetable just loaded.
  Future<void> updateReminders() async {
    if (!device.reminding || me == null || (me!.isStudent && own == null)) return;
    final items = _reminders, text = jsonEncode(items);
    if (text == _reminded) return;
    _reminded = text;
    await device.remind(items).catchError((_) => false);
  }

  Future<void> switchReminders() async {
    final on = !device.reminding;
    if (on && me!.isStudent && own == null) throw const AppError('Wait until your courses have loaded.');
    final allowed = await device.remind(on ? _reminders : null);
    _reminded = '';
    if (on && !allowed) throw const AppError('Notifications are off for FaceAttend. Allow them in the phone’s settings, then try again.');
    toast(on ? 'You will be reminded 10 minutes before each class' : 'Class reminders are off');
  }

  /// Creates sign-ins for students and gives back the first password of each. A student who
  /// already has one gets a new password.
  Future<List<({String roll, String name, String password})>> studentLogins(List<Json> students) async {
    adminOnly();
    final known = {for (final x in await studentAccounts()) x['user']};
    final out = <({String roll, String name, String password})>[], stamp = generation;
    for (final (i, x) in students.indexed) {
      if (stamp != generation) break;
      toast('Working · ${i + 1} of ${students.length}');
      final password = firstPassword(), user = studentUser(x['roll'] as String);
      try {
        await rpc(known.contains(user) ? 'reset' : 'create',
            {'user': user, 'name': x['name'], 'role': 'student', 'password': password});
      } on AppError catch (e) {
        // Passwords already set are shown only once, so they must not be lost to a later error.
        if (out.isEmpty) rethrow;
        toast('Stopped after $i of ${students.length}. ${e.message}');
        return out;
      }
      out.add((roll: x['roll'], name: x['name'], password: password));
    }
    toast('');
    return out;
  }

  /// Every student of the campus list and of the teachers' registers, once, under the class of their registration number.
  Future<Map<String, List<Json>>> studentsByClass() async {
    adminOnly();
    final found = <String, Json>{};
    void add(String roll, String name, [String batch = '']) =>
        found.putIfAbsent(campusId(roll), () => {'roll': roll, 'name': name, 'class': classOf(roll, batch)});
    if (online) {
      final counts = (await rpc('directory', {'cmd': 'catalog'}))['counts'] as Json;
      for (final b in counts.keys.where((b) => (counts[b] as num) > 0)) {
        for (final x in ((await rpc('directory', {'cmd': 'list', 'batch': b}))['items'] as List).cast<Json>()) {
          add(x['roll'], x['name'], b);
        }
      }
    }
    var missed = false;
    await eachRegister((_, _, register) {
      missed |= register == null;
      for (final p in register?.peopleList ?? const <Person>[]) {
        add(p.roll, p.name);
      }
    }, stop: () => false, only: (t) => t.people > 0);
    if (missed) throw const AppError('Some classes could not be read. Try again.');
    return byClass(found.values, (x) => x['class']);
  }

  Future<List<Json>> studentAccounts() async => ((await rpc('students'))['items'] as List).cast<Json>();
}

/// The class in a registration number: SP24-BAI for SP24-BAI-901.
String classOf(String roll, [String otherwise = '']) {
  final m = RegExp(r'^((?:SP|FA)\d\d)(BCS|BDS|BCY|BAI|BCE)').firstMatch(campusId(roll));
  return m != null ? '${m[1]}-${m[2]}' : otherwise.isNotEmpty ? otherwise : 'Other students';
}

/// Classes in order, the others last, and the students of each by registration number.
Map<String, List<Json>> byClass(Iterable<Json> students, String Function(Json x) of) {
  final out = <String, List<Json>>{}, last = classOf('');
  for (final x in students.toList()..sort((a, b) => '${a['roll'] ?? a['user']}'.compareTo('${b['roll'] ?? b['user']}'))) {
    (out[of(x)] ??= []).add(x);
  }
  return {
    for (final k in out.keys.toList()..sort((a, b) => a == last ? 1 : b == last ? -1 : a.compareTo(b))) k: out[k]!, //
  };
}

/// Ten characters that are easy to tell apart on paper.
String firstPassword() {
  const letters = 'abcdefghjkmnpqrstuvwxyz23456789';
  // 248 is a multiple of 31, so no letter comes up more often.
  final bytes = <int>[];
  while (bytes.length < 10) {
    bytes.addAll(randomBytes(16).where((b) => b < 248));
  }
  return bytes.take(10).map((b) => letters[b % letters.length]).join();
}
