import 'dart:math';

import '../core/app_error.dart';
import '../core/format.dart';
import 'register.dart';

enum Risk { none, ok, risk, low }

/// Where one student's attendance in one course is heading, from the marks so far, oldest first.
// shortcut: the pace of the last five classes, not a trained model; upgrade when past semesters are on record.
class Outlook {
  Outlook(Iterable<String> marks, num target) : target = target.toDouble() {
    final counted = [for (final v in marks) if (isPresent(v) || v == 'A') isPresent(v)];
    total = counted.length;
    here = counted.where((x) => x).length;
    final last = counted.skip(max(0, total - 5)).toList();
    pace = last.isEmpty ? 0 : last.where((x) => x).length / last.length;
  }

  Outlook.of(Register db, Iterable<Session> newestFirst, String id)
    : this([for (final s in newestFirst.toList().reversed) if (s.ids.contains(id)) db.state(s, id)], db.prefs.target);

  final double target;
  late final int here, total;

  /// Share of the last five classes attended.
  late final double pace;

  num? get rate => pct(here, total);
  bool get low => total > 0 && here * 100 < target * total;

  /// Attendance after ten more classes at the present pace.
  double get projected => total == 0 ? 100 : (here + 10 * pace) / (total + 10) * 100;

  Risk get level => total == 0 ? Risk.none : low ? Risk.low : total >= 4 && projected < target ? Risk.risk : Risk.ok;

  /// Classes that can still be missed in a row without falling below the target.
  int get spare => low || target <= 0 ? 0 : (here * 100 / target - total + 1e-9).floor();

  /// Classes to attend in a row to reach the target again. Null when it cannot be reached.
  int? get needed => !low ? 0 : target >= 100 ? null : ((target * total - 100 * here) / (100 - target) - 1e-9).ceil();

  String get advice {
    String n(int k) => '$k ${k == 1 ? 'class' : 'classes'}';
    final room = spare == 0 ? 'Cannot miss the next class' : 'Can miss ${n(spare)}';
    return switch (level) {
      Risk.none => 'No finished classes yet',
      Risk.low => needed == null ? 'The target can no longer be reached' : 'Attend the next ${n(needed!)} to reach ${_whole(target)}%',
      Risk.risk => 'Heading below ${_whole(target)}% · $room',
      Risk.ok => room,
    };
  }

  static String _whole(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';
}

/// A course as its student sees it. Only the student's own marks are in it.
extension type OwnCourse(Json json) {
  String get id => json['id'];
  String get name => json['name'];
  String get section => json['section'] ?? '';
  String get room => json['room'] ?? '';
  String get colour => json['colour'] ?? 'teal';
  String get teacher => json['teacher'];
  bool get active => json['active'] == true;
  List<Slot> get slots => (json['slots'] as List).map((x) => Slot(x as Json)).toList();

  /// Newest first.
  List<Json> get sessions => (json['sessions'] as List).cast<Json>()
    ..sort((a, b) => '${b['date']}${b['start']}'.compareTo('${a['date']}${a['start']}'));
  Outlook get outlook => Outlook([for (final s in sessions.reversed) s['v'] as String], json['target'] as num);
}

/// One student's courses in a teacher's register, in the shape the campus server uses.
List<Json> ownCourses(Register db, String user, String teacher) {
  final ids = {for (final p in db.people.values) if (campusId(p.roll) == campusId(user)) p.id};
  if (ids.isEmpty) return [];
  return [
    for (final c in db.courses.values)
      if ((c.ids.any(ids.contains), [for (final s in db.closed(c.id)) if (s.ids.any(ids.contains)) s])
          case (final member, final list) when member || list.isNotEmpty)
        {
          'id': c.id, 'name': c.name, 'section': c.section, 'room': c.room, 'colour': c.colour, 'teacher': teacher, //
          'slots': c.json['slots'], 'target': db.prefs.target, 'active': member && !c.archived,
          'sessions': [
            for (final s in list)
              if (s.ids.firstWhere(ids.contains) case final id)
                {'date': s.date, 'start': s.start, 'topic': s.topic, 'v': db.state(s, id), 't': s.mark(id)?.t ?? ''},
          ],
        },
  ];
}

/// The username of a student: the registration number, written as an account name.
String studentUser(String roll) => roll.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '-');

/// Metres between two places on the earth.
double metres(Json a, Json b) {
  double at(Json x, String k) => (x[k] as num) * pi / 180;
  final dy = sin((at(b, 'lat') - at(a, 'lat')) / 2), dx = sin((at(b, 'lng') - at(a, 'lng')) / 2);
  return 12742000 * asin(min(1, sqrt(dy * dy + cos(at(a, 'lat')) * cos(at(b, 'lat')) * dx * dx)));
}

/// Refuses a phone outside the campus area. A rough fix gets up to 50 metres of allowance.
void requireOnCampus(Json? area, Object? at) {
  if (area == null) return;
  if (at is! Json || at['lat'] is! num || at['lng'] is! num) {
    throw const AppError('Turn on location to check in on campus.', 'place');
  }
  final away = metres(area, at), slack = ((at['acc'] as num?) ?? 0).clamp(0, 50);
  if (!(away <= (area['radius'] as num) + slack)) {
    throw AppError('This phone is outside the campus area, about ${away.round()} m away.', 'place');
  }
}

/// Weekly reminders: ten minutes before each class, and on Monday morning a word about courses at risk.
List<Json> classReminders(Iterable<(String title, String room, List<Slot> slots)> courses, [List<String> atRisk = const []]) {
  final out = <Json>[
    for (final (title, room, slots) in courses)
      for (final x in slots)
        if (int.parse(x.time.substring(0, 2)) * 60 + int.parse(x.time.substring(3)) - 10 case final at)
          {
            'day': at < 0 ? (x.day + 6) % 7 : x.day, 'minute': at % 1440, //
            'title': 'Class at ${timeText(x.time)}', 'body': [title, if (room.isNotEmpty) room].join(' · '),
          },
    if (atRisk.isNotEmpty)
      {'day': 1, 'minute': 480, 'title': 'Attendance needs care', 'body': 'When last checked: ${atRisk.join(', ')}'},
  ];
  return out.take(60).toList(); // An iPhone keeps at most 64.
}
