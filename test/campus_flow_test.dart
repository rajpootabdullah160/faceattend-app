// Drives the real screens against the original campus worker, from an empty
// database to reports. It needs Node 22+ and the original `cloud` folder.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:faceattend/app/app.dart';
import 'package:faceattend/services/backend.dart';
import 'package:faceattend/services/campus.dart';
import 'package:faceattend/ui/forms.dart';
import 'package:faceattend/ui/screens/session.dart';
import 'package:faceattend/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_camera.dart';
import 'support/fake_device.dart';

void main() {
  const cloud = '../cloud', first = 'first-password-1';
  late Process server;
  late Uri url;
  var connected = true;

  setUpAll(() async {
    final font = File('assets/fonts/DM.ttf').readAsBytes().then(ByteData.sublistView);
    await (FontLoader('DM')..addFont(font)).load();
    if (!Directory(cloud).existsSync()) return;
    server = await Process.start('node', ['--no-warnings', 'test/support/campus.mjs', Directory(cloud).absolute.path, first]);
    server.stderr.transform(utf8.decoder).listen(stderr.write);
    final line = await server.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    url = Uri.parse('http://127.0.0.1:${line.split(':').last}/api');
  });
  tearDownAll(() async {
    if (Directory(cloud).existsSync()) server.kill();
  });

  testWidgets('Administrator and teacher work through a whole class', (t) async {
    HttpOverrides.global = null;
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(412, 3000);
    final device = FakeDevice(campus: 'https://campus.example.edu');
    final app = App(device, backend: Backend(device, exchange: (_, token, op, args) {
      if (!connected) throw const SocketException('offline');
      // Kept connections must live outside the fake clock of the test.
      return Zone.root.run(() => Campus.post(url, token, op, args));
    }), scanner: (app) => Scanner(app, feed: FakeCamera(), engine: FakeFaces(device)));
    final faces = app.scanner.engine as FakeFaces;
    await t.runAsync(app.start);
    await t.pumpWidget(FaceAttend(app));

    Future<void> settle() async {
      for (var i = 0; i < 400; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
        await t.pump(const Duration(milliseconds: 25));
        if (i > 8 && !app.occupied) break;
      }
      await t.pump(const Duration(milliseconds: 400));
      expect(t.takeException(), isNull);
    }

    Future<void> tap(String text) async {
      final f = find.text(text).hitTestable();
      if (f.evaluate().isEmpty) {
        final seen = find.byType(RichText).evaluate().map((e) => (e.widget as RichText).text.toPlainText()).join(' | ');
        fail('Nothing to tap named "$text" among: $seen');
      }
      await t.tap(f.last);
      await settle();
    }

    Finder input(String name) => find.descendant(of: find.byKey(ValueKey<String>(name)).last, matching: find.byType(EditableText));
    Future<void> fill(Map<String, String> values) async {
      for (final e in values.entries) {
        await t.enterText(input(e.key), e.value);
      }
      await t.pump();
    }

    Future<void> choose(String name, String label) async {
      device.choose = (labels, _) async =>
          labels.contains(label) ? labels.indexOf(label) : labels.indexWhere((x) => x.startsWith(label));
      await t.tap(find.byKey(ValueKey<String>(name)).last);
      await settle();
    }

    String visible() => find.byType(RichText).evaluate().map((e) => (e.widget as RichText).text.toPlainText()).join(' | ');
    Future<void> sees(String text) async {
      for (var i = 0; i < 20 && find.textContaining(text).evaluate().isEmpty; i++) {
        await settle();
      }
      if (find.textContaining(text).evaluate().isEmpty) fail('Missing "$text" among: ${visible()}');
    }

    void lacks(String text) => expect(find.textContaining(text), findsNothing, reason: 'Unexpected "$text"');
    Future<void> signIn(String user, String password, String role) async {
      await tap(role);
      await fill({'user': user, 'password': password});
      await tap('Sign in as ${role.toLowerCase()}');
    }

    Future<void> tapTick(String name) async {
      await t.tap(find.byKey(ValueKey<String>(name)).last);
      await settle();
    }

    // ------------------------------------------------ Administrator
    await tap('Sign in as administrator');
    expect(app.unlocked, isFalse);
    await signIn('admin', 'not this one', 'Administrator');
    expect(app.unlocked, isFalse);
    await signIn('admin', first, 'Administrator');
    await sees('Set your password');
    await fill({'password': 'admin password 1', 'again': 'admin password 2'});
    await tap('Save and continue');
    await sees('Set your password');
    await fill({'password': 'admin password 1', 'again': 'admin password 1'});
    await tap('Save and continue');
    await sees('Teacher accounts');
    await sees('Add your first teacher');

    await tap('Create teacher');
    await fill({'name': 'Ayesha Malik', 'user': 'ayesha.malik', 'password': 'temporary 1', 'again': 'temporary 1'});
    await tap('Create portal');
    await sees('@ayesha.malik');
    await sees('First login');

    await tap('Batches & courses');
    await tap('Artificial Intelligence');
    await tap('SP24-BAI');
    await tap('Students (0)');
    await tap('Add students');
    await tap('Import CSV');
    await fill({
      'section': 'A',
      'roster': 'Student ID,Name\nSP24-BAI-001,Aisha Noor\nSP24-BAI-002,Bilal Ahmed\nSP24-BAI-010,Zain Malik',
    });
    await tap('Review students');
    await tap('Approve 3');
    await sees('Students (3)');
    await tap('Add students');
    await tap('One student');
    await fill({'section': 'B', 'roll': 'SP24-BAI-011', 'name': 'Hira Khan'});
    await tap('Review students');
    await tap('Approve 1');
    await sees('Hira Khan');
    await tap('Hira Khan');
    await tap('Edit profile');
    await fill({'name': 'Hira Khan Jr'});
    await tap('Save');
    await sees('Hira Khan Jr');

    Future<void> enroll(String name, int person) async {
      faces.enter(person);
      await tap(name);
      await tap('Enroll face');
      await tapTick('consent');
      await tap('Open camera');
      await sees('Save face');
      await tap('Save face');
    }

    await enroll('Aisha Noor', 1);
    await sees('1 / 4 enrolled');
    await enroll('Zain Malik', 1);
    await sees('Possible duplicate');
    app.closeSheet();
    await settle();
    app.goBack();
    await settle();
    await sees('1 / 4 enrolled');
    await enroll('Zain Malik', 2);
    await sees('2 / 4 enrolled');

    await tap('Courses');
    await tap('Add course');
    await fill({'subject': 'Mobile App Development'});
    await choose('owner', 'Ayesha');
    await tap('Choose students');
    await sees('4 selected');
    await choose('group', 'A');
    await sees('3 selected');
    await fill({'extraRoll': 'FA23-BAI-001', 'extraName': 'Repeat Student'});
    await tap('Add to list');
    await sees('4 selected');
    await tap('Save assignment');
    await sees('Mobile App Development');
    app.goBack();
    await settle();
    app.goBack();
    await settle();
    app.goBack();
    await settle();
    await sees('Teacher accounts');
    await tap('Sign out');

    // ------------------------------------------------ Teacher
    await signIn('ayesha.malik', 'temporary 1', 'Teacher');
    await fill({'password': 'teacher password', 'again': 'teacher password'});
    await tap('Save and continue');
    await sees('Online Campus · Synced');
    await tap('Classes');
    await tap('Mobile App Development');
    await sees('Students (4)');
    final cid = app.db.courses.keys.single;
    await t.runAsync(() => app.newSessionTap(cid));
    await settle();
    await fill({'topic': 'Widgets'});
    await tap('Open register');
    await sees('4 left');
    final sid = app.page.id!, ids = app.db.sessions[sid]!.ids;

    // ------------------------------------------------ Student mode
    await tap('Student mode');
    await sees('2 of 4 faces ready');
    faces.who = null;
    await tapTick('consent');
    await tap('Lock & start check-in');
    faces.asked = () => app.scanner.gateTitle;
    expect(app.gate, isNotNull);
    expect(device.calls.last, 'kiosk true');
    await sees('Keep your face inside the oval.');
    lacks('Bilal');
    faces.enter(1);
    await sees('Done, Aisha!');
    faces.enter(5);
    await sees('Try again');
    final refused = await t.runAsync(() async {
      try {
        await app.rpc('home');
        return false;
      } on AppError {
        return true;
      }
    });
    expect(refused, isTrue, reason: 'A locked tablet must not read the register.');
    app.goBack();
    await settle();
    await sees('Teacher unlock');
    await fill({'password': 'wrong password'});
    await tap('Unlock register');
    expect(app.gate, isNotNull);
    await fill({'password': 'teacher password'});
    await tap('Unlock register');
    expect(app.gate, isNull);
    expect(device.calls, contains('kiosk false'));
    await sees('1 here · 0 absent');
    expect(app.db.sessions[sid]!.mark(ids[0])!.byFace, isTrue);

    // ------------------------------------------------ Teacher scan
    await tap('Teacher scan');
    await tapTick('consent');
    await tap('Open camera');
    faces.enter(2);
    await tap('Scan now');
    await sees('Confirm check-in');
    await tap('Zain Malik');
    await tap('Confirm check-in');
    app.goBack();
    await settle();
    await sees('2 here · 0 absent');

    // The head-turn scan refuses a face that does not move.
    await tap('Teacher scan');
    await choose('mode', 'One student · head turn');
    await tapTick('consent');
    await tap('Open camera');
    faces.asked = () => '';
    await tap('Scan now');
    await sees('Step 2 of 2');
    await tap('Scan now');
    await sees('Move further');
    final move = app.scanner.hint.replaceFirst('Move further: ', '');
    faces.asked = () => move;
    await tap('Scan now');
    await sees('Already checked in');
    app.goBack();
    await settle();

    app.editMark(ids[1]);
    await settle();
    await choose('v', 'Absent');
    await fill({'note': 'Sick leave'});
    await tap('Save attendance');
    await sees('Sick leave');
    await tap('Bulk mark');
    await tap('Mark 1 students');
    await sees('3 here · 1 absent');

    // ------------------------------------------------ No connection
    connected = false;
    app.markStudent(ids[3], 'A').ignore();
    await settle();
    await sees('Waiting to sync');
    expect(device.drafts, isNotEmpty);
    connected = true;
    await tap('Sync now');
    await sees('Online Campus · Synced');
    expect(device.drafts, isEmpty);

    // ------------------------------------------------ Finish, correct, report
    await tap('Finish session');
    await tap('Finish and save');
    await sees('Reopen session');
    await sees('50% attended');
    app.editMark(ids[3]);
    await settle();
    await choose('v', 'Present');
    await fill({'note': 'Was in the lab'});
    await tap('Save attendance');
    await sees('75% attended');
    await tap('Change log');
    await sees('Was in the lab');
    app.closeSheet();
    await settle();
    app.go(Place('reports'), reset: true);
    await settle();
    await tap('Mobile App Development · SP24-BAI · A');
    await sees('75%');
    await tap('Export');
    await tap('Summary CSV');
    expect(device.files.last.$2, contains('SP24-BAI-001'));
    await tap('Export');
    await tap('Print or save PDF');
    expect(device.prints.last, contains('Repeat Student'));

    await tap('History');
    await tap('Mobile App Development · SP24-BAI · A');
    await tap('Reopen session');
    await sees('Bilal Ahmed');
    app.closeSheet();
    await settle();

    // ------------------------------------------------ Another device
    final marks = await t.runAsync(() async {
      final admin = await Campus.post(url, '', 'login', {'user': 'admin', 'password': 'admin password 1', 'role': 'admin'});
      final seen = await Campus.post(url, admin['token'], 'inspect', {'owner': 'ayesha.malik'});
      return (jsonDecode((seen['rows'] as Json)['sessions/$sid'] as String) as Json)['marks'] as Json;
    });
    expect(marks, hasLength(4));

    await tap('Delete');
    await tap('Delete session');
    expect(app.db.sessions, isEmpty);
    app.lock();
    await settle();
    await sees('Sign in');
    lacks('Synced');
    expect(find.byType(Input), findsWidgets);
    await t.pump(const Duration(seconds: 5));
    Campus.reset();
    app.dispose();
    await t.pumpWidget(const SizedBox());
  }, skip: !Directory(cloud).existsSync(), timeout: const Timeout(Duration(minutes: 3)));
}
