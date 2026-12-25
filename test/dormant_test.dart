// Tools the original keeps in its source without an entry point still work here.
import 'dart:convert';
import 'dart:io';

import 'package:faceattend/app/app.dart';
import 'package:faceattend/services/backend.dart';
import 'package:faceattend/services/portal.dart';
import 'package:faceattend/ui/dormant/class_tools.dart';
import 'package:faceattend/ui/dormant/register_tools.dart';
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

void main() {
  testWidgets('Offline administrator with every unlinked tool', (t) async {
    final font = File('assets/fonts/DM.ttf').readAsBytesSync();
    await (FontLoader('DM')..addFont(Future.value(ByteData.sublistView(font)))).load();
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(412, 2600);
    final device = FakeDevice();
    const salt = 'c2FsdHNhbHQ=', first = 'first password';
    final app = App(device, backend: Backend(device, portal: Portal(_Rows(device), device.pbkdf2,
        adminSalt: salt, adminHash: FakeDevice.fakeHash(first, salt))));
    await app.start();
    await t.pumpWidget(FaceAttend(app));
    Future<void> settle() async {
      for (var i = 0; i < 16; i++) {
        await t.pump(const Duration(milliseconds: 60));
      }
      expect(t.takeException(), isNull);
    }

    Finder input(String name) => find.descendant(of: find.byKey(ValueKey<String>(name)).last, matching: find.byType(EditableText));
    Future<void> fill(Map<String, String> v) async {
      for (final e in v.entries) {
        await t.enterText(input(e.key), e.value);
      }
      await t.pump();
    }

    Future<void> tap(String text) async {
      await t.tap(find.text(text).hitTestable().last);
      await settle();
    }

    expect(find.text('Workspace'), findsNothing);
    await fill({'user': 'admin', 'password': first});
    await tap('Sign in as administrator');
    await fill({'password': 'admin password', 'again': 'admin password'});
    await tap('Save and continue');
    await tap('Create teacher');
    await fill({'name': 'Bilal', 'user': 'bilal', 'password': 'temporary 1', 'again': 'temporary 1'});
    await tap('Create portal');
    expect(device.rows.keys, contains('account/bilal'));
    await tap('Bilal');
    await tap('Open records');
    expect(app.me!.admin, isTrue);

    app.classForm();
    await settle();
    await fill({'name': 'Networks', 'section': 'A', 'room': 'Lab 1'});
    await t.tap(find.bySemanticsLabel('Add weekly time').last);
    await settle();
    expect(find.textContaining('· 9:00 am'), findsWidgets);
    await tap('Create class');
    final cid = app.db.courses.keys.single;
    expect(app.db.courses[cid]!.slots, hasLength(1));

    app.addPeople(cid);
    await settle();
    await tap('Import CSV or paste');
    await fill({'roster': 'Student ID,Name\n1,Ali\n2,Noor'});
    await tap('Review roster');
    await tap('Add 2 students');
    expect(app.db.people, hasLength(2));
    app.studentForm();
    await settle();
    await fill({'name': 'Sara', 'roll': '3'});
    await tap('Save student');
    expect(app.db.people, hasLength(3));
    app.addPeople(cid);
    await settle();
    await tap('From directory');
    await tap('Select all shown');
    await tap('Add selected');
    expect(app.db.courses[cid]!.ids, hasLength(3));

    app
      ..page = Place('directory')
      ..render();
    await settle();
    expect(find.text('Sara'), findsOneWidget);
    final pid = app.db.peopleList.last.id;
    for (final open in <void Function()>[
      () => app.courseMenu(cid), () => app.classForm(cid), () => app.studentForm(id: pid), () => app.enrollmentList(cid), //
      () => app.enrollFace(pid), app.editProfile, app.attendanceRules, app.privacy, app.about, app.licenses, app.addSamples,
      app.removeSamples, app.createBackup, app.restoreBackup, app.clearRegister, () => app.removeFace(pid),
    ]) {
      open();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await settle();
      expect(app.sheet, isNotNull);
      app.closeSheet();
      await settle();
    }
    app.withdraw(cid, pid);
    await settle();
    await tap('Remove');
    expect(app.db.courses[cid]!.ids, hasLength(2));
    app.deletePerson(pid);
    await settle();
    await tap('Delete student');
    expect(app.db.people, hasLength(2));
    app.archiveClass(cid);
    await settle();
    await tap('Archive');
    expect(app.db.courses[cid]!.archived, isTrue);
    app.clearRegister();
    await settle();
    await fill({'password': 'admin password', 'confirm': 'DELETE'});
    await tap('Clear my register');
    expect(device.rows.keys.where((k) => k.contains('/courses/')), isEmpty);
    await t.pump(const Duration(seconds: 5));
    app.dispose();
    await t.pumpWidget(const SizedBox());
  });
}
