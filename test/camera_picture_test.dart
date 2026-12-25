// The same scene gives the same upright RGB picture from an Android and an iPhone camera.
import 'dart:math';
import 'dart:typed_data';

import 'package:faceattend/face/camera_feed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('iPhone pictures are cropped, scaled and unmirrored like Android ones', () {
    // A smooth grey scene, 120 by 160 and upright: iOS mirrors it, a phone sensor turns it by 90 degrees.
    const w = 120, h = 160, row = w * 4 + 32;
    int grey(int x, int y) => (128 + 60 * sin(x / 13) + 50 * cos(y / 17)).round();
    final bgra = Uint8List(row * h), luma = Uint8List(w * h), chroma = Uint8List(w * h ~/ 4)..fillRange(0, w * h ~/ 4, 128);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final g = grey(x, y);
        bgra.setAll(y * row + (w - 1 - x) * 4, [g, g, g, 255]);
        luma[(w - 1 - x) * h + y] = g;
      }
    }
    final phone = bgraFrame(bgra, w, h, row,
        mirrored: true, left: 0, top: 20, cropWidth: w, cropHeight: 120, width: 90, height: 90);
    final android = uprightFrame(YuvPicture(h, w, [luma, chroma, chroma], [h, h ~/ 2, h ~/ 2], [1, 1, 1]),
        turns: 1, left: 0, top: 20, cropWidth: w, cropHeight: 120, width: 90, height: 90);
    var worst = 0;
    for (var i = 0; i < phone.pixels.length; i++) {
      worst = max(worst, (phone.pixels[i] - android.pixels[i]).abs());
    }
    expect(worst, lessThanOrEqualTo(2));
  });

  test('Colours keep their order', () {
    final red = Uint8List.fromList([for (var i = 0; i < 16; i++) ...[10, 20, 200, 255]]);
    final f = bgraFrame(red, 4, 4, 16, mirrored: false, left: 0, top: 0, cropWidth: 4, cropHeight: 4, width: 2, height: 2);
    expect(f.pixels.take(3), [200, 20, 10]);
  });
}
