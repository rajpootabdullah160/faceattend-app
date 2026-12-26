import 'dart:math';

import 'package:faceattend/core/app_error.dart';
import 'package:faceattend/face/camera_feed.dart';
import 'package:faceattend/face/face_engine.dart';
import 'package:faceattend/face/frame.dart';
import 'package:flutter/widgets.dart';

/// An evenly lit picture that is always there while open.
class FakeCamera implements CameraFeed {
  bool _open = false;
  @override
  bool get active => _open;
  @override
  bool front = true;
  bool sharp = false;
  @override
  int get width => _open ? 640 : 0;
  @override
  int get height => _open ? 640 : 0;
  @override
  Widget preview() => const SizedBox(width: 640, height: 640);
  @override
  Future<void> open({required bool front, bool cropped = false, bool sharp = false}) async {
    this.sharp = sharp;
    this.front = front;
    _open = true;
  }

  @override
  Future<void> close() async => _open = false;
  @override
  Frame? grab(int width, int height) {
    if (!_open) return null;
    final f = Frame(width, height);
    f.pixels.fillRange(0, f.pixels.length, 128);
    return f;
  }
}

/// Stands in for the networks: [who] is in front of the camera and moves through the circle.
class FakeFaces extends FaceEngine {
  FakeFaces(super.device);
  int? who;

  /// The others in a group picture, to the right of [who].
  List<int> others = [];

  int _step = 0;

  @override
  Future<void> load() async {}

  /// A person's 128 numbers, slightly different on each look.
  static List<double> vector(int person, int look) {
    final r = Random(person), n = Random(look), v = [for (var i = 0; i < 128; i++) r.nextDouble() - .5 + (n.nextDouble() - .5) * .05];
    final size = sqrt(v.fold(0.0, (a, x) => a + x * x));
    return [for (final x in v) x / size];
  }

  @override
  Future<List<Face>> detect(Frame frame, {bool group = false, bool near = false, bool fast = false, PoseCheck? pose}) async {
    if (who == null) throw const AppError('No face found. Look toward the camera in even light.');
    final step = _step++ % 10, i = pose != null ? step : 0;
    final a = (i - 1) * pi / 4, still = i == 0 || i == 9;
    const box = Box(200, 200, 240, 240);
    final yaw = still ? 0.0 : -sin(a) * .12, pitch = still ? 0.0 : -cos(a) * .09;
    final face = Face(box, yaw: yaw, pitch: pitch);
    return [Face(box, vector: vector(who!, _step), yaw: yaw, pitch: pitch, slot: pose?.call(face)),
      if (group)
        for (final (i, x) in others.indexed) Face(Box(200.0 + 9 * (i + 1), 200, 60, 60), vector: vector(x, _step))];
  }

  /// What the photo check says about whoever is there.
  double real = .97;

  /// Places in [others] that hold up a photo.
  Set<int> flat = {};
  @override
  Future<double> live(Frame frame, Box face) async => flat.contains((face.x - 200) ~/ 9 - 1) ? .1 : real;

  void enter(int person) {
    who = person;
    _step = 0;
  }
}
