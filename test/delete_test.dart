// The administrator deletes courses and teachers, on this device and on the original campus worker.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:faceattend/app/app.dart';
import 'package:faceattend/domain/outlook.dart';
import 'package:faceattend/services/backend.dart';
import 'package:faceattend/services/campus.dart';
import 'package:faceattend/services/portal.dart';
import 'package:faceattend/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_device.dart';

class _Rows implements Store {
  _Rows(this.device);
  final FakeDevice device;
  @override
  Future<void> prepareLogin(String user, String password) async {}
  @override
  Future<Json> read() async => {...device.rows};
  @override
  Future<void> write(Map<String, String?> diff) => device.vaultWrite(jsonEncode(diff));
}

const _first = 'first password', _admin = 'admin password', _own = 'temporary 1';
final _student = 'a' * 20, _maths = 'b' * 20, _physics = 'c' * 20, _s1 = 'd' * 20, _s2 = 'e' * 20;

Map<String, String?> _records() => {
  'people/$_student': jsonEncode({'id': _student, 'name': 'Student One', 'roll': 'R-1'}),
  for (final (id, name) in [(_maths, 'Maths'), (_physics, 'Physics')])
    'courses/$id': jsonEncode({
      'id': id, 'colour': 'teal', 'name': name, 'batch': '', 'group': 'A', 'section': 'A', 'room': '', 'grace': 0, //
      'ids': [_student], 'slots': <Object>[],
    }),
  for (final (id, cid) in [(_s1, _maths), (_s2, _physics)])
    'sessions/$id': jsonEncode({
      'id': id, 'cid': cid, 'topic': '', 'date': '2026-12-01', 'start': '09:00', 'grace': 0, 'closed': 0, //
      'created': 1, 'ids': [_student], 'marks': <String, Object>{}, 'log': <Object>[],
    }),
};

Future<App> _signedIn(FakeDevice device, Backend backend, {bool online = false}) async {
  final app = App(device, backend: backend)
    ..online = online
    ..chosen = 'admin';
  await app.signIn('admin', _first);
  await app.changePassword({'current': _first, 'password': _admin, 'again': _admin});
  for (final (user, name) in [('bilal', 'Bilal'), ('sara', 'Sara')]) {
    app.setAccounts(await app.rpc('create', {'user': user, 'name': name, 'password': _own}));
    await app.saveAllocation(await app.allocation(user), _records());
  }
  return app;
}

Backend _offline(FakeDevice device) {
  const salt = 'c2FsdHNhbHQ=';
  return Backend(device, portal: Portal(_Rows(device), device.pbkdf2,
      adminSalt: salt, adminHash: FakeDevice.fakeHash(_first, salt)));
}

/// Both teachers lose one course; then the second of three requests fails.
Future<void> _several(App app) async {
  Future<Json> rows(String user) async => (await app.rpc('inspect', {'owner': user}))['rows'] as Json;
  await app.deleteCoursesOf({'bilal': {_maths}, 'sara': {_maths}});
  for (final user in ['bilal', 'sara']) {
    expect((await rows(user)).keys.toSet(), {'prefs', 'people/$_student', 'courses/$_physics', 'sessions/$_s2'});
  }
  await expectLater(app.deleteTeachers(['bilal', 'nobody', 'sara']),
      throwsA(isA<AppError>().having((e) => e.message, 'message', startsWith('Stopped after 1 of 3 teachers.'))));
  expect((await rows('sara')).keys, contains('courses/$_physics'));
}

Future<void> _deletes(App app) async {
  Future<Json> rows(String user) async => (await app.rpc('inspect', {'owner': user}))['rows'] as Json;
  final other = await rows('sara'), a = await app.allocation('bilal');
  await app.deleteCourse(a, a.register.courses[_maths]!);
  final left = await rows('bilal');
  expect(left.keys.toSet(), {'prefs', 'people/$_student', 'courses/$_physics', 'sessions/$_s2'});
  await app.deleteTeachers(['bilal']);
  expect(await rows('sara'), other);
  expect(app.teacher('sara')!.active, isTrue);
}

