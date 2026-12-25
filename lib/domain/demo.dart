import '../core/format.dart';
import 'register.dart';

const _names = [
  'Aisha Noor', 'Bilal Ahmed', 'Daniyal Shah', 'Fatima Raza', 'Hamza Mir', 'Hira Khan', 'Ibrahim Ali', 'Laiba Asad', //
  'Mahnoor Iqbal', 'Saad Zaman', 'Sara Javed', 'Zain Malik',
];

/// Two fictional classes. As in the original, this stops with "Invalid attendance entry."
/// because the samples use late and excused marks that later rules no longer accept.
void seedDemo(Register db, {required int at, required String by}) {
  final ids = <String>[];
  for (final (i, name) in _names.indexed) {
    final id = uid();
    ids.add(id);
    db.people[id] = Person(<String, dynamic>{'id': id, 'name': name, 'roll': 'DEMO-${pad(i + 1)}', 'demo': true});
  }
  final day = weekday(parseDay(today()));
  for (final (index, name) in const ['Mobile App Development', 'Machine Learning'].indexed) {
    final id = uid(), second = index == 1, start = second ? '13:30' : '09:00';
    final c = db.courses[id] = Course(<String, dynamic>{
      'id': id, 'name': name, 'section': second ? 'BAI 5B' : 'BAI 5A', 'room': second ? 'Lab 2' : 'Room 204', //
      'ids': ids.sublist(second ? 2 : 0, second ? 12 : 10),
      'slots': [
        <String, dynamic>{'day': day, 'time': start},
        <String, dynamic>{'day': (day + 2) % 7, 'time': start},
      ],
      'colour': colours[index], 'grace': 10, 'demo': true,
    });
    for (var i = 6; i >= 1; i--) {
      final s = db.newSession(c, plusDay(today(), -i * 3), start, 'Lecture ${7 - i}', at: at, by: by);
      for (final (j, id) in c.ids.indexed) {
        final v = (j == 2 && i.isEven) || (j + i + index) % 8 == 0
            ? 'A'
            : (j + i) % 7 == 0 ? 'L' : (j == 5 && i == 2) ? 'E' : 'P';
        db.mark(s, id, v, source: 'Sample', stamp: after(start, v == 'L' ? 15 : j), at: at, by: by);
      }
      db.finalize(s, at: at, by: by);
      final then = parseDay(s.date).millisecondsSinceEpoch;
      for (final e in s.log) {
        e['at'] = then;
      }
      s.json['closed'] = then;
    }
  }
}
