import 'dart:math';

import '../core/app_error.dart';
import 'face_engine.dart';

const directions = [
  'Lift your chin', 'Up and right', 'Turn right', 'Down and right', 'Lower your chin', 'Down and left', 'Turn left', //
  'Up and left',
];

/// The guided enrolment circle: straight ahead, eight directions, then straight ahead again.
/// Positions are relative to the first accepted face. The front preview is mirrored.
class Orbit {
  final List<Face?> views = List.filled(10, null);
  int last = 0;

  int get count => views.where((v) => v != null).length;
  bool get complete => views[9] != null;

  /// The direction marked with the gold dot, or 0.
  int get next {
    if (count == 0 || count >= 9) return 0;
    for (var j = 0; j < 8; j++) {
      final i = 1 + (last + j) % 8;
      if (views[i] == null) return i;
    }
    return 0;
  }

  /// The tick marks lit for direction [i] once it is captured.
  bool lit(int i) => views[i] != null;

  String get prompt => count == 0 ? 'Look at the camera' : count == 9 ? 'Return to center' : directions[next - 1];

  void accept(Face f) {
    if (f.slot != 0 && scoreOf(views[0]!.vector!, f.vector!) < .75) {
      throw const AppError('Face changed. Return to the original face.');
    }
    views[f.slot!] = f;
    last = f.slot!;
  }

  int slotFor(Face f) {
    if (![f.yaw, f.pitch, f.roll].every((x) => x.isFinite)) throw const AppError('Center your face in the ring.');
    if (f.roll.abs() > .38) throw const AppError('Keep your head upright. Move your nose in a small circle.');
    final start = views[0];
    if (start == null) {
      if (f.yaw.abs() > .16) throw const AppError('Face the camera to begin.');
      return 0;
    }
    final x = (start.yaw - f.yaw) / .070, y = (start.pitch - f.pitch) / .052, radius = sqrt(x * x + y * y);
    if (count == 9) {
      if (radius > 1.42) throw const AppError('Return to the center to finish.');
      return 9;
    }
    if (radius < .50) throw const AppError('Turn a little farther toward the gold dot.');
    if (radius > 5.5) throw const AppError('Make a smaller circle with your nose.');
    // Overlapping sectors allow natural arcs, but never count a held angle twice.
    final angle = atan2(x, y);
    double gap(double a) => atan2(sin(angle - a), cos(angle - a)).abs();
    var pick = 0, nearest = .97;
    for (var i = 1; i <= 8; i++) {
      final old = views[i];
      if (old != null) {
        if (gap(atan2((start.yaw - old.yaw) / .070, (start.pitch - old.pitch) / .052)) < .23) {
          throw const AppError('Angle saved. Move toward the gold dot.');
        }
      } else {
        final delta = gap((i - 1) * pi / 4);
        if (delta < nearest) {
          pick = i;
          nearest = delta;
        }
      }
    }
    if (pick == 0) throw const AppError('Angle saved. Move toward the gold dot.');
    return pick;
  }

  /// Two templates, one from each half of the circle.
  List<List<double>> combine() {
    if (views.any((v) => v?.vector?.length != 128)) throw const AppError('Complete the circle first.');
    return [
      for (final ids in const [[0, 1, 2, 3, 4, 5, 9], [0, 1, 8, 7, 6, 5, 9]])
        meanFace([for (final i in ids) views[i]!.vector!]),
    ];
  }
}
