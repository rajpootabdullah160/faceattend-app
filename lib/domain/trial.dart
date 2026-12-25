import 'register.dart';

/// One attempt of the accuracy trial. No picture and no face numbers are kept.
class Trial {
  Trial({required this.expected, required this.fake, required this.found, required this.score, required this.live, //
      required this.at});

  /// The student who was really there. Null for someone who is not in the class.
  final String? expected;

  /// A photo or screen was shown instead of a person.
  final bool fake;

  /// The best match, before the threshold when matching runs on this device.
  final String? found;

  /// How sure the match was. The campus server does not tell.
  final double? score;

  /// The photo check's chance of a real face.
  final double live;
  final int at;
}

/// Matching results at one threshold. Photos and screens are counted apart.
class TrialResult {
  TrialResult(Iterable<Trial> list, double threshold) {
    for (final x in list) {
      final id = (x.score ?? 1) >= threshold ? x.found : null;
      if (x.fake) {
        fakes++;
        if (x.live < photoLimit) caught++;
        continue;
      }
      people++;
      if (x.live < photoLimit) doubted++;
      if (x.expected == null) {
        strangers++;
        if (id != null) let++;
      } else {
        students++;
        if (id == x.expected) {
          right++;
        } else if (id != null) {
          wrong++;
        } else {
          missed++;
        }
      }
    }
  }

  /// Students: the right name, another name, no name.
  int students = 0, right = 0, wrong = 0, missed = 0;

  /// People outside the class, and how many got a student's name.
  int strangers = 0, let = 0;

  /// Photos and screens shown, and how many the photo check caught.
  int fakes = 0, caught = 0;

  /// Real people, and how many the photo check took for a photo.
  int people = 0, doubted = 0;
}

/// Below this mean chance of a real face, a photo or screen is suspected.
// shortcut: set from the network's three sample pictures; upgrade by choosing it from an accuracy trial on the real phones.
const photoLimit = .4;

List<List<Object>> trialTable(List<Trial> list, Register db) => [
  ['No.', 'Time', 'Shown', 'Expected', 'Best match', 'Match score', 'Real face score'],
  for (final (i, x) in list.indexed)
    [
      i + 1, DateTime.fromMillisecondsSinceEpoch(x.at).toIso8601String().substring(0, 19), //
      x.fake ? 'Photo or screen' : 'Person', db.people[x.expected]?.roll ?? 'Not in class',
      db.people[x.found]?.roll ?? 'None', x.score?.toStringAsFixed(4) ?? '', x.live.toStringAsFixed(4),
    ],
];
