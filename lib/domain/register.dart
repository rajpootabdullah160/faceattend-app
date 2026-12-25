import 'dart:convert';

import '../core/app_error.dart';
import '../core/format.dart';

typedef Json = Map<String, dynamic>;

/// Rows stay as plain JSON maps, in their original key order. Changes are found
/// by comparing encoded text, so a wrapper must never drop unknown fields.
extension type Person(Json json) {
  String get id => json['id'];
  String get name => json['name'];
  String get roll => json['roll'];
  bool get demo => json['demo'] == true;
  String get consent => json['consent']?.toString() ?? '';
  List<List<double>>? get face => (json['face'] as List?)
      ?.map((v) => (v as List).map((x) => (x as num).toDouble()).toList())
      .toList();
}

extension type Slot(Json json) {
  int get day => (json['day'] as num).toInt();
  String get time => json['time'];
}

extension type Course(Json json) {
  String get id => json['id'];
  String get name => json['name'];
  String get section => json['section'] ?? '';
  String get room => json['room'] ?? '';
  String get colour => json['colour'];
  String get batch => json['batch'] ?? '';
  String get group => json['group'] ?? '';
  bool get archived => json['archived'] == true;
  bool get demo => json['demo'] == true;
  List<String> get ids => (json['ids'] as List).cast<String>();
  set ids(List<String> v) => json['ids'] = v;
  List<Slot> get slots => (json['slots'] as List).map((x) => Slot(x as Json)).toList();
  String get title => name + (section.isEmpty ? '' : ' · $section');
}

extension type Mark(Json json) {
  String get v => json['v'];
  String get t => json['t'] ?? '';
  String get o => json['o'] ?? '';
  String get m => json['m'] ?? '';
  String get n => json['n'] ?? '';
  bool get byFace => m.toLowerCase().contains('face');
}

extension type Session(Json json) {
  String get id => json['id'];
  String get cid => json['cid'];
  String get date => json['date'];
  String get start => json['start'];
  String get topic => json['topic'] ?? '';
  num get created => json['created'];
  num get closedAt => json['closed'];
  bool get closed => closedAt != 0;
  List<String> get ids => (json['ids'] as List).cast<String>();
  Json get marks => json['marks'] as Json;
  List<Json> get log => (json['log'] as List).cast<Json>();
  Mark? mark(String id) => marks[id] == null ? null : Mark(marks[id]);
}

/// Attendance rules and the saved profile of one teacher.
extension type Prefs(Json json) {
  String get name => json['name'] ?? '';
  String get org => json['org'] ?? '';
  num get target => json['target'];
  double get threshold => (json['threshold'] as num).toDouble();
  bool get secure => json['secure'] == true;
}

const colours = ['teal', 'violet', 'amber', 'blue', 'pink', 'olive'];
const states = {'P': 'Present', 'A': 'Absent', 'L': 'Present', 'E': 'Excluded', 'U': 'Unmarked'};

bool isPresent(String v) => v == 'P' || v == 'L';

class Tally {
  Tally(Iterable<String> values) {
    for (final v in values) {
      switch (v) {
        case 'P' || 'L':
          here++;
        case 'A':
          absent++;
        case 'E':
          excluded++;
        default:
          unmarked++;
      }
    }
  }
  int here = 0, absent = 0, excluded = 0, unmarked = 0;
  int get total => here + absent;
  num? get rate => pct(here, total);
}

class DueClass {
  DueClass(this.course, this.time, this.day, this.session);
  final Course course;
  final String time, day;
  final Session? session;
}

class StudentRate {
  StudentRate(this.course, this.person, this.tally);
  final Course course;
  final Person person;
  final Tally tally;
}

int byName(Course a, Course b) => natural(a.name, b.name);
int byRoll(Person a, Person b) => natural(a.roll, b.roll);

bool looksLike(Person p, String q) => '${p.name} ${p.roll}'.toLowerCase().contains(q.toLowerCase().trim());

Json freshPrefs() => {'version': 2, 'name': '', 'org': '', 'target': 75, 'threshold': 0.75, 'secure': false};

/// The complete register of one teacher: profile, students, courses, sessions.
class Register {
  Register() : prefs = Prefs(freshPrefs());

  Prefs prefs;
  final Map<String, Person> people = {};
  final Map<String, Course> courses = {};
  final Map<String, Session> sessions = {};

  factory Register.fromRows(Json rows) {
    final r = Register();
    for (final MapEntry(:key, :value) in rows.entries) {
      final row = jsonDecode(value as String) as Json;
      if (key == 'prefs') {
        r.prefs = Prefs(row);
        continue;
      }
      final [type, ...rest] = key.split('/');
      final id = rest.isEmpty ? '' : rest.first;
      if (!validId(id)) throw const AppError('Unreadable data');
      switch (type) {
        case 'people':
          r.people[id] = Person(row);
        case 'courses':
          r.courses[id] = Course(row);
        case 'sessions':
          r.sessions[id] = Session(row);
        default:
          throw const AppError('Unreadable data');
      }
    }
    if (rows['prefs'] == null && rows.isNotEmpty) throw const AppError('Missing profile');
    return r;
  }

  Json toRows() => {
    'prefs': jsonEncode(prefs),
    for (final e in courses.entries) 'courses/${e.key}': jsonEncode(e.value),
    for (final e in people.entries) 'people/${e.key}': jsonEncode(e.value),
    for (final e in sessions.entries) 'sessions/${e.key}': jsonEncode(e.value),
  };

  List<Course> courseList({bool archived = false}) =>
      courses.values.where((c) => c.archived == archived).toList()..sort(byName);

