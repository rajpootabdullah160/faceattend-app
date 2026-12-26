import 'dart:math';
import 'dart:typed_data';

import '../core/app_error.dart';
import '../domain/register.dart';
import '../services/device.dart';
import 'frame.dart';

/// A face in a frame. [vector] is missing when it is too small to read.
class Face {
  Face(this.box, {this.vector, this.reason, this.yaw = 0, this.pitch = 0, this.roll = 0, this.slot});
  final Box box;
  List<double>? vector;
  final String? reason;
  final double yaw, pitch, roll;
  final int? slot;
}

/// Accepts a pose and returns its place in the guided scan, or throws a hint.
typedef PoseCheck = int Function(Face face);

/// Finds faces and turns them into 128 numbers, entirely on this device. The networks, the
/// steps between them and the results are those of the original app, so old templates still match.
class FaceEngine {
  FaceEngine(this.device);
  final Device device;

  /// Plain single-path processing, for devices where the faster path misbehaves.
  bool compatible = false;
  Future<void>? _loading;
  bool _detailed = false;

  Future<void> load() => _loading ??= () async {
    try {
      for (final m in const ['tiny_face_detector', 'face_landmark_68', 'face_recognition', 'anti_spoof']) {
        await device.loadModel(m, compatible: compatible);
      }
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }();

  Future<void> useCompatible() async {
    compatible = true;
    _detailed = false;
    _loading = null;
    await load();
  }

  Future<Map<String, Float32List>> _run(String model, Uint8List pixels, int size) =>
      device.runModel(model, pixels, [1, size, size, 3]);

  /// With [near], small faces in the background of a group are left unread.
  Future<List<Face>> detect(Frame frame, {bool group = false, bool near = false, bool fast = false, PoseCheck? pose}) async {
    await load();
    var boxes = await _tiny(frame, group ? 512 : pose != null && fast ? 224 : 320);
    if (group) {
      // The faces of a whole class are too small for the first look.
      final closer = await _tiny(frame, 1280);
      if (closer.length > boxes.length) boxes = closer;
    }
    if (pose != null && fast && boxes.isEmpty) boxes = await _tiny(frame, 320);
    if (boxes.isEmpty && !fast) {
      if (!_detailed) await device.loadModel('ssd_mobilenetv1', compatible: compatible);
      _detailed = true;
      boxes = await _ssd(frame);
    }
    if (boxes.isEmpty) throw const AppError('No face found. Look toward the camera in even light.');
    if (!group && boxes.length != 1) throw const AppError('Keep one face in view.');
    // Limit the number of descriptors to avoid exhausting memory on a classroom photo.
    if (boxes.length > 20) throw const AppError('Move closer. Scan up to 20 faces at a time.');
    boxes.sort((a, b) => a.x.compareTo(b.x));
    return [for (final box in boxes) await _read(frame, box, group && !near ? 44 : 82, pose)];
  }

  /// The chance, from 0 to 1, that this is a real face and not a photo or a screen.
  Future<double> live(Frame frame, Box face) async {
    final pixels = BytesBuilder(copy: false);
    for (final wide in const [2.7, 4.0]) {
      pixels.add(frame.square(80, area: around(face, wide, frame.width, frame.height), stretch: true));
    }
    return (await device.runModel('anti_spoof', pixels.takeBytes(), const [2, 80, 80, 3]))['live']![0];
  }

  /// A face with its surroundings, moved or made smaller to stay in the picture, as the network was trained.
  static IntBox around(Box f, double wide, int width, int height) {
    final scale = min((height - 1) / f.h, min((width - 1) / f.w, wide)), w = f.w * scale, h = f.h * scale;
    final x = (f.x + f.w / 2 - w / 2).clamp(0.0, max(0.0, width - 1 - w));
    final y = (f.y + f.h / 2 - h / 2).clamp(0.0, max(0.0, height - 1 - h));
    return IntBox(x.toInt(), y.toInt(), (x + w).toInt() - x.toInt() + 1, (y + h).toInt() - y.toInt() + 1);
  }

  Future<Face> _read(Frame frame, Box box, double least, PoseCheck? pose) async {
    if (min(box.w, box.h) < least) return Face(box, reason: 'Move closer');
    final crop = box.within(frame.width, frame.height);
    final p = await _landmarks(frame, crop);
    final width = max(1.0, p[45].x - p[36].x), eyeY = (p[36].y + p[45].y) / 2;
    final yaw = (p[30].x - (p[36].x + p[45].x) / 2) / width;
    final pitch = (p[30].y - eyeY) / max(1.0, (p[48].y + p[54].y) / 2 - eyeY);
    final roll = (p[45].y - p[36].y) / width;
    final slot = pose?.call(Face(box, yaw: yaw, pitch: pitch, roll: roll));
    final area = _align(p, box.x.floor(), box.y.floor(), crop).within(frame.width, frame.height);
    final vector = (await _run('face_recognition', frame.square(150, area: area, centre: true), 150))['descriptor']!;
    if (vector.length != 128 || !vector.every((x) => x.isFinite)) {
      throw const AppError('Cannot read this frame. Try again.');
    }
    return Face(box, vector: vector.toList(), yaw: yaw, pitch: pitch, roll: roll, slot: slot);
  }

  Future<List<Point2>> _landmarks(Frame frame, IntBox crop) async {
    final raw = (await _run('face_landmark_68', frame.square(112, area: crop, centre: true), 112))['points']!;
    final scale = 112 / max(crop.w, crop.h), w = (crop.w * scale).round(), h = (crop.h * scale).round();
    final gap = (w - h).abs() / 2, ox = w < h ? gap : 0, oy = h < w ? gap : 0;
    return [
      for (var i = 0; i < 68; i++)
        Point2((raw[i * 2] * 112 - ox) / w * crop.w, (raw[i * 2 + 1] * 112 - oy) / h * crop.h),
    ];
  }

  /// The square around eyes and mouth that the recognition network expects.
  static Box _align(List<Point2> p, int dx, int dy, IntBox crop) {
    Point2 mean(int from, int to) {
      var x = 0.0, y = 0.0;
      for (var i = from; i < to; i++) {
        x += p[i].x;
        y += p[i].y;
      }
      return Point2(x / (to - from) + dx, y / (to - from) + dy);
    }

    final left = mean(36, 42), right = mean(42, 48), mouth = mean(48, 68);
    double far(Point2 e) => sqrt(pow(mouth.x - e.x, 2) + pow(mouth.y - e.y, 2));
    final size = ((far(left) + far(right)) / 2 / .45).floor();
    final cx = (left.x + right.x + mouth.x) / 3, cy = (left.y + right.y + mouth.y) / 3;
    final x = max(0.0, cx - .5 * size).floor(), y = max(0.0, cy - .43 * size).floor();
    return Box(x.toDouble(), y.toDouble(), min(size, crop.w + x).toDouble(), min(size, crop.h + y).toDouble());
  }

  static const _anchors = [
    (1.603231, 2.094468), (6.041143, 7.080126), (2.882459, 3.518061), (4.266906, 5.178857), (9.041765, 10.66308), //
  ];

  Future<List<Box>> _tiny(Frame frame, int size) async {
    final out = (await _run('tiny_face_detector', frame.square(size, centre: false), size))['grid']!;
    final n = sqrt(out.length / 25).round(), scale = size / max(frame.width, frame.height);
    final rw = (frame.width * scale).round(), rh = (frame.height * scale).round(), long = max(rw, rh);
    final sx = long / rw / n, sy = long / rh / n;
    double sigmoid(double v) => 1 / (1 + exp(-v));
    final found = <(double, Box)>[];
    for (var row = 0, i = 0; row < n; row++) {
      for (var col = 0; col < n; col++) {
        for (final (aw, ah) in _anchors) {
          final score = sigmoid(out[i + 4]);
          if (score > .5) {
            final w = exp(out[i + 2]) * aw * sx, h = exp(out[i + 3]) * ah * sy;
            found.add((
              score,
              Box((col + sigmoid(out[i])) * sx - w / 2, (row + sigmoid(out[i + 1])) * sy - h / 2, w, h),
            ));
          }
          i += 5;
        }
      }
    }
    return _strongest(found, .4, found.length, frame);
  }

  Future<List<Box>> _ssd(Frame frame) async {
    const size = 512;
    final out = await _run('ssd_mobilenetv1', frame.square(size, centre: false), size);
    final boxes = out['boxes']!, scores = out['scores']!, scale = size / max(frame.width, frame.height);
    final px = size / (frame.width * scale).round(), py = size / (frame.height * scale).round();
    final found = <(double, Box)>[];
    for (var i = 0; i < scores.length; i++) {
      if (scores[i] <= .53) continue;
      double at(int k) => boxes[i * 4 + k].clamp(0, 1).toDouble();
      found.add((scores[i], Box(at(1) * px, at(0) * py, (at(3) - at(1)) * px, (at(2) - at(0)) * py)));
    }
    return _strongest(found, .5, 8, frame);
  }

  /// Drops overlapping finds, best first, and converts to pixels.
  static List<Box> _strongest(List<(double, Box)> found, double limit, int most, Frame frame) {
    found.sort((a, b) => b.$1.compareTo(a.$1));
    final kept = <Box>[];
    for (final (_, box) in found) {
      if (kept.length < most && kept.every((k) => k.overlap(box) <= limit)) kept.add(box);
    }
    return [
      for (final b in kept) Box(b.x * frame.width, b.y * frame.height, b.w * frame.width, b.h * frame.height), //
    ];
  }
}

/// 1 for identical faces, falling with distance.
double scoreOf(List<double> a, List<double> b) {
  if (a.length != 128 || b.length != 128) return -1;
  var d = 0.0;
  for (var i = 0; i < 128; i++) {
    d += (a[i] - b[i]) * (a[i] - b[i]);
  }
  return max(0, 1 - sqrt(d) / 2);
}

List<double> meanFace(List<List<double>> views) => [
  for (var i = 0; i < 128; i++) views.fold(0.0, (s, v) => s + v[i]) / views.length, //
];

bool similarPair(List<List<double>> a, List<List<double>> b) =>
    scoreOf(meanFace(a.take(2).toList()), meanFace(b.take(2).toList())) >= .76;

/// The student a face belongs to, or why nobody was chosen.
({Person? person, double? score, String? reason}) rankFace(
  List<double> vector, Iterable<Person> students, double threshold) {
  final ranked = [
    for (final p in students)
      if (p.face != null) (p, p.face!.map((v) => scoreOf(vector, v)).fold(-1.0, max)),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  if (ranked.isEmpty || !(ranked[0].$2 >= threshold)) return (person: null, score: null, reason: 'No confident match');
  if (ranked.length > 1 && ranked[0].$2 - ranked[1].$2 < .025) {
    return (person: null, score: null, reason: 'Too similar to another face');
  }
  return (person: ranked[0].$1, score: ranked[0].$2, reason: null);
}
