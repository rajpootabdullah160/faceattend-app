import 'package:faceattend/domain/trial.dart';
import 'package:faceattend/face/face_engine.dart';
import 'package:faceattend/face/frame.dart';
import 'package:flutter_test/flutter_test.dart';

Trial scan(String? expected, String? found, double score, {bool fake = false, double live = .9}) =>
    Trial(expected: expected, fake: fake, found: found, score: score, live: live, at: 0);

void main() {
  test('A trial counts right, wrong and missing names apart from photos', () {
    final list = [
      scan('a', 'a', .85), scan('a', 'a', .72), scan('a', 'b', .76), scan('b', null, 0), //
      scan(null, 'a', .76), scan(null, 'a', .6), scan('a', 'a', .9, live: .1),
      scan('a', 'a', .9, fake: true, live: .1), scan('a', 'a', .9, fake: true),
    ];
    final r = TrialResult(list, .75);
    expect((r.students, r.right, r.wrong, r.missed), (5, 2, 1, 2));
    expect((r.strangers, r.let, r.fakes, r.caught, r.people, r.doubted), (2, 1, 2, 1, 7, 1));
    expect(TrialResult(list, .7).right, 3);
  });

  test('The cut around a face stays in the picture and fills the square', () {
    IntBox cut(Box b, double wide) => FaceEngine.around(b, wide, 640, 480);
    final free = cut(const Box(300, 200, 50, 60), 2.7), corner = cut(const Box(0, 0, 50, 60), 4), large = cut(const Box(100, 50, 300, 400), 4);
    expect((free.x, free.y, free.w, free.h), (257, 149, 136, 163));
    expect((corner.x, corner.y), (0, 0));
    for (final b in [free, corner, large, cut(const Box(-20, -10, 700, 600), 2.7)]) {
      expect(b.x >= 0 && b.y >= 0 && b.x + b.w <= 640 && b.y + b.h <= 480, isTrue);
    }
    final f = Frame(4, 2)..pixels.fillRange(0, 24, 200);
    expect(f.square(8, stretch: true).every((v) => v == 200), isTrue);
    expect(f.square(8).every((v) => v == 200), isFalse);
  });
}
