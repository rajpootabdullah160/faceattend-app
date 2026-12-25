// Sends the same requests to the original Java service and to the Dart one and
// compares every reply. It needs a compiled copy of the original server:
//   FACEATTEND_JAVA     path of java
//   FACEATTEND_CLASSES  class path with CampusServer, Portal and json.jar
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:faceattend/core/app_error.dart';
import 'package:faceattend/core/format.dart';
import 'package:faceattend/services/campus.dart';
import 'package:faceattend/services/portal.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_device.dart';

class _Memory implements Store {
  final rows = <String, dynamic>{};
  @override
  Future<void> prepareLogin(String user, String password) async {}
  @override
  Future<Map<String, dynamic>> read() async => {...rows};
  @override
  Future<void> write(Map<String, String?> diff) async =>
      diff.forEach((k, v) => v == null ? rows.remove(k) : rows[k] = v);
}

/// Hides values that differ on every run: times, tokens and generated ids.
Object? _plain(Object? v, [String key = '']) => switch (v) {
  Map() => {
    for (final k in v.keys.cast<String>().toList()..sort())
      if (k != 'token' && k != 'now' && k != 'id') k: _plain(v[k], k),
  },
  List() => [for (final x in v) _plain(x)],
  num() when v > 1500000000000 => 'time',
  num() => v.toDouble(),
  String() when v.startsWith('{') => _plain(jsonDecode(v)),
  String() when key == 'error' => v.replaceAll(RegExp(r'\d+ seconds'), 'n seconds'),
  String() when key == 't' || key == 'o' => v.isEmpty ? '' : 'clock',
  _ => v,
};

