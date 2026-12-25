// The random head moves: a real head passes, a tilted photo and a recording do not.
import 'dart:math';

import 'package:faceattend/core/app_error.dart';
import 'package:faceattend/face/face_engine.dart';
import 'package:faceattend/face/frame.dart';
import 'package:faceattend/face/liveness.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_camera.dart';

/// The engine's ratios for a face seen from [far] cm after turning ([ry]) and nodding ([rx]) in degrees.
/// [depth] 1 is a real head, 0 a flat photo of one.
Face look(double ry, double rx, {double depth = 1, double far = 35, int person = 1}) {
  final a = ry * pi / 180, b = rx * pi / 180;
  Point2 see(double x, double y, double z) {
    final x1 = x * cos(a) + z * sin(a), z1 = -x * sin(a) + z * cos(a);
    final y2 = y * cos(b) - z1 * sin(b), z2 = y * sin(b) + z1 * cos(b);
    return Point2(x1 / (far + z2), y2 / (far + z2));
  }

  final l = see(-4.5, 0, 0), r = see(4.5, 0, 0), nose = see(0, 4, -3.5 * depth);
  final ml = see(-2.5, 7, -1 * depth), mr = see(2.5, 7, -1 * depth);
  final eye = (l.y + r.y) / 2;
  return Face(const Box(0, 0, 200, 200), vector: FakeFaces.vector(person, 1),
      yaw: (nose.x - (l.x + r.x) / 2) / (r.x - l.x), pitch: (nose.y - eye) / ((ml.y + mr.y) / 2 - eye));
}

/// Turning the head by 22 degrees each way, by place in the direction list.
Face pose(int move, {double depth = 1}) => [
  for (final s in const [1, -1]) ...[look(0, 22.0 * s, depth: depth), look(22.0 * s, 0, depth: depth)],
].firstWhere((f) {
  final z = look(0, 0, depth: depth), x = z.yaw - f.yaw, y = z.pitch - f.pitch;
  return switch (move) { 0 => y > .03, 2 => x > .03, 4 => y < -.03, _ => x < -.03 };
});

Matcher failed(String text) => throwsA(isA<AppError>().having((e) => e.message, 'message', contains(text)));

void main() {
  test('A real head passes every kind of challenge', () {
    for (var seed = 0; seed < 40; seed++) {
      final c = Liveness(look(0, 0), count: 3, now: 0, random: Random(seed));
      for (final m in c.moves) {
        expect(c.moved, isFalse);
        c.accept(pose(m), 100);
      }
      expect(c.moved, isTrue);
      expect(c.complete, isFalse);
      c.accept(look(0, 0), 200);
      expect(c.complete, isTrue);
    }
  });

  test('A flat photo never counts as a move, however it is tilted', () {
    for (final far in [25.0, 35.0, 60.0]) {
      final start = look(0, 0, depth: 0, far: far);
      for (var seed = 0; seed < 8; seed++) {
        for (var ry = -50.0; ry <= 50; ry += 5) {
          for (var rx = -50.0; rx <= 50; rx += 5) {
            final c = Liveness(start, count: 1, now: 0, random: Random(seed));
            c.accept(look(ry, rx, depth: 0, far: far), 1);
            expect(c.moved, isFalse, reason: 'turned $ry, nodded $rx at $far cm');
          }
        }
      }
    }
  });

  test('Wrong moves, another face and waiting end the check', () {
    Liveness fresh() => Liveness(look(0, 0), count: 3, now: 0, random: Random(1));
    final c = fresh(), wrong = pose((c.moves.first + 2) % 8);
    c.accept(wrong, 1);
    expect(() => c.accept(wrong, 2), failed('direction shown'));
    expect(() => fresh().accept(look(0, 0, person: 2), 1), failed('same face'));
    expect(() => fresh().accept(look(0, 0), 7001), failed('time ran out'));
    expect(() => Liveness(look(40, 0), count: 3, now: 0), failed('straight'));
  });

  test('Challenges vary', () {
    expect({for (var i = 0; i < 300; i++) Liveness(look(0, 0), count: 3, now: 0).moves.join()}.length, 36);
  });
}
