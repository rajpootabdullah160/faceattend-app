// Student sign-in, campus area, photo check and every new screen, on this device and on the new campus server.
import 'dart:convert';
import 'dart:io';

import 'package:faceattend/app/app.dart';
import 'package:faceattend/domain/outlook.dart';
import 'package:faceattend/services/backend.dart';
import 'package:faceattend/services/campus.dart';
import 'package:faceattend/services/portal.dart';
import 'package:faceattend/ui/screens/session.dart';
import 'package:faceattend/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_camera.dart';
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

const _first = 'first password', _admin = 'admin password', _temp = 'temporary 1', _own = 'my own words';
const _campus = {'lat': 33.6511, 'lng': 73.1555, 'radius': 200};
final _one = 'a' * 20, _two = 'b' * 20, _maths = 'c' * 20, _open = 'd' * 20;

Map<String, String?> _records() => {
  for (final (id, name, roll, person) in [(_one, 'Student One', 'SP24-BAI-001', 1), (_two, 'Student Two', 'SP24-BAI-002', 2)])
    'people/$id': jsonEncode({
      'id': id, 'name': name, 'roll': roll, 'consent': '2026-12-01', //
      'face': [FakeFaces.vector(person, 1), FakeFaces.vector(person, 2)],
    }),
  'courses/$_maths': jsonEncode({
    'id': _maths, 'colour': 'teal', 'name': 'Maths', 'batch': '', 'group': 'A', 'section': 'A', 'room': 'Lab 1', 'grace': 0, //
    'ids': [_one, _two], 'slots': [{'day': 1, 'time': '09:00'}],
  }),
  for (var i = 0; i < 6; i++)
    'sessions/${'$i' * 20}': jsonEncode({
      'id': '$i' * 20, 'cid': _maths, 'topic': 'Topic $i', 'date': '2026-12-0${i + 1}', 'start': '09:00', 'grace': 0, //
      'closed': 1, 'created': 1, 'ids': [_one, _two], 'log': <Object>[],
      'marks': {
        _one: {'v': i < 4 ? 'P' : 'A', 't': '', 'o': '', 'm': 'Manual', 'n': 'private note'},
        _two: {'v': 'P', 't': '', 'o': '', 'm': 'Manual', 'n': ''},
      },
    }),
};

Map<String, String?> _live() => {
  'sessions/$_open': jsonEncode({
    'id': _open, 'cid': _maths, 'topic': '', 'date': today(), 'start': '08:00', 'grace': 0, //
    'closed': 0, 'created': nowMs(), 'ids': [_one, _two], 'marks': <String, Object>{}, 'log': <Object>[],
  }),
};

Matcher _error(String text) => throwsA(isA<AppError>().having((e) => e.message, 'message', contains(text)));