  List<Course> get allCourses => [...courseList(), ...courseList(archived: true)];

  List<Person> get peopleList => people.values.toList()..sort(byRoll);

  /// Newest first.
  List<Session> get sessionList => sessions.values.toList()
    ..sort((a, b) {
      final c = (b.date + b.start).compareTo(a.date + a.start);
      return c != 0 ? c : b.created.compareTo(a.created);
    });

  List<Person> roster(Course c) => [
    for (final id in c.ids) ?people[id],
  ]..sort(byRoll);

  String state(Session s, String id) {
    final v = s.mark(id)?.v;
    return v == 'L' ? 'P' : v ?? 'U';
  }

  Tally counts(Session s) => Tally(s.ids.map((id) => state(s, id)));

  Tally allMarks(Iterable<Session> list) => Tally(list.expand((s) => s.ids.map((i) => state(s, i))));

  List<Session> closed([String? cid]) =>
      sessionList.where((s) => s.closed && (cid == null || cid.isEmpty || s.cid == cid)).toList();

  Tally missed(Iterable<Session> list, String id) =>
      Tally(list.where((s) => s.ids.contains(id)).map((s) => state(s, id)));

  bool low(Tally t) => t.total > 0 && t.here * 100 < prefs.target * t.total;

  List<DueClass> scheduled(String day) {
    final w = weekday(parseDay(day));
    final all = sessionList;
    return [
      for (final c in courseList())
        for (final x in c.slots)
          if (x.day == w)
            DueClass(c, x.time, day, all.where((s) => s.cid == c.id && s.date == day && s.start == x.time).firstOrNull),
    ]..sort((a, b) => a.time.compareTo(b.time));
  }

  /// Students below the attendance target, lowest rate first.
  List<StudentRate> alerts() {
    final out = <StudentRate>[];
    for (final c in courseList()) {
      final list = closed(c.id);
      for (final p in roster(c)) {
        final t = missed(list, p.id);
        if (low(t)) out.add(StudentRate(c, p, t));
      }
    }
    return out..sort((a, b) => a.tally.rate!.compareTo(b.tally.rate!));
  }

  void event(Session s, String msg, {required int at, required String by}) =>
      (s.json['log'] as List).add(<String, dynamic>{'at': at, 'msg': msg, 'by': by});

  Session newSession(Course c, String date, String start, String topic, {required int at, required String by}) {
    if (c.ids.isEmpty) throw const AppError('Add a student first.');
    if (sessions.values.any((s) => s.cid == c.id && s.date == date && s.start == start)) {
      throw const AppError('This class already has a session at that time.');
    }
    if (date.compareTo(today()) > 0) throw const AppError('Choose today or an earlier date.');
    final s = Session(<String, dynamic>{
      'id': uid(), 'cid': c.id, 'ids': [...c.ids], 'date': date, 'start': start, 'topic': topic, 'grace': 0, //
      'created': at, 'closed': 0, 'marks': <String, dynamic>{}, 'log': <dynamic>[],
    });
    sessions[s.id] = s;
    event(s, 'Session opened', at: at, by: by);
    return s;
  }

  void mark(Session s, String id, String v, {String source = 'Manual', String note = '', String? stamp,
      required int at, required String by}) {
    if (!s.ids.contains(id) || !const ['P', 'A', 'U'].contains(v)) throw const AppError('Invalid attendance entry.');
    final old = s.mark(id) ?? Mark({'v': 'U'}), here = isPresent(v);
    if (s.closed && (note.trim().isEmpty || v == 'U')) {
      throw const AppError('Enter a reason and choose a final status.');
    }
    if (v == old.v && note.isEmpty) return;
    if (v == 'U') {
      s.marks.remove(id);
    } else {
      final t = here ? (old.t.isNotEmpty ? old.t : stamp ?? (s.date == today() ? clock() : '')) : '';
      s.marks[id] = <String, dynamic>{'v': v, 't': t, 'o': here ? old.o : '', 'm': source, 'n': note};
    }
    if (s.closed || note.isNotEmpty) {
      event(s, '${people[id]!.roll} · ${states[old.v]} → ${states[v]} · $note', at: at, by: by);
    }
  }

  void faceMark(Session s, String id, {required bool out, required int at, required String by}) {
    if (s.closed || !s.ids.contains(id)) throw const AppError('This session is unavailable for scanning.');
    final v = state(s, id), roll = people[id]!.roll;
    if (out) {
      if (s.date != today()) throw const AppError('Set past check-out times manually.');
      if (!isPresent(v)) throw const AppError('Check in first.');
      if (s.mark(id)!.o.isNotEmpty) throw const AppError('Already checked out.');
      s.mark(id)!.json['o'] = clock();
      event(s, '$roll · Face check-out', at: at, by: by);
    } else {
      if (isPresent(v)) throw const AppError('Already checked in.');
      if (v == 'E') throw const AppError('This student is excused. Change the status manually.');
      mark(s, id, 'P', source: 'Face', at: at, by: by);
      event(s, '$roll · ${s.date == today() ? 'Face check-in' : 'Face rescan for ${s.date}'}', at: at, by: by);
    }
  }

  void finalize(Session s, {required int at, required String by}) {
    if (s.closed) throw const AppError('Already finished.');
    final left = s.ids.where((i) => state(s, i) == 'U').toList();
    for (final i in left) {
      mark(s, i, 'A', source: 'On close', at: at, by: by);
    }
    s.json['closed'] = at;
    event(s, 'Session finished · ${left.length} unmarked set to absent', at: at, by: by);
  }
}