void main() {
  final java = Platform.environment['FACEATTEND_JAVA'], classes = Platform.environment['FACEATTEND_CLASSES'];
  test('Every reply equals the original Java service', () async {
    final folder = await Directory.systemTemp.createTemp('faceattend');
    final first = 'first-${uid()}';
    final server = await Process.start(java!, ['-cp', classes!, 'CampusServer'], environment: {
      'FACEATTEND_DATA': folder.path, 'FACEATTEND_PORT': '0', 'FACEATTEND_ADMIN': first, //
      'FACEATTEND_KEY': List.generate(64, (_) => Random.secure().nextInt(16).toRadixString(16)).join(),
    });
    addTearDown(() async {
      server.kill();
      await server.exitCode;
      await folder.delete(recursive: true);
    });
    final line = await server.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    final url = Uri.parse('http://127.0.0.1:${line.split(':').last}/api');
    const salt = 'c2FsdHNhbHRzYWx0c2FsdA==';
    final dart = Portal(_Memory(), (p, s, _) async => FakeDevice.fakeHash(p, s),
        adminSalt: salt, adminHash: FakeDevice.fakeHash(first, salt));
    // A session name stands for the token each side gave out.
    final tokens = <String, (String, String)>{};
    var count = 0;

    Future<Map<String, dynamic>> both(String who, String op, [Map<String, dynamic> args = const {}]) async {
      final (jt, dt) = tokens[who] ?? ('', '');
      final j = await Campus.post(url, jt, op, args), d = await dart.request(dt, op, jsonDecode(jsonEncode(args)));
      count++;
      expect(_plain(jsonDecode(jsonEncode(d))), _plain(j), reason: 'Request $count: $who $op ${jsonEncode(args)}');
      if (op == 'login' && j['ok'] == true) tokens[who] = (j['token'], d['token']);
      return j;
    }

    Map<String, dynamic> login(String user, String pass, String role) => {'user': user, 'password': pass, 'role': role};

    await both('x', 'home');
    await both('x', 'login', login('admin', 'wrong password', 'admin'));
    await both('x', 'login', login('admin', first, 'teacher'));
    await both('x', 'login', login('No Such', first, 'admin'));
    await both('x', 'login', login('', '', 'admin'));
    await both('admin', 'login', login(' ADMIN ', first, 'admin'));
    await both('admin', 'home');
    await both('admin', 'create', {'user': 'ayesha', 'name': 'Ayesha', 'password': 'long enough 1'});
    await both('admin', 'password', {'password': 'short'});
    await both('admin', 'password', {'password': first});
    await both('admin', 'password', {'password': 'admin password 1'});
    await both('admin', 'home');
    for (final a in [
      {'user': 'a', 'name': 'A', 'password': 'long enough 1'},
      {'user': 'admin', 'name': 'A', 'password': 'long enough 1'},
      {'user': 'ayesha', 'name': '', 'password': 'long enough 1'},
      {'user': 'ayesha', 'name': 'x' * 81, 'password': 'long enough 1'},
      {'user': 'ayesha', 'name': 'Ayesha', 'password': 'short'},
      {'user': 'ayesha', 'name': 'Ayesha', 'password': '          '},
      {'user': ' Ayesha ', 'name': ' Ayesha Malik ', 'password': 'long enough 1'},
      {'user': 'ayesha', 'name': 'Again', 'password': 'long enough 1'},
      {'user': 'bilal', 'name': 'Bilal', 'password': 'long enough 2'},
    ]) {
      await both('admin', 'create', a);
    }
    await both('admin', 'reset', {'user': 'nobody', 'password': 'long enough 3'});
    await both('admin', 'reset', {'user': 'bilal', 'password': 'long enough 3'});
    await both('admin', 'nonsense', {'user': 'bilal'});
    await both('bilal', 'login', login('bilal', 'long enough 2', 'teacher'));
    await both('bilal', 'login', login('bilal', 'long enough 3', 'teacher'));
    await both('bilal', 'commit', {'revision': 0, 'diff': <String, dynamic>{}});
    await both('bilal', 'password', {'password': 'bilal password'});
    await both('admin', 'status', {'user': 'bilal', 'active': false});
    await both('bilal', 'home');
    await both('bilal', 'login', login('bilal', 'bilal password', 'teacher'));
    await both('admin', 'status', {'user': 'bilal', 'active': true});
    await both('admin', 'verify', {'password': 'admin password 1'});
    await both('admin', 'verify', {'password': 'no'});
    await both('admin', 'verify', {'password': 'admin password 1'});

    final c = uid(), p1 = uid(), p2 = uid(), s1 = uid(), s2 = uid(), s3 = uid();
    String row(Map<String, dynamic> m) => jsonEncode(m);
    Map<String, dynamic> person(String id, String name, String roll, [Object? face]) => {
      'id': id, 'name': name, 'roll': roll, if (face != null) ...{'face': face, 'consent': '2026-12-24'}, //
    };
    final course = {'id': c, 'name': 'AI', 'section': 'A', 'room': '', 'ids': [p1, p2], 'slots': <Object>[], 'colour': 'teal', 'grace': 0};
    List<double> face(int seed) {
      final r = Random(seed), v = List.generate(128, (_) => r.nextDouble() - .5);
      final n = sqrt(v.fold(0.0, (a, b) => a + b * b));
      return [for (final x in v) x / n];
    }

    List<double> near(List<double> v, double by) {
      final w = [for (final (i, x) in v.indexed) x + (i.isEven ? by : -by)];
      final n = sqrt(w.fold(0.0, (a, b) => a + b * b));
      return [for (final x in w) x / n];
    }

    final f1 = face(1), f2 = face(2);
    Map<String, dynamic> commit(int revision, Map<String, dynamic> diff, {String? owner}) =>
        {'revision': revision, 'diff': diff, 'owner': ?owner};

    await both('admin', 'inspect', {'owner': 'ayesha'});
    await both('admin', 'inspect', {'owner': 'nobody'});
    await both('admin', 'inspect');
    await both('admin', 'commit', commit(0, {'bad/key': '{}'}, owner: 'ayesha'));
    await both('admin', 'commit', commit(0, {'people/$p1': row(person(p2, 'A', '1'))}, owner: 'ayesha'));
    await both('admin', 'commit', commit(0, {'courses/$c': row(course)}, owner: 'ayesha'));
    await both('admin', 'commit', commit(0, {'people/$p1': row(person(p1, 'Aisha', '1', [f1]))}, owner: 'ayesha'));
    await both('admin', 'commit', commit(0, {'people/$p1': row(person(p1, 'Aisha', '1', [f1, [1, 2]]))}, owner: 'ayesha'));
    await both('admin', 'commit', commit(0, {
      'people/$p1': row(person(p1, 'Aisha', '1', [f1, near(f1, .004)])),
      'people/$p2': row(person(p2, 'Bilal', '2', [f2, near(f2, .004)])),
      'courses/$c': row(course),
      'prefs': row({'version': 2, 'name': 'Ayesha', 'threshold': .75, 'target': 75}),
    }, owner: 'ayesha'));
    await both('admin', 'commit', commit(0, {}, owner: 'ayesha'));
    await both('admin', 'commit', commit(1, {'people/$p1': null}, owner: 'ayesha'));
    await both('admin', 'commit', commit(1, {'courses/$c': null, 'people/$p1': null}, owner: 'bilal'));
    await both('admin', 'home');

    await both('t', 'login', login('ayesha', 'long enough 1', 'teacher'));
    await both('t', 'password', {'password': 'teacher password'});
    await both('t', 'claim');
    await both('t', 'inspect', {'owner': 'ayesha'});
    await both('t', 'home', {'owner': 'bilal'});
    await both('t', 'watch', {'revision': 1});
    await both('t', 'watch', {'revision': 0});
    Map<String, dynamic> mark(String v, [String t = '']) => {'v': v, 't': t, 'o': '', 'm': 'Manual', 'n': ''};
    Map<String, dynamic> session(String id, {int? created, Map<String, dynamic> marks = const {}, int closed = 0, List<String>? ids, String? course}) => {
      'id': id, 'cid': course ?? c, 'ids': ids ?? [p1, p2], 'date': today(), 'start': '00:01', 'topic': '', 'grace': 0,
      'created': created ?? nowMs(), 'closed': closed, 'marks': marks, 'log': <Object>[],
    };
    await both('t', 'commit', commit(1, {'courses/$c': row(course)}));
    await both('t', 'commit', commit(1, {'sessions/$s1': row(session(s1, course: uid()))}));
    await both('t', 'commit', commit(1, {'sessions/$s1': row(session(s1, ids: [p1]))}));
    await both('t', 'commit', commit(1, {'sessions/$s1': row(session(s1, marks: {p1: mark('X')}))}));
    await both('t', 'commit', commit(1, {'sessions/$s1': row(session(s1, marks: {p1: mark('E')}))}));
    final open = nowMs();
    await both('t', 'commit', commit(1, {'sessions/$s1': row(session(s1, created: open, marks: {p1: mark('L', '00:02')}))}));
    await both('t', 'commit', commit(2, {'sessions/$s1': row(session(s1, created: open + 5))}));
    await both('t', 'commit', commit(2, {'sessions/$s2': row(session(s2, created: open - 73 * 3600000))}));
    await both('t', 'commit', commit(3, {'sessions/$s2': null}));
    await both('admin', 'commit', commit(3, {'sessions/$s2': null}, owner: 'ayesha'));
    await both('t', 'commit', commit(4, {'sessions/$s3': row(session(s3, closed: open))}));
    await both('t', 'commit', commit(9, {}));

    await both('t', 'begin', {'revision': 5, 'sid': 'nope'});
    await both('t', 'begin', {'revision': 5, 'sid': s3});
    await both('t', 'begin', {'revision': 5, 'sid': uid()});
    await both('t', 'begin', {'revision': 5, 'sid': s1});
    await both('t', 'home');
    await both('t', 'commit', commit(5, {}));
    Map<String, dynamic> hit(List<double> a, List<double> b) => {'a': a, 'b': b};
    final stranger = face(9);
    await both('t', 'hit', hit(stranger, near(stranger, .003)));
    await both('t', 'hit', hit(f1, f2));
    await both('t', 'hit', hit(near(f2, .003), near(f2, .006)));
    await both('t', 'hit', hit(near(f2, .003), near(f2, .006)));
    await both('t', 'hit', hit(near(f1, .003), near(f1, .006)));
    await both('t', 'hit', {'a': [1, 2], 'b': [1, 2]});
    await both('t', 'leave', {'password': 'wrong'});
    await both('t', 'leave', {'password': 'teacher password'});
    await both('t', 'home');

    await both('admin', 'begin', {'owner': 'ayesha', 'revision': 7, 'sid': s1});
    await both('admin', 'watch', {'owner': 'ayesha', 'revision': 7});
    await both('admin', 'hit', hit(near(f1, .003), near(f1, .006)));
    await both('admin', 'leave', {'password': 'admin password 1'});
    await both('admin', 'home');
    await both('t', 'password', {'password': 'another password', 'current': 'wrong'});
    await both('t', 'password', {'password': 'another password', 'current': 'teacher password'});
    await both('t', 'home');
    for (var i = 0; i < 7; i++) {
      await both('y', 'login', login('bilal', 'wrong $i', 'teacher'));
    }
    await both('y', 'login', login('bilal', 'bilal password', 'teacher'));
    await both('t', 'logout');
    await both('t', 'home');
    expect(count, greaterThan(95));
    printOnFailure('$count requests');
  }, skip: java == null || classes == null ? 'Set FACEATTEND_JAVA and FACEATTEND_CLASSES.' : false,
      timeout: const Timeout(Duration(minutes: 4)));

  test('AppError keeps its code', () => expect(const AppError('x', 'denied').code, 'denied'));
}