/// The administrator gives sign-ins and sets the area, the teacher is held to it, the student sees only their own marks.
Future<void> _story(App app, FakeDevice device) async {
  app.chosen = 'admin';
  await app.signIn('admin', _first);
  await app.changePassword({'current': _first, 'password': _admin, 'again': _admin});
  expect(app.modern, isTrue);
  app.setAccounts(await app.rpc('create', {'user': 'bilal', 'name': 'Bilal', 'password': _temp}));
  await app.saveAllocation(await app.allocation('bilal'), {..._records(), ..._live()});

  final given = await app.studentLogins([
    {'roll': 'SP24-BAI-001', 'name': 'Student One'}, {'roll': 'SP24-BAI-002', 'name': 'Student Two'}, //
  ]);
  expect([for (final x in given) x.roll], ['SP24-BAI-001', 'SP24-BAI-002']);
  expect(given[0].password, isNot(given[1].password));
  expect([for (final x in await app.studentAccounts()) x['user']], unorderedEquals(['sp24-bai-001', 'sp24-bai-002']));
  expect([for (final t in app.accounts) t.user], ['bilal']);
  final classes = await app.studentsByClass();
  expect({for (final k in classes.keys) k: [for (final x in classes[k]!) x['roll']]}, {'SP24-BAI': ['SP24-BAI-001', 'SP24-BAI-002']});
  // Creating it again replaces the password.
  final again = await app.studentLogins([{'roll': 'SP24-BAI-001', 'name': 'Student One'}]);
  await app.saveArea(_campus);
  expect(app.area, _campus);
  app.lock();

  app.chosen = 'student';
  await expectLater(app.signIn('sp24-bai-001', given[0].password), throwsA(isA<AppError>()));
  await app.signIn('SP24-BAI-001', again[0].password);
  expect(app.me!.temp, isTrue);
  await app.changePassword({'current': again[0].password, 'password': _own, 'again': _own});
  await app.loadOwn();
  expect(app.ownError, '');
  final c = app.own!.single;
  expect((c.name, c.teacher, c.sessions.length, c.outlook.here, c.outlook.level), ('Maths', 'Bilal', 6, 4, Risk.low));
  expect(jsonEncode(app.own), isNot(anyOf(contains('Student Two'), contains('private note'), contains('face'))));
  await app.switchReminders();
  expect([for (final x in device.reminders) x['minute']], [530, 480]);
  for (final (op, args) in [
    ('inspect', {'owner': 'bilal'}), ('students', <String, Object>{}), ('place', {'place': null}), //
    ('create', {'user': 'eve', 'name': 'Eve', 'password': _temp}), ('remove', {'user': 'bilal'}),
  ]) {
    await expectLater(app.rpc(op, args), throwsA(isA<AppError>()), reason: op);
  }
  await app.switchReminders();
  expect(device.reminding, isFalse);
  app.lock();
  expect(app.own, isNull);

  app.chosen = 'teacher';
  await expectLater(app.signIn('sp24-bai-001', _own), throwsA(isA<AppError>()));
  await app.signIn('bilal', _temp);
  await app.changePassword({'current': _temp, 'password': _own, 'again': _own});
  expect(app.area, _campus);
  final s = app.db.sessions[_open]!;
  device.place = {'lat': 33.70, 'lng': 73.1555, 'acc': 10.0};
  await expectLater(app.startGate(s), _error('outside the campus area'));
  // The service checks too, in case the app does not.
  await expectLater(app.rpc('begin', {'sid': s.id, 'revision': app.me!.revision}), throwsA(isA<AppError>()));
  await expectLater(app.rpc('begin', {'sid': s.id, 'revision': app.me!.revision, 'at': device.place}), throwsA(isA<AppError>()));
  expect(app.gate, isNull);
  app.lock();

  app.chosen = 'admin';
  await app.signIn('admin', _admin);
  await app.deleteAccounts(['sp24-bai-001']);
  expect([for (final x in await app.studentAccounts()) x['user']], ['sp24-bai-002']);
  await app.saveArea(null);
  expect(app.area, isNull);
  await app.deleteTeachers(['bilal']);
  expect(app.accounts, isEmpty);
  app.lock();
  app.chosen = 'student';
  await expectLater(app.signIn('sp24-bai-001', _own), throwsA(isA<AppError>()));
}

App _onDevice(FakeDevice device, {FakeFaces? faces}) {
  const salt = 'c2FsdHNhbHQ=';
  return App(device, backend: Backend(device, portal: Portal(_Rows(device), device.pbkdf2,
      adminSalt: salt, adminHash: FakeDevice.fakeHash(_first, salt))),
      scanner: (app) => Scanner(app, feed: FakeCamera(), engine: faces ?? FakeFaces(device)))..online = false;
}

