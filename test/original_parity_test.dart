// Compares files, sorting, rosters and backups with output recorded from the original app
// (test/fixtures/original.json) for the same register. Names there are chosen to be awkward.
import 'dart:convert';
import 'dart:io';

import 'package:faceattend/app/app.dart';
import 'package:faceattend/domain/backup.dart';
import 'package:faceattend/domain/csv.dart';
import 'package:faceattend/domain/demo.dart';
import 'package:faceattend/services/backend.dart';
import 'package:faceattend/ui/sheets.dart';
import 'package:faceattend/ui/screens/reports.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_device.dart';
import 'support/node_crypto.dart';

class _SignedIn extends Backend {
  _SignedIn(super.device);
  @override
  bool get filesAllowed => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final data = jsonDecode(File('test/fixtures/original.json').readAsStringSync()) as Json;
  final expected = data['expected'] as Json;
  late FakeDevice device;
  late App app;

  setUp(() {
    clockSource = () => DateTime.parse(data['now']);
    device = FakeDevice(campus: 'https://campus.example.edu');
    app = App(device, backend: _SignedIn(device))
      ..online = true
      ..hydrate(jsonDecode(jsonEncode(data['teacher'])));
  });
  tearDown(() => clockSource = DateTime.now);

  Future<void> run(String mode) async {
    app.download(mode);
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }

  test('Every CSV file is identical', () async {
    final c1 = data['c1'] as String, c2 = data['c2'] as String;
    for (final c in [c1, c2]) {
      app.reportClass(c);
      for (final m in ['summary', 'matrix', 'detail', 'print']) {
        await run(m);
      }
    }
    app.showSession(data['closed']);
    for (final m in ['one', 'audit', 'sheet']) {
      await run(m);
    }
    app.showSession(data['open']);
    for (final m in ['one', 'sheet']) {
      await run(m);
    }
    final files = (expected['files'] as List).cast<List<dynamic>>();
    expect(device.files.length, files.length - 1);
    for (final (i, f) in device.files.indexed) {
      expect(f.$1, files[i][0]);
      expect(f.$2, files[i][1], reason: '${f.$1} #$i');
    }
    String words(String html) => html
        .replaceAll(RegExp(r'<(style|title|script)[^>]*>.*?</\1>', dotAll: true), '')
        .replaceAll(RegExp('<[^>]+>'), '')
        .replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"').replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s+'), '');
    final prints = (expected['prints'] as List).cast<String>();
    expect(device.prints.length, prints.length);
    for (final (i, p) in device.prints.indexed) {
      expect(words(p), words(prints[i]), reason: 'Print $i');
    }
  });

  test('Lists sort the same way', () {
    expect([for (final p in app.db.peopleList) '${p.roll}|${p.name}'], expected['people']);
    final names = app.db.people.values.toList()..sort((a, b) => natural(a.name, b.name));
    expect([for (final p in names) p.name], expected['byName']);
  });

  test('Rosters read the same way', () {
    final inputs = (data['rosterInputs'] as List).cast<String>(), out = expected['rosters'] as List;
    for (final (i, text) in inputs.indexed) {
      Object got;
      try {
        got = [for (final x in readRoster(text)) [x.roll, x.name]];
      } on AppError catch (e) {
        got = e.message;
      }
      expect(got, out[i], reason: jsonEncode(text));
    }
  });

  test('Dates, times and percentages', () {
    const days = ['2026-01-01', '2026-02-28', '2024-02-29', '2026-09-30', '2026-12-24', '2027-05-09'];
    expect([for (final d in days) [fmtDay(d), shortDay(d), monday(d), plusDay(d, -40), plusDay(d, 400)]], expected['format']);
    expect(['00:00', '00:59', '09:05', '12:00', '12:30', '23:59', ''].map(timeText), expected['times']);
    expect([for (final (a, b) in [(1, 3), (2, 3), (1, 8), (0, 5), (5, 5), (1, 0), (333, 1000), (1, 6), (7, 16)]) pct(a, b)],
        expected['pct']);
  });

  test('Backups move between both apps', () async {
    final node = NodeCrypto();
    final old = await readBackup(node, expected['backup'], 'backup password');
    expect(old.sessions.length, app.db.sessions.length);
    expect(old.people.length, app.db.people.length);
    expect(jsonEncode(old.sessions[data['open']]!.marks), jsonEncode(app.db.sessions[data['open']]!.marks));
    final again = await readBackup(node, await writeBackup(node, app.db, 'another password'), 'another password');
    expect(jsonEncode(again.sessions.values.toList()), jsonEncode(old.sessions.values.toList()));
    await expectLater(readBackup(node, expected['backup'], 'wrong password'), throwsA(isA<Object>()));
  });

  test('Sample data stops as it does in the original', () {
    expect(() => seedDemo(app.db, at: nowMs(), by: 'x'),
        throwsA(isA<AppError>().having((e) => e.message, 'message', expected['demo'])));
  });
}