void main() {
  test('This device removes the account and its records', () async {
    final device = FakeDevice(), app = await _signedIn(device, _offline(device));
    await _deletes(app);
    expect(app.accounts.map((a) => a.user), ['sara']);
    expect(device.rows.keys.where((k) => k.startsWith('space/')), hasLength(6));
    expect(device.rows.keys, isNot(contains('account/bilal')));
    await expectLater(app.rpc('remove', {'user': 'admin'}), throwsA(isA<AppError>()));
    app.lock();
    app.chosen = 'teacher';
    await expectLater(app.signIn('bilal', _own), throwsA(isA<AppError>()));
    await app.signIn('sara', _own);
    await expectLater(app.rpc('remove', {'user': 'sara'}), throwsA(isA<AppError>()));
    app.dispose();
  });

  test('The campus server erases the records and blocks sign-in', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    final cloud = Directory('../cloud');
    if (!cloud.existsSync()) return markTestSkipped('The original cloud folder is missing.');
    final server = await Process.start('node', ['--no-warnings', 'test/support/campus.mjs', cloud.absolute.path, _first]);
    addTearDown(server.kill);
    final line = await server.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    final url = Uri.parse('http://127.0.0.1:${line.split(':').last}/api');
    final device = FakeDevice(campus: 'https://campus.example.edu');
    var busy = false;
    final app = await _signedIn(device, online: true,
        Backend(device, exchange: (_, token, op, args) async => busy && args['cmd'] == 'headcount'
            ? {'ok': false, 'code': 'connection', 'error': 'Campus unavailable. Please retry.'}
            : Campus.post(url, token, op, args)));
    await app.rpc('directory', {
      'cmd': 'add', 'batch': 'SP24-BAI', 'section': 'A', //
      'items': [{'name': 'Two', 'roll': 'SP24-BAI-002'}, {'name': 'Three', 'roll': 'SP24-BAI-003'}],
    });
    final total = await app.campusHeadcount();
    expect(total, 3);
    busy = true;
    expect(await app.campusHeadcount(), total);
    await app.rpc('create', {'user': 'spare', 'name': 'Spare', 'password': _own});
    app.setAccounts(await app.rpc('home'));
    await app.saveAllocation(await app.allocation('spare'), _records());
    final spare = await app.allocation('spare');
    await app.removeFromCourse(spare, spare.register.courses[_physics]!, {_student});
    expect((await app.allocation('spare')).register.courses[_physics]!.ids, isEmpty);
    await app.deleteCoursesOf({'spare': {_maths, _physics}});
    final emptied = (await app.allocation('spare')).register;
    expect((emptied.courses.length, emptied.sessions.length, emptied.people.length), (0, 0, 1));
    app.page = Place('batches', batch: BatchPage(term: 1, counts: {}, batch: 'SP24-BAI'));
    await app.removeFaces(['SP24-BAI-002', 'SP24-BAI-003']);
    app.page = Place('home');
    await _deletes(app);
    final gone = app.teacher('bilal')!;
    expect((gone.active, gone.classes, gone.people, gone.sessions), (false, 0, 0, 0));
    expect((await app.rpc('inspect', {'owner': 'bilal'}))['rows'], isEmpty);
    app.lock();
    app.chosen = 'teacher';
    await expectLater(app.signIn('bilal', _own), throwsA(isA<AppError>()));
    app.dispose();
  });

  test('Several courses and teachers on this device', () async {
    final device = FakeDevice(), app = await _signedIn(device, _offline(device));
    await _several(app);
    expect(app.accounts.map((a) => a.user), ['sara']);
    app.dispose();
  });

  testWidgets('Select all and Delete all', (t) async {
    final font = File('assets/fonts/DM.ttf').readAsBytesSync();
    await (FontLoader('DM')..addFont(Future.value(ByteData.sublistView(font)))).load();
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 3600);
    final device = FakeDevice();
    final app = (await t.runAsync(() => _signedIn(device, _offline(device))))!;
    // A second student, so that a part of a list can be chosen.
    final two = 'f' * 20;
    await t.runAsync(() async {
      final a = await app.allocation('bilal');
      await app.saveAllocation(a, {
        'people/$two': jsonEncode({'id': two, 'name': 'Student Two', 'roll': 'R-2'}),
        'courses/$_maths': jsonEncode({...a.register.courses[_maths]!.json, 'ids': [_student, two]}),
      });
    });
    await t.pumpWidget(FaceAttend(app));
    Future<void> settle() async {
      for (var i = 0; i < 16; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
        await t.pump(const Duration(milliseconds: 60));
      }
      expect(t.takeException(), isNull);
    }

    Future<void> tap(String text) async {
      await t.tap(find.text(text).hitTestable().last);
      await settle();
    }

    Future<void> type(String v) async {
      await t.enterText(find.descendant(
          of: find.byKey(const ValueKey<String>('confirm')).last, matching: find.byType(EditableText)), v);
      await settle();
    }

    Future<Register> register(String user) async =>
        Register.fromRows((await t.runAsync(() => app.rpc('inspect', {'owner': user})))!['rows'] as Json);

    const shots = String.fromEnvironment('SHOTS');
    Future<void> shot(String name, {bool sheet = true}) async {
      if (shots.isEmpty) return;
      final view = t.binding.renderViews.first;
      final layer = view.debugLayer! as OffsetLayer;
      final png = (await t.runAsync(() async =>
          (await layer.toImage(Rect.fromLTWH(0, sheet ? 2700 : 0, 360, 900))).toByteData(format: ui.ImageByteFormat.png)))!;
      File('$shots/$name.png').writeAsBytesSync(png.buffer.asUint8List());
    }

    // A student who dropped the course: chosen from the list, then another from the roster.
    await settle();
    final full = await register('bilal');
    await tap('Bilal');
    await tap('Course assignments');
    await tap('Maths');
    await tap('Remove students');
    await t.tap(find.textContaining('Student Two').hitTestable().last);
    await settle();
    await shot('drop');
    await tap('Remove selected');
    await tap('Remove from course');
    expect((await register('bilal')).courses[_maths]!.ids, [_student]);
    await tap('Bilal');
    await tap('Course assignments');
    await tap('Maths');
    await tap('View roster / edit names');
    await tap(full.people[_student]!.name);
    await shot('drop-one');
    await tap('Remove from course');
    await tap('Remove from course');
    final dropped = await register('bilal');
    expect(dropped.courses[_maths]!.ids, isEmpty);
    expect(dropped.people, hasLength(2));
    expect(jsonEncode(dropped.sessions), jsonEncode(full.sessions));
    expect(ownCourses(dropped, dropped.people[_student]!.roll, 'Bilal').where((c) => c['id'] == _maths && c['active'] == true),
        isEmpty);
    await t.runAsync(() async =>
        app.saveAllocation(await app.allocation('bilal'), {'courses/$_maths': jsonEncode(full.courses[_maths]!.json)}));

    // Students of a course: clear, then all, then save.
    await settle();
    await shot('teachers', sheet: false);
    await tap('Bilal');
    await tap('Course assignments');
    await tap('Maths');
    expect(find.text('2 selected'), findsOneWidget);
    await shot('students');
    await tap('Clear all');
    expect(find.text('0 selected'), findsOneWidget);
    await tap('Select all');
    expect(find.text('2 selected'), findsOneWidget);
    await tap('Clear all');
    await tap('Save assignment');
    expect((await register('bilal')).courses[_maths]!.ids, isEmpty);
    expect((await register('bilal')).people, hasLength(2));

    // One of two courses. The other and its session stay.
    await tap('Bilal');
    await tap('Course assignments');
    await shot('courses');
    await tap('Select');
    await shot('select');
    await tap('Delete selected');
    expect(find.text('Select at least one.'), findsOneWidget);
    await t.tap(find.textContaining('Maths ·').hitTestable().last);
    await settle();
    await tap('Delete selected');
    await shot('confirm');
    await tap('Delete 1 course');
    expect((await register('bilal')).courses, hasLength(2));
    await type('no');
    await tap('Delete 1 course');
    expect((await register('bilal')).courses, hasLength(2));
    await type('delete');
    await tap('Delete 1 course');
    var left = await register('bilal');
    expect(left.courses.keys, [_physics]);
    expect(left.sessions.keys, [_s2]);

    // Sessions of one teacher.
    await tap('Sara');
    await tap('Open records');
    await tap('Session history');
    await shot('history', sheet: false);
    await tap('Delete all (2)');
    await type('DELETE');
    await tap('Delete 2 sessions');
    left = await register('sara');
    expect(left.sessions, isEmpty);
    expect(left.courses, hasLength(2));
    await t.runAsync(app.backAdmin);
    await settle();

    // Every student off one course, then all courses.
    await tap('Sara');
    await tap('Course assignments');
    await tap('Maths');
    await tap('View roster / edit names');
    await tap('Remove all (1)');
    await tap('Remove from course');
    left = await register('sara');
    expect(left.courses[_maths]!.ids, isEmpty);
    expect(left.courses[_physics]!.ids, [_student]);
    expect(left.people, hasLength(1));
    await tap('Sara');
    await tap('Course assignments');
    await tap('Delete all (2)');
    await type('DELETE');
    await tap('Delete 2 courses');
    expect((await register('sara')).courses, isEmpty);

    // Only the teachers found by the search are offered.
    app.page.query = 'sar';
    app.touch();
    await settle();
    expect(find.text('Delete all (1)'), findsOneWidget);
    app.page.query = '';
    app.touch();
    await settle();
    await tap('Select');
    await tap('Select all');
    await tap('Delete selected');
    await type('DELETE');
    await tap('Delete 2 teachers');
    expect(app.accounts, isEmpty);
    expect(app.me!.isAdmin, isTrue);
    expect(find.text('Select'), findsNothing);
    await t.pumpWidget(const SizedBox());
    app.dispose();
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('The buttons ask first', (t) async {
    final font = File('assets/fonts/DM.ttf').readAsBytesSync();
    await (FontLoader('DM')..addFont(Future.value(ByteData.sublistView(font)))).load();
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(412, 2600);
    final device = FakeDevice();
    final app = (await t.runAsync(() => _signedIn(device, _offline(device))))!;
    await t.pumpWidget(FaceAttend(app));
    Future<void> settle() async {
      for (var i = 0; i < 16; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
        await t.pump(const Duration(milliseconds: 60));
      }
      expect(t.takeException(), isNull);
    }

    Future<void> tap(String text) async {
      await t.tap(find.text(text).hitTestable().last);
      await settle();
    }

    await settle();
    await tap('Bilal');
    await tap('Course assignments');
    await tap('Maths');
    await tap('Delete course');
    expect(find.textContaining('Its 1 attendance session will also be deleted.'), findsOneWidget);
    expect(app.teacher('bilal')!.classes, 2);
    await tap('Delete course');
    expect(app.teacher('bilal')!.classes, 1);

    await tap('Bilal');
    await tap('Delete teacher');
    Future<void> confirm(String v) async {
      await t.enterText(find.descendant(
          of: find.byKey(const ValueKey<String>('confirm')).last, matching: find.byType(EditableText)), v);
      await tap('Delete teacher');
    }

    await confirm('sara');
    expect(app.accounts, hasLength(2));
    await confirm('bilal');
    expect(app.accounts.map((a) => a.user), ['sara']);
    await t.pumpWidget(const SizedBox());
    app.dispose();
    await t.pump(const Duration(seconds: 10));
  });
}
