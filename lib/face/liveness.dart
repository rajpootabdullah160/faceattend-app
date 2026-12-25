import 'dart:math';

import '../core/app_error.dart';
import 'face_engine.dart';
import 'orbit.dart';

/// Asks for random head moves, which a photo cannot make and a recorded video rarely matches.
// shortcut: with the photo check of the networks a good replay or live deepfake can still pass; upgrade to a depth camera.
class Liveness {
  Liveness(this.start, {required int count, required int now, this.limit = 7000, Random? random}) : _since = now {
    if (!(start.yaw.abs() <= .16)) throw const AppError('Keep your face straight to begin.');
    final r = random ?? Random.secure();
    while (moves.length < count) {
      final next = r.nextInt(4) * 2;
      if (moves.isEmpty || next != moves.last) moves.add(next);
    }
  }

  final Face start;

  /// Places in [directions]: up, right, down or left.
  final List<int> moves = [];

  /// Milliseconds allowed for each move.
  final int limit;
  int _done = 0, _wrong = 0, _since;
  bool _complete = false;

  bool get moved => _done == moves.length;

  /// All moves were made and the same face looks straight ahead again.
  bool get complete => _complete;
  String get prompt => moved ? 'Look straight ahead' : directions[moves[_done]];

  /// Takes the next look. Throws when the check has failed and must start again.
  void accept(Face f, int now) {
    if (now - _since > limit) throw const AppError('Move when asked. The time ran out.');
    final score = scoreOf(start.vector!, f.vector!);
    if (!(score >= .73)) throw const AppError('Keep the same face in view.');
    final x = (start.yaw - f.yaw) / .070, y = (start.pitch - f.pitch) / .052, radius = sqrt(x * x + y * y);
    if (moved) {
      _complete = radius < 1 && score >= .745;
      return;
    }
    // Tilting a flat photo shifts these ratios far less than this.
    if (!(radius >= 1.4)) return;
    final facing = (atan2(x, y) / (pi / 2)).round() % 4 * 2;
    if (facing == moves[_done]) {
      _done++;
      _wrong = 0;
      _since = now;
    } else if (_done == 0 || facing != moves[_done - 1]) {
      // One stray reading is forgiven.
      if (++_wrong > 1) throw const AppError('Move only in the direction shown.');
    }
  }
}
