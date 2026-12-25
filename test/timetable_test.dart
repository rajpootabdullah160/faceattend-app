// The Fall 2026 timetable goes in through the ordinary administrator requests,
// on this device and on the original campus worker (needs Node 22+ and `cloud`).
import 'dart:convert';
import 'dart:io';

import 'package:faceattend/app/app.dart';
import 'package:faceattend/services/backend.dart';
import 'package:faceattend/services/campus.dart';
import 'package:faceattend/services/portal.dart';
import 'package:faceattend/ui/shell.dart';
import 'package:flutter/material.dart';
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

const _first = 'first password', _admin = 'admin password', _temporary = 'temporary 1';

/// Meetings in the sample timetable: teacher, course, section, day (Sunday is 0), start.
const _printed = [
  ('teacher.018', 'CSC241 Object Oriented Programming', 'SP26-BCS A', 6, '12:30'),
  ('teacher.013', 'CSC323 Operating Systems Lab', 'FA26-BCS A', 3, '11:30'),
  ('teacher.067', 'CSC291 Software Engineering', 'FA25-BSE A', 3, '13:00'),
  ('teacher.092', 'CSC410 Professional Practices', 'FA22-BDS', 2, '08:30'),
  ('teacher.030', 'CSC262 Artificial Intelligence Lab', 'SP25-BDS', 4, '13:00'),
  ('teacher.076', 'CSC211 Data Structures', 'FA25-BSE A', 1, '08:30'),
];

