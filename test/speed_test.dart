// Lists over all teachers stay quick on a slow connection (original campus worker, delayed replies).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:faceattend/app/app.dart';
import 'package:faceattend/services/backend.dart';
import 'package:faceattend/services/campus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_device.dart';

void main() {
  test('All registers load side by side, once, and taps do not wait', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    rootBundle.clear();
    HttpOverrides.global = null;
    final cloud = Directory('../cloud');
    if (!cloud.existsSync()) return markTestSkipped('The original cloud folder is missing.');
    const first = 'first password', admin = 'admin password';
    final server = await Process.start('node', ['--no-warnings', 'test/support/campus.mjs', cloud.absolute.path, first]);
    addTearDown(server.kill);
    final line = await server.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    final port = int.parse(line.split(':').last);

    // Counts connections between the app and the server.
    var connections = 0;
    final relay = await ServerSocket.bind('127.0.0.1', 0);
    addTearDown(relay.close);
    relay.listen((a) async {
      connections++;
      final b = await Socket.connect('127.0.0.1', port);
      unawaited(a.cast<List<int>>().pipe(b).then((_) {}, onError: (_) {}));
      unawaited(b.cast<List<int>>().pipe(a).then((_) {}, onError: (_) {}));
    });
    final url = Uri.parse('http://127.0.0.1:${relay.port}/api');
    var delay = Duration.zero, inspected = 0;
    final device = FakeDevice(campus: 'https://campus.example.edu');
    final app = App(device, backend: Backend(device, exchange: (_, token, op, args) async {
      if (op == 'inspect') inspected++;
      await Future<void>.delayed(delay);
      return Campus.post(url, token, op, args);
    }))
      ..online = true
      ..chosen = 'admin';
    await app.signIn('admin', first);
    await app.changePassword({'current': first, 'password': admin, 'again': admin});
    await app.addTimetable(await app.readTimetable(Timetable.fall2026), 'temporary 1');
    expect(connections, lessThan(20));

    delay = const Duration(milliseconds: 400);
    inspected = 0;
    Future<(int, int)> load(String batch, {bool tap = false}) async {
      final clock = Stopwatch()..start(), likely = await app.likelyTeachers(batch);
      var seen = 0, ready = 0, courses = 0;
      final all = app.eachRegister((_, t, reg) {
        seen++;
        courses += reg!.courses.length;
        if (likely.contains(t.user)) ready = clock.elapsedMilliseconds;
      }, stop: () => false, first: likely);
      if (tap) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        final wait = Stopwatch()..start();
        await app.allocation('teacher.013');
        expect(wait.elapsedMilliseconds, lessThan(1500));
        printOnFailure('tap ${wait.elapsedMilliseconds}');
        // ignore: avoid_print
        print('tap while loading: ${wait.elapsedMilliseconds} ms');
      }
      await all;
      expect((seen, courses), (125, 390));
      return (ready, clock.elapsedMilliseconds);
    }

    final one = await load('SP24-BAI', tap: true);
    expect(inspected, 126);
    final two = await load('SP24-BAI');
    expect(inspected, 126);
    // ignore: avoid_print
    print('first opening: batch ready ${one.$1} ms, everything ${one.$2} ms; again: ${two.$2} ms');
    expect(one.$2, lessThan(20000));
    expect(two.$2, lessThan(1500));

    // A change by the administrator is seen on the next opening.
    final a = await app.allocation('teacher.013');
    await app.saveAllocation(a, {'courses/${a.courses.first.id}': jsonEncode({...a.courses.first.json, 'room': 'New room'})});
    inspected = 0;
    var room = false;
    await app.eachRegister((_, t, reg) => room |= reg!.courses.values.any((c) => c.room == 'New room'), stop: () => false);
    expect((inspected, room), (1, true));
    app.dispose();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