void main() {
  test('On this device', () async {
    final device = FakeDevice(), app = _onDevice(device);
    await _story(app, device);
    app.dispose();
  });

  test('On the new campus server', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    final server = await Process.start('node',
        ['--no-warnings', 'test/support/campus.mjs', Directory('campus').absolute.path, _first]);
    addTearDown(server.kill);
    final line = await server.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    final url = Uri.parse('http://127.0.0.1:${line.split(':').last}/api');
    final device = FakeDevice(campus: 'https://campus.example.edu');
    final app = App(device, backend: Backend(device, exchange: (_, token, op, args) => Campus.post(url, token, op, args)))
      ..online = true;
    await _story(app, device);
    // Students leave the campus list with their sign-ins.
    app.chosen = 'admin';
    await app.signIn('admin', _admin);
    await app.rpc('directory', {
      'cmd': 'add', 'batch': 'SP24-BAI', 'section': 'A', //
      'items': [for (var i = 2; i < 60; i++) {'name': 'S $i', 'roll': 'SP24-BAI-${pad3(i)}'}],
    });
    // The campus list counts too, each student once, and a number without a class comes last.
    await app.rpc('directory', {
      'cmd': 'add', 'batch': 'FA24-BAI', 'section': 'A', 'items': [{'name': 'Z', 'roll': 'FA24-BAI-009'}], //
    });
    app.setAccounts(await app.rpc('create', {'user': 'sara', 'name': 'Sara', 'password': _temp}));
    final own = _records()..['people/$_one'] = jsonEncode({'id': _one, 'name': 'Guest', 'roll': 'X-1'});
    await app.saveAllocation(await app.allocation('sara'), own);
    final classes = await app.studentsByClass();
    expect({for (final k in classes.keys) k: classes[k]!.length}, {'FA24-BAI': 1, 'SP24-BAI': 58, 'Other students': 1});
    expect(classes.keys, ['FA24-BAI', 'SP24-BAI', 'Other students']);
    await app.deleteTeachers(['sara']);
    app.page = Place('batches', batch: BatchPage(term: 1, counts: {}, batch: 'SP24-BAI'));
    await app.deleteStudents([for (var i = 2; i < 59; i++) 'SP24-BAI-${pad3(i)}']);
    expect((await app.campusCall('list'))['items'], hasLength(1));
    expect(await app.studentAccounts(), isEmpty);
    app.dispose();
  });

  testWidgets('Screens and the photo check', (t) async {
    final font = File('assets/fonts/DM.ttf').readAsBytesSync();
    await (FontLoader('DM')..addFont(Future.value(ByteData.sublistView(font)))).load();
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 3600);
    addTearDown(t.view.reset);
    final device = FakeDevice(), faces = FakeFaces(device), app = _onDevice(device, faces: faces);
    await t.pumpWidget(FaceAttend(app));
    await t.runAsync(app.start);
    app.online = false;
    Future<void> settle([int ms = 25]) async {
      for (var i = 0; i < 16; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
        await t.pump(Duration(milliseconds: ms));
      }
      expect(t.takeException(), isNull);
    }

    Future<void> tap(String text) async {
      final f = find.textContaining(text).hitTestable();
      if (f.evaluate().isEmpty) {
        fail('Nothing to tap named "$text" among: '
            '${find.byType(RichText).evaluate().map((e) => (e.widget as RichText).text.toPlainText()).join(' | ')}');
      }
      await t.tap(f.last);
      await settle();
    }

    app.chosen = 'admin';
    await t.runAsync(() async {
      await app.signIn('admin', _first);
      await app.changePassword({'current': _first, 'password': _admin, 'again': _admin});
      app.setAccounts(await app.rpc('create', {'user': 'bilal', 'name': 'Bilal', 'password': _temp}));
      await app.saveAllocation(await app.allocation('bilal'), {..._records(), ..._live()});
      app.setAccounts(await app.rpc('home'));
    });
    app.go(Place('home'), reset: true);
    await settle();
    await tap('Campus area');
    device.place = {'lat': 33.6511, 'lng': 73.1555, 'acc': 12.0};
    await tap('Use my present location');
    await tap('Save area');
    expect(app.area!['lat'], 33.6511);
    // The home page stays short. Delete all is only there when every teacher is on the page.
    expect(find.textContaining('Delete all (1)'), findsOneWidget);
    await t.runAsync(() async {
      for (var i = 1; i < 8; i++) {
        app.setAccounts(await app.rpc('create', {'user': 'z.teacher$i', 'name': 'Zed $i', 'password': _temp}));
      }
    });
    app.touch();
    await settle();
    expect(find.textContaining('@z.teacher'), findsNWidgets(4));
    expect(find.textContaining('Delete all'), findsNothing);
    await tap('View all 8 teachers');
    expect(find.textContaining('@z.teacher'), findsNWidgets(7));
    expect(find.textContaining('Delete all (8)'), findsOneWidget);
    app.goBack();
    await settle();
    expect(find.text('Administration'), findsOneWidget);
    await tap('Student sign-ins');
    await tap('Create sign-ins');
    expect(find.textContaining('SP24-BAI · 2 students'), findsWidgets);
    await tap('Choose students');
    await tap('Create sign-ins');
    await settle();
    expect(find.textContaining('First passwords'), findsWidgets);
    await tap('Save list as CSV');
    app.lock();
    await settle();
    await tap('Student');
    expect(find.text('Sign in as student'), findsOneWidget);

    // A photo held in front of the camera is never marked.
    app.chosen = 'teacher';
    await t.runAsync(() async {
      await app.signIn('bilal', _temp);
      await app.changePassword({'current': _temp, 'password': _own, 'again': _own});
    });
    await settle();
    for (final page in [Place('alerts'), Place('reports', cid: _maths), Place('settings'), Place('session', id: _open)]) {
      app.go(page);
      await settle();
    }
    await tap('Teacher scan');
    app.closeSheet();
    app.sessionMenu();
    await settle();
    await tap('Accuracy trial');
    faces.enter(1);
    await t.runAsync(() async {
      app.scanner.launch(ScanJob(mode: 'single', front: false, sid: _open, trial: (expected: _one, fake: false)));
    });
    await settle();
    await t.runAsync(app.scanner.capture);
    faces.real = .1;
    await t.runAsync(app.scanner.capture);
    await settle();
    expect([for (final x in app.trials) (x.found, x.live)], [(_one, .97), (_one, .1)]);
    expect(app.db.sessions[_open]!.marks, isEmpty);
    app.goBack();
    await settle();

    // Many students at once. A face that looks like a photo is left for the teacher to select.
    faces
      ..real = .97
      ..others = [2, 9];
    Future<List<(bool, bool)>> group() async {
      await t.runAsync(() async => app.scanner.launch(ScanJob(mode: 'group', front: false, sid: _open)));
      await settle();
      expect(app.scanner.feed.front, isFalse);
      await t.runAsync(app.scanner.capture);
      await settle();
      final all = find.text('Select all');
      if (all.evaluate().isNotEmpty) await tap('Select all');
      app.scanner.selectAll();
      final got = [for (final m in app.scanner.matches) (m.open, m.checked)];
      app.goBack();
      await settle();
      return got;
    }

    expect(await group(), [(true, true), (true, true), (false, false)]);
    faces.flat = {0};
    expect(await group(), [(true, true), (true, false), (false, false)]);
    faces
      ..flat = {}
      ..others = []
      ..real = .1;

    await t.runAsync(() => app.startGate(app.db.sessions[_open]!));
    for (var i = 0; i < 30 && app.scanner.gateTitle != 'See your teacher'; i++) {
      await settle(120);
    }
    expect(app.scanner.gateTitle, 'See your teacher');
    // Three people together: a student, a photo of another student and a stranger.
    Future<void> until(String title, String detail) async {
      for (var i = 0; i < 90 && app.scanner.gateDetail != detail; i++) {
        await settle(120);
      }
      expect((app.scanner.gateTitle, app.scanner.gateDetail), (title, detail));
    }

    faces
      ..real = .9
      ..others = [2, 9]
      ..flat = {0};
    await until('Done, Student!', 'Attendance saved. Not recognized: 1. Not a real face: 1.');
    // The second student looks up. The first is not checked in again.
    faces
      ..others = [2]
      ..flat = {};
    await until('Done, Student!', 'Attendance saved. Please pass the tablet.');
    app.scanner.stop();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
    app.dispose();
  });
}

String pad3(int v) => '$v'.padLeft(3, '0');
