import 'package:faceattend/domain/outlook.dart';
import 'package:faceattend/domain/register.dart';
import 'package:flutter_test/flutter_test.dart';

List<String> marks(String s) => s.split('');

void main() {
  test('Outlook says how many classes can be missed or must be attended', () {
    for (var here = 0; here <= 30; here++) {
      for (var absent = 0; absent <= 30; absent++) {
        final o = Outlook([...List.filled(here, 'P'), ...List.filled(absent, 'A')], 75), n = here + absent;
        bool fine(int h, int t) => h * 100 >= 75 * t;
        if (n == 0) {
          expect(o.level, Risk.none);
        } else if (o.low) {
          expect(fine(here + o.needed!, n + o.needed!) && !fine(here + o.needed! - 1, n + o.needed! - 1), isTrue);
        } else {
          expect(fine(here, n + o.spare) && !fine(here, n + o.spare + 1), isTrue);
        }
      }
    }
  });

  test('Falling pace is flagged before the target is missed', () {
    expect(Outlook(marks('PPPPPPPPPPPPAPAA'), 75).level, Risk.risk);
    expect(Outlook(marks('AAPPPPPPPPPPPPPP'), 75).level, Risk.ok);
    expect(Outlook(marks('PPA'), 60).level, Risk.ok);
    expect(Outlook(marks('EUPLE'), 75).total, 2);
    expect(Outlook(marks('PA'), 100).needed, isNull);
  });

  test('Campus area and reminders', () {
    final area = {'lat': 33.6511, 'lng': 73.1555, 'radius': 200};
    requireOnCampus(null, null);
    requireOnCampus(area, {'lat': 33.6525, 'lng': 73.1555, 'acc': 9000});
    expect(metres(area, {'lat': 33.6611, 'lng': 73.1555}), closeTo(1112, 2));
    expect(() => requireOnCampus(area, null), throwsA(anything));
    expect(() => requireOnCampus(area, {'lat': 33.6611, 'lng': 73.1555, 'acc': 9000}), throwsA(anything));
    final list = classReminders([('Maths', 'L1', [Slot({'day': 0, 'time': '00:05'}), Slot({'day': 3, 'time': '09:00'})])], ['Physics 60%']);
    expect([for (final x in list) (x['day'], x['minute'])], [(6, 1435), (3, 530), (1, 480)]);
  });
}
