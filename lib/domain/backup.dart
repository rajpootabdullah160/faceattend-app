import 'dart:convert';
import 'dart:typed_data';

import '../core/app_error.dart';
import '../core/format.dart';
import '../services/device.dart';
import 'register.dart';

const _rounds = 310000;

/// A password-protected copy of a register. Face templates are never included.
Future<String> writeBackup(Device device, Register db, String password) async {
  final data = {
    'version': 2, 'name': db.prefs.name, 'org': db.prefs.org, 'target': db.prefs.target, //
    'threshold': db.prefs.threshold,
    'people': [
      for (final p in db.peopleList) {'id': p.id, 'name': p.name, 'roll': p.roll, 'demo': p.demo},
    ],
    'courses': db.courses.values.toList(),
    'sessions': db.sessionList,
  };
  final salt = base64.encode(randomBytes(16)), iv = Uint8List.fromList(randomBytes(12));
  final key = base64.decode(await device.pbkdf2(password, salt, _rounds));
  final cipher = await device.aesGcm(key, iv, utf8.encode(jsonEncode(data)), encrypt: true);
  final result = jsonEncode(
      {'format': 'FaceAttend-2', 'salt': salt, 'iv': base64.encode(iv), 'cipher': base64.encode(cipher)});
  if (result.length > 15999999) throw const AppError('Backup exceeds the 16 MB limit. Export reports first.');
  return result;
}

Future<Register> readBackup(Device device, String text, String password) async {
  try {
    final raw = jsonDecode(text) as Json;
    if (raw['format'] != 'FaceAttend-2') throw const FormatException();
    final key = base64.decode(await device.pbkdf2(password, raw['salt'], _rounds));
    final plain = await device.aesGcm(key, base64.decode(raw['iv']), base64.decode(raw['cipher']), encrypt: false);
    return cleanBackup(jsonDecode(utf8.decode(plain)) as Json);
  } on Object {
    throw const AppError('Cannot open this backup. Check the file and password.');
  }
}

/// Copies only known, valid fields. Anything unexpected rejects the whole file.
Register cleanBackup(Json data) {
  void check(bool ok) {
    if (!ok) throw const AppError('Invalid backup structure.');
  }

  String str(Object? x, [int limit = 200]) {
    check(x is String && x.length <= limit);
    return x! as String;
  }

  num number(Object? x, num low, num high) {
    check(x is num && x.isFinite && x >= low && x <= high);
    return x! as num;
  }

  final r = Register();
  List<String> ids(Object? xs) {
    check(xs is List && xs.every((i) => validId(i) && r.people.containsKey(i)) && xs.toSet().length == xs.length);
    return (xs! as List).cast<String>().toList();
  }

  check(data['version'] == 2);
  r.prefs.json
    ..['name'] = str(data['name'])
    ..['org'] = str(data['org'])
    ..['target'] = number(data['target'], 1, 100)
    ..['threshold'] = number(data['threshold'], .70, .87);
  for (final p in (data['people'] as List).cast<Json>()) {
    final id = p['id'];
    check(validId(id) && !r.people.containsKey(id));
    r.people[id] =
        Person(<String, dynamic>{'id': id, 'name': str(p['name']), 'roll': str(p['roll']), 'demo': p['demo'] == true});
  }
  for (final c in (data['courses'] as List).cast<Json>()) {
    final id = c['id'];
    check(validId(id) && !r.courses.containsKey(id) && colours.contains(c['colour']));
    r.courses[id] = Course(<String, dynamic>{
      'id': id, 'name': str(c['name']), 'section': str(c['section']), 'room': str(c['room']), 'colour': c['colour'], //
      'archived': c['archived'] == true, 'demo': c['demo'] == true, 'ids': ids(c['ids']),
      'grace': number(c['grace'], 0, 180),
      'slots': [
        for (final x in (c['slots'] as List).cast<Json>())
          () {
            check(validTime(x['time']));
            return <String, dynamic>{'day': number(x['day'], 0, 6), 'time': x['time']};
          }(),
      ],
    });
  }
  for (final s in (data['sessions'] as List).cast<Json>()) {
    final id = s['id'];
    check(validId(id) && !r.sessions.containsKey(id) && validId(s['cid']) && r.courses.containsKey(s['cid']) &&
        validDay(s['date']) && validTime(s['start']));
    final students = ids(s['ids']), closed = number(s['closed'], 0, 1e14);
    final marks = <String, dynamic>{};
    for (final pid in students) {
      final m = (s['marks'] as Json)[pid] as Json?;
      if (m == null) {
        check(closed == 0);
        continue;
      }
      bool time(Object? t) => t == null || t == '' || validTime(t);
      check(const ['P', 'A', 'L', 'E'].contains(m['v']) && time(m['t']) && time(m['o']));
      marks[pid] = <String, dynamic>{
        'v': m['v'], 't': str(m['t']), 'o': str(m['o']), 'm': str(m['m']), 'n': str(m['n'], 500), //
      };
    }
    r.sessions[id] = Session(<String, dynamic>{
      'id': id, 'cid': s['cid'], 'topic': str(s['topic']), 'ids': students, 'date': s['date'], 'start': s['start'], //
      'grace': number(s['grace'], 0, 180), 'created': number(s['created'], 1, 1e14), 'closed': closed, 'marks': marks,
      'log': [
        for (final e in (s['log'] as List).cast<Json>())
          <String, dynamic>{'at': number(e['at'], 1, 1e14), 'msg': str(e['msg'], 1200), 'by': str(e['by'])},
      ],
    });
  }
  return r;
}
