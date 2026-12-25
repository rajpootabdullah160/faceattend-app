import 'dart:math';
import 'dart:typed_data';

/// An upright RGB picture. It lives only in memory and is never saved.
class Frame {
  Frame(this.width, this.height, [Uint8List? pixels]) : pixels = pixels ?? Uint8List(width * height * 3);
  final int width, height;
  final Uint8List pixels;

  /// Scales an area to fit a black square, either centred or against the top left corner.
  /// With [stretch] it fills the square and changes its proportions.
  Uint8List square(int size, {IntBox? area, bool centre = false, bool stretch = false}) {
    final box = area ?? IntBox(0, 0, width, height);
    final out = Uint8List(size * size * 3);
    if (box.w < 1 || box.h < 1) return out;
    final scale = size / max(box.w, box.h), sx = stretch ? size / box.w : scale, sy = stretch ? size / box.h : scale;
    final dw = box.w * sx, dh = box.h * sy;
    final gap = centre ? (dw - dh).abs() / 2 : 0.0, ox = dw < dh ? gap : 0.0, oy = dh < dw ? gap : 0.0;
    final x0 = Int32List(size), x1 = Int32List(size), fx = Int32List(size);
    int sample(double at, int limit) => (at.clamp(0, limit - 1) * 256).round();
    for (var x = 0; x < size; x++) {
      final s = sample((x + .5 - ox) / sx - .5, box.w);
      x0[x] = s >> 8;
      x1[x] = min(x0[x] + 1, box.w - 1);
      fx[x] = s & 255;
    }
    final left = ox.floor(), right = min(size, (ox + dw).ceil());
    for (var y = oy.floor(); y < min(size, (oy + dh).ceil()); y++) {
      final s = sample((y + .5 - oy) / sy - .5, box.h), y0 = s >> 8, fy = s & 255;
      final int y1 = min(y0 + 1, box.h - 1);
      final top = ((box.y + y0) * width + box.x) * 3, low = ((box.y + y1) * width + box.x) * 3;
      var o = (y * size + left) * 3;
      for (var x = left; x < right; x++) {
        final a = x0[x] * 3, b = x1[x] * 3, f = fx[x];
        for (var c = 0; c < 3; c++) {
          final p = pixels[top + a + c] * (256 - f) + pixels[top + b + c] * f;
          final q = pixels[low + a + c] * (256 - f) + pixels[low + b + c] * f;
          out[o++] = (p * (256 - fy) + q * fy + 32768) >> 16;
        }
      }
    }
    return out;
  }

  /// Average green level of an area, from every sixteenth pixel.
  double light(IntBox area) {
    var sum = 0, count = 0;
    for (var i = 0; i < area.w * area.h; i += 16) {
      final x = area.x + i % area.w, y = area.y + i ~/ area.w;
      if (x >= 0 && y >= 0 && x < width && y < height) sum += pixels[(y * width + x) * 3 + 1];
      count++;
    }
    return count == 0 ? double.nan : sum / count;
  }
}

class IntBox {
  const IntBox(this.x, this.y, this.w, this.h);
  final int x, y, w, h;
}

class Box {
  const Box(this.x, this.y, this.w, this.h);
  final double x, y, w, h;
  double get right => x + w;
  double get bottom => y + h;

  double overlap(Box o) {
    final iw = max(0.0, min(right, o.right) - max(x, o.x)), ih = max(0.0, min(bottom, o.bottom) - max(y, o.y));
    return iw * ih / (w * h + o.w * o.h - iw * ih);
  }

  /// Whole pixels of this box that are inside the frame.
  IntBox within(int width, int height) {
    final fx = x.floor(), fy = y.floor(), r = fx + w.floor(), b = fy + h.floor();
    final left = max(0, fx), top = max(0, fy);
    return IntBox(left, top, min(r - left, width - left), min(b - top, height - top));
  }
}

class Point2 {
  const Point2(this.x, this.y);
  final double x, y;
}
