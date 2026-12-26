// Checks the phone's own part of the app on a simulator, emulator or phone:
// flutter test integration_test/device_test.dart -d <device>
// It uses its own rows, but run it only where FaceAttend holds no records.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:faceattend/app/app.dart';
import 'package:faceattend/face/face_engine.dart';
import 'package:faceattend/face/frame.dart';
import 'package:faceattend/services/device.dart';
import 'package:faceattend/ui/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'faces.dart';

Uint8List hex(String s) =>
    Uint8List.fromList([for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)]);

/// How alike this app's face vectors are to the original app's on a PC, which scales pictures a little
/// differently. A phone must give the same numbers, so its templates work on every other phone.
const scores = {
  'portrait single': [.9947],
  'portrait group': [.9624],
  'two group': [.9652, .9949],
};

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final device = NativeDevice();

  testWidgets('Starts', (_) async {
    await device.start();
    expect(device.system, Platform.isIOS ? 'iOS' : 'Android');
    expect(device.campus, isEmpty);
    expect(device.datePattern, contains('yyyy'));
    expect(device.timePattern, matches(RegExp('[Hh]+.mm')));
  });

  testWidgets('Password hashes are the standard ones', (_) async {
    final salt = base64.encode(utf8.encode('salt'));
    expect(base64.decode(await device.pbkdf2('password', salt, 1)),
        hex('120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b'));
    expect(base64.decode(await device.pbkdf2('password', salt, 4096)),
        hex('c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a'));
  });

  testWidgets('AES-GCM matches the published example', (_) async {
    final key = Uint8List(32), iv = Uint8List(12), plain = Uint8List(16);
    final sealed = await device.aesGcm(key, iv, plain, encrypt: true);
    expect(sealed, hex('cea7403d4d606b6e074ec5d3baf39d18d0d1c8a799996bf0265b98b5d48ab919'));
    expect(await device.aesGcm(key, iv, sealed, encrypt: false), plain);
    final changed = Uint8List.fromList(sealed)..[3] ^= 1;
    await expectLater(device.aesGcm(key, iv, changed, encrypt: false), throwsA(isA<PlatformException>()));
  });

  testWidgets('The encrypted register keeps, replaces and removes rows', (_) async {
    await device.vaultPrepare('admin', 'not used here');
    expect(await device.vaultPasswordMode(), isFalse);
    final long = 'x' * 1000000;
    await device.vaultWrite(jsonEncode({'test/a': 'é "quoted" / \\ 😀\n', 'test/b': long, 'test/c': ''}));
    Future<Map<String, dynamic>> rows() async => {
      for (final e in (jsonDecode(await device.vaultRead()) as Map<String, dynamic>).entries)
        if (e.key.startsWith('test/')) e.key: e.value,
    };
    expect(await rows(), {'test/a': 'é "quoted" / \\ 😀\n', 'test/b': long, 'test/c': ''});
    await device.vaultWrite(jsonEncode({'test/a': 'two', 'test/b': null}));
    expect(await rows(), {'test/a': 'two', 'test/c': ''});
    // One bad row stops the whole change.
    await expectLater(device.vaultWrite(jsonEncode({'test/a': 'three', 'test/z': 'x' * 1600000})), throwsA(anything));
    expect((await rows())['test/a'], 'two');
    await device.vaultWrite(jsonEncode({'test/a': null, 'test/c': null}));
    expect(await rows(), isEmpty);
  });

  testWidgets('Unsent changes stay separate per teacher', (_) async {
    const campus = 'https://test.example.edu';
    expect(await device.outbox(campus, 'one', 'draftRead', null), isNull);
    await device.outbox(campus, 'one', 'draftWrite', '{"é":1}');
    await device.outbox(campus, 'two', 'draftWrite', 'second');
    expect(await device.outbox(campus, 'one', 'draftRead', null), '{"é":1}');
    for (final user in ['one', 'two']) {
      await device.outbox(campus, user, 'draftClear', null);
      expect(await device.outbox(campus, user, 'draftRead', null), isNull);
    }
  });

  for (final compatible in [false, true]) {
    testWidgets('Faces are read as in the original app${compatible ? ', compatible path' : ''}', (_) async {
      final engine = FaceEngine(device)..compatible = compatible, all = jsonDecode(expectedFaces) as Map<String, dynamic>;
      for (final MapEntry(key: name, value: picture) in all.entries) {
        final pixels = Uint8List.fromList(gzip.decode(base64.decode(pictures[name]!)));
        final frame = Frame(picture['w'], picture['h'], pixels);
        for (final mode in ['single', 'group']) {
          final want = (picture['runs'] as Map<String, dynamic>)[mode];
          if (want is String) {
            await expectLater(engine.detect(frame, group: mode == 'group'),
                throwsA(isA<AppError>().having((e) => e.message, 'message', want)));
            continue;
          }
          final found = await engine.detect(frame, group: mode == 'group');
          expect(found, hasLength((want as List).length), reason: '$name $mode');
          for (final (i, face) in found.indexed) {
            final box = want[i]['box'];
            final off = [face.box.x - box['x'], face.box.y - box['y'], face.box.w - box['w'], face.box.h - box['h']];
            expect(off.map((v) => (v as num).abs()).reduce(max), lessThan(3), reason: '$name $mode box');
            final vector = want[i]['vector'] as List?;
            expect(face.vector == null, vector == null, reason: '$name $mode');
            if (vector != null) {
              expect(scoreOf(face.vector!, vector.cast<double>()), closeTo(scores['$name $mode']![i], .003),
                  reason: '$name $mode');
            }
          }
        }
      }
    }, timeout: const Timeout(Duration(minutes: 5)));
  }

  testWidgets('A row of twelve students 4 meters away is found and recognized', (_) async {
    final engine = FaceEngine(device), picture = (jsonDecode(expectedFaces) as Map<String, dynamic>)['portrait'];
    final one = Frame(picture['w'], picture['h'], Uint8List.fromList(gzip.decode(base64.decode(pictures['portrait']!))));
    final known = (await engine.detect(one)).single.vector!;
    const tall = 278, wide = 156;
    final row = Frame(1920, 1080), small = one.square(tall);
    row.pixels.fillRange(0, row.pixels.length, 120);
    for (var i = 0; i < 12; i++) {
      for (var y = 0; y < tall; y++) {
        final at = ((y + 300) * 1920 + i * 160) * 3;
        row.pixels.setRange(at, at + wide * 3, small, y * tall * 3);
      }
    }
    final clock = Stopwatch()..start(), found = await engine.detect(row, group: true);
    // ignore: avoid_print
    print('Twelve faces in ${clock.elapsedMilliseconds} ms');
    expect(found, hasLength(12));
    for (final face in found) {
      expect(scoreOf(face.vector!, known), greaterThan(.77));
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('The photo check gives the same chances as on a PC', (_) async {
    final engine = FaceEngine(device), all = jsonDecode(expectedFaces) as Map<String, dynamic>, picture = all['portrait'];
    await engine.load();
    final frame = Frame(picture['w'], picture['h'], Uint8List.fromList(gzip.decode(base64.decode(pictures['portrait']!))));
    final box = picture['runs']['single'][0]['box'];
    expect(await engine.live(frame, Box(box['x'], box['y'], box['w'], box['h'])), closeTo(.5835, .02));
  });

  testWidgets('The app opens at sign-in', (t) async {
    final app = App(NativeDevice());
    await t.pumpWidget(FaceAttend(app));
    await app.start();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Sign in'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    app.dispose();
  });
}
