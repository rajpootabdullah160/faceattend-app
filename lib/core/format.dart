import 'dart:math';

/// Local civil dates are kept as text, separate from timestamps, so timetable
/// days stay stable. Everything here mirrors the original core.js helpers.

/// Replaced only by tests.
DateTime Function() clockSource = DateTime.now;

int nowMs() => clockSource().millisecondsSinceEpoch;

final _random = Random.secure();

List<int> randomBytes(int n) => List.generate(n, (_) => _random.nextInt(256));

String uid() => randomBytes(10).map((x) => x.toRadixString(16).padLeft(2, '0')).join();

String pad(int n) => n.toString().padLeft(2, '0');

String iso(DateTime d) => '${d.year}-${pad(d.month)}-${pad(d.day)}';

String today() => iso(clockSource());

DateTime parseDay(String s) =>
    DateTime(int.parse(s.substring(0, 4)), int.parse(s.substring(5, 7)), int.parse(s.substring(8, 10)), 12);

String plusDay(String s, int days) {
  final d = parseDay(s);
  return iso(DateTime(d.year, d.month, d.day + days, 12));
}

/// Sunday is 0, as in the stored timetable slots.
int weekday(DateTime d) => d.weekday % 7;

String monday(String s) => plusDay(s, -((weekday(parseDay(s)) + 6) % 7));

const days = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const longDays = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sept', 'Oct', 'Nov', 'Dec'];
const _longMonths = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

/// 5 Sept 2026
String fmtDay(String s) => '${dayMonth(s)} ${parseDay(s).year}';

/// 5 Sept
String dayMonth(String s) {
  final d = parseDay(s);
  return '${d.day} ${_months[d.month - 1]}';
}

/// Sat 5 Sept
String shortDay(String s) => '${days[weekday(parseDay(s))]} ${dayMonth(s)}';

/// Saturday 5 September
String longDay(String s) {
  final d = parseDay(s);
  return '${longDays[weekday(d)]} ${d.day} ${_longMonths[d.month - 1]}';
}

String weekdayName(String s) => longDays[weekday(parseDay(s))];

/// Sat, 5 Sept 2026
String datedDay(String s) => '${days[weekday(parseDay(s))]}, ${fmtDay(s)}';

/// 5 Sept 2025, 09:00
String accessDate(num at) {
  final d = DateTime.fromMillisecondsSinceEpoch(at.toInt());
  return '${fmtDay(iso(d))}, ${pad(d.hour)}:${pad(d.minute)}';
}

/// 15/11/2023, 03:13:20
String fullStamp(num at) {
  final d = DateTime.fromMillisecondsSinceEpoch(at.toInt());
  return '${pad(d.day)}/${pad(d.month)}/${d.year}, ${pad(d.hour)}:${pad(d.minute)}:${pad(d.second)}';
}

String clock() {
  final d = clockSource();
  return '${pad(d.hour)}:${pad(d.minute)}';
}

String timeText(String s) {
  if (s.isEmpty) return '—';
  final h = int.parse(s.substring(0, 2));
  return '${h % 12 == 0 ? 12 : h % 12}${s.substring(2, 5)}${h < 12 ? ' am' : ' pm'}';
}

int minutes(String s) => 60 * int.parse(s.substring(0, 2)) + int.parse(s.substring(3, 5));

String after(String s, int n) {
  final t = min(1439, minutes(s) + n);
  return '${pad(t ~/ 60)}:${pad(t % 60)}';
}

/// One decimal, without a trailing zero: 85, 83.3. Null when nothing counts.
num? pct(num a, num n) {
  if (n == 0) return null;
  final tenths = (1000 * a / n + .5).floor();
  return tenths % 10 == 0 ? tenths ~/ 10 : tenths / 10;
}

String rateLabel(num? x) => x == null ? '—' : '$x%';

int roundHalfUp(num x) => (x + .5).floor();

final _id = RegExp(r'^[a-f0-9]{20}$');
final _time = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
final _day = RegExp(r'^\d{4}-\d\d-\d\d$');

bool validId(Object? s) => s is String && _id.hasMatch(s);
bool validTime(Object? s) => s is String && _time.hasMatch(s);
bool validDay(Object? s) => s is String && _day.hasMatch(s) && iso(parseDay(s)) == s;

String campusId(String x) => x.toUpperCase().replaceAll(RegExp(r'[\s-]+'), '');

/// First letters of the first two words.
String initials(String name) => name
    .trim()
    .split(RegExp(r'\s+'))
    .take(2)
    .map((x) => x.isEmpty ? '' : String.fromCharCode(x.runes.first))
    .join()
    .toUpperCase();

String firstWord(String name) => name.split(RegExp(r'\s'))[0];

const _folds = {
  'a': 'àáâãäåāăą', 'c': 'çćĉċč', 'd': 'ďđ', 'e': 'èéêëēĕėęě', 'g': 'ĝğġģ', 'h': 'ĥħ', 'i': 'ìíîïĩīĭįı', //
  'j': 'ĵ', 'k': 'ķ', 'l': 'ĺļľŀł', 'n': 'ñńņňŉ', 'o': 'òóôõöøōŏő', 'r': 'ŕŗř', 's': 'śŝşš', 't': 'ţťŧ',
  'u': 'ùúûüũūŭůűų', 'w': 'ŵ', 'y': 'ýÿŷ', 'z': 'źżž',
};
final _fold = {
  for (final e in _folds.entries)
    for (final c in e.value.split('')) c: e.key,
};
const _marks = '_-,;:!?.\'"()[]{}@*/\\&#%`^+<=>|~\$';

/// Same order as localeCompare(..., {numeric: true, sensitivity: 'base'}).
int natural(String left, String right) {
  final a = _tokens(left), b = _tokens(right);
  for (var i = 0; i < a.length && i < b.length; i++) {
    final x = a[i], y = b[i];
    if (x.$1 != y.$1) return x.$1.compareTo(y.$1);
    final c = x.$2.compareTo(y.$2);
    if (c != 0) return c;
  }
  return a.length.compareTo(b.length);
}

List<(int, BigInt)> _tokens(String s) {
  final out = <(int, BigInt)>[];
  final text = s.toLowerCase();
  for (var i = 0; i < text.length; i++) {
    final c = _fold[text[i]] ?? text[i];
    final code = c.codeUnitAt(0);
    if (code >= 48 && code <= 57) {
      var end = i;
      while (end < text.length && text.codeUnitAt(end) >= 48 && text.codeUnitAt(end) <= 57) {
        end++;
      }
      out.add((2, BigInt.parse(text.substring(i, end))));
      i = end - 1;
    } else if (c.trim().isEmpty) {
      out.add((0, BigInt.zero));
    } else if (_marks.contains(c)) {
      out.add((1, BigInt.from(_marks.indexOf(c))));
    } else {
      out.add((3, BigInt.from(code)));
    }
  }
  return out;
}