void _check(Register Function(String user) open, List<Account> accounts, Timetable table) {
  expect(accounts, hasLength(table.teachers.length));
  expect(accounts.every((a) => a.temp && a.active), isTrue);
  for (final t in table.teachers) {
    final reg = open(t['user']);
    expect(reg.courses, hasLength((t['courses'] as List).length), reason: t['user']);
    expect(reg.prefs.name, t['name']);
  }
  for (final (user, name, section, day, time) in _printed) {
    final c = open(user).courses.values.singleWhere((c) => c.name == name && c.section.replaceAll(' · ', ' ') == section);
    expect(c.slots.any((s) => s.day == day && s.time == time), isTrue, reason: '$user $name');
  }
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    rootBundle.clear();
  });

  testWidgets('Administrator adds the timetable on this device', (t) async {
    final font = File('assets/fonts/DM.ttf').readAsBytesSync();
    await (FontLoader('DM')..addFont(Future.value(ByteData.sublistView(font)))).load();
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(412, 9000);
    final device = FakeDevice();
    const salt = 'c2FsdHNhbHQ=';
    final app = App(device, backend: Backend(device, portal: Portal(_Rows(device), device.pbkdf2,
        adminSalt: salt, adminHash: FakeDevice.fakeHash(_first, salt))));
    await app.start();
    await t.pumpWidget(FaceAttend(app));
    Future<void> settle() async {
      for (var i = 0; i < 400; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
        await t.pump(const Duration(milliseconds: 60));
        if (i > 14 && !app.occupied) break;
      }
      expect(t.takeException(), isNull);
    }

    Future<void> fill(Map<String, String> v) async {
      for (final e in v.entries) {
        await t.enterText(
            find.descendant(of: find.byKey(ValueKey<String>(e.key)).last, matching: find.byType(EditableText)), e.value);
      }
      await t.pump();
    }

    Future<void> tap(String text) async {
      await t.tap(find.text(text).hitTestable().last);
      await settle();
    }

    await fill({'user': 'admin', 'password': _first});
    await tap('Sign in as administrator');
    await fill({'password': _admin, 'again': _admin});
    await tap('Save and continue');

    // Somebody else already has one of the usernames, and one teacher has an account of their own.
    await app.rpc('create', {'user': 'teacher.078', 'name': 'Another Person', 'password': _temporary});
    await tap('Refresh');
    await tap('Fall 2026 timetable');
    await fill({'password': _temporary, 'again': 'temporary 2'});
    await tap('Add timetable');
    expect(find.text('Passwords do not match.'), findsOneWidget);
    await fill({'again': _temporary});
    await tap('Add timetable');
    expect(find.textContaining('124 teachers and 389 courses added.'), findsOneWidget);
    expect(find.textContaining('someone else: teacher.078'), findsOneWidget);

    final table = await app.readTimetable(Timetable.fall2026);
    device.rows.remove('account/teacher.078');
    final before = jsonEncode(device.rows);
    app.closeSheet();
    app.lock();
    await settle();

    // A second run after an interruption only adds what is missing.
    final again = App(device, backend: Backend(device, portal: Portal(_Rows(device), device.pbkdf2)));
    again.chosen = 'admin';
    await again.signIn('admin', _admin);
    final done = await again.addTimetable(table, _temporary);
    expect((done.teachers, done.courses), (1, 1));
    final changed = (jsonDecode(before) as Json).entries.where((e) =>
        !const ['account/admin', 'audit'].contains(e.key) && device.rows[e.key] != e.value);
    expect(changed, isEmpty);
    final data = <String, Register>{};
    for (final a in again.accounts) {
      data[a.user] = Register.fromRows((await again.rpc('inspect', {'owner': a.user}))['rows'] as Json);
    }
    _check((u) => data[u]!, again.accounts, table);

    // A teacher signs in, sets a password and sees the week.
    again.lock();
    again.chosen = 'teacher';
    await again.signIn('teacher.018', _temporary);
    expect(again.me!.temp, isTrue);
    await again.changePassword({'password': 'my own password', 'again': 'my own password'});
    expect(again.db.scheduled('2026-12-26').map((d) => d.time), ['12:30', '14:30']);
    again.lock();
    await t.pumpWidget(const SizedBox());
    again.dispose();
    app.dispose();
  });

  test('The campus server accepts the timetable', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    final cloud = Directory('../cloud');
    if (!cloud.existsSync()) return markTestSkipped('The original cloud folder is missing.');
    final server = await Process.start('node', ['--no-warnings', 'test/support/campus.mjs', cloud.absolute.path, _first]);
    addTearDown(server.kill);
    final line = await server.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    final url = Uri.parse('http://127.0.0.1:${line.split(':').last}/api');
    final device = FakeDevice(campus: 'https://campus.example.edu');
    final app = App(device, backend: Backend(device, exchange: (_, token, op, args) => Campus.post(url, token, op, args)))
      ..online = true
      ..chosen = 'admin';
    await app.signIn('admin', _first);
    await app.changePassword({'current': _first, 'password': _admin, 'again': _admin});
    final table = await app.readTimetable(Timetable.fall2026);
    final done = await app.addTimetable(table, _temporary);
    expect((done.teachers, done.courses, done.taken.length), (125, 390, 0));
    final data = <String, Register>{};
    for (final a in app.accounts) {
      data[a.user] = Register.fromRows((await app.rpc('inspect', {'owner': a.user}))['rows'] as Json);
    }
    _check((u) => data[u]!, app.accounts, table);
    expect(data['teacher.013']!.courses.values.where((c) => c.batch == 'FA26-BCS'), isNotEmpty);
    app.dispose();
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('Teachers with an earlier account keep it', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    final cloud = Directory('../cloud');
    if (!cloud.existsSync()) return markTestSkipped('The original cloud folder is missing.');
    final server = await Process.start('node', ['--no-warnings', 'test/support/campus.mjs', cloud.absolute.path, _first]);
    addTearDown(server.kill);
    final line = await server.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    final url = Uri.parse('http://127.0.0.1:${line.split(':').last}/api');
    final device = FakeDevice(campus: 'https://campus.example.edu');
    final app = App(device, backend: Backend(device, exchange: (_, token, op, args) => Campus.post(url, token, op, args)))
      ..online = true
      ..chosen = 'admin';
    await app.signIn('admin', _first);
    await app.changePassword({'current': _first, 'password': _admin, 'again': _admin});
    const own = 'an earlier password', student = 'aaaaaaaaaaaaaaaaaaaa', course = 'bbbbbbbbbbbbbbbbbbbb';
    app.setAccounts(await app.rpc('create', {'user': 'earlier.one', 'name': 'Earlier One', 'password': own}));
    app.setAccounts(await app.rpc('create', {'user': 'earlier.two', 'name': 'Earlier Two', 'password': own}));
    await app.saveAllocation(await app.allocation('earlier.two'), {
      'people/$student': jsonEncode({'id': student, 'name': 'Student One', 'roll': 'SP24-BAI-900'}),
      'courses/$course': jsonEncode({
        'id': course, 'colour': 'teal', 'name': 'MAD', 'batch': 'SP24-BAI', 'group': '', 'section': 'SP24-BAI', //
        'room': '', 'grace': 0, 'ids': [student], 'slots': <Object>[],
      }),
    });
    Future<Json> rows(String user) async => (await app.rpc('inspect', {'owner': user}))['rows'] as Json;
    final before = await rows('earlier.two'), table = await app.readTimetable(Timetable.fall2026);
    final done = await app.addTimetable(table, _temporary);
    expect((done.teachers, done.courses, done.taken.length), (123, 390, 0));
    expect(done.reused.toSet(), {'earlier.one', 'earlier.two'});
    expect(app.accounts, hasLength(125));
    expect(app.accounts.where((a) => const ['teacher.006', 'teacher.018'].contains(a.user)), isEmpty);
    final after = await rows('earlier.two');
    for (final e in before.entries) {
      expect(after[e.key], e.value, reason: e.key);
    }
    expect(Register.fromRows(after).courses, hasLength(3));
    expect(Register.fromRows(await rows('earlier.one')).courses, hasLength(4));
    final second = await app.addTimetable(table, _temporary);
    expect((second.teachers, second.courses), (0, 0));
    app.lock();
    app.chosen = 'teacher';
    await app.signIn('earlier.one', own);
    app.dispose();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
