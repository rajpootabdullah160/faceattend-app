part of 'app.dart';

/// The department's published classes for one semester: teachers with their
/// courses, and classes for which the timetable names nobody.
extension type Timetable(Json json) {
  static const fall2026 = 'assets/timetables/fall-2026.json';

  String get title => json['title'];
  List<Json> get teachers => (json['teachers'] as List).cast<Json>();
  List<Json> get unassigned => (json['unassigned'] as List).cast<Json>();
  int get courses => teachers.fold(0, (n, t) => n + (t['courses'] as List).length);
}

class TimetableResult {
  int teachers = 0, courses = 0;

  /// Accounts from before the timetable that received its courses.
  final List<String> reused = [];

  /// Usernames that already belong to somebody else.
  final List<String> taken = [];
}

/// The campus server only accepts these degrees as batches. Other sections keep a written name.
final _campusBatch = RegExp(r'^(SP|FA)\d\d-(BCS|BDS|BCY|BAI|BCE)$');

extension Timetables on App {
  Future<Timetable> readTimetable(String asset) async =>
      Timetable(jsonDecode(await rootBundle.loadString(asset)) as Json);

  /// Creates missing accounts and adds missing courses. Existing passwords, courses, rosters and
  /// sessions are never changed, so it can be repeated after an interruption.
  Future<TimetableResult> addTimetable(Timetable table, String password) async {
    adminOnly();
    final result = TimetableResult(), list = table.teachers;
    try {
      for (final (i, t) in list.indexed) {
        // `existing` names accounts the same teacher may already have under another spelling.
        final earlier = (t['existing'] as List?) ?? const [];
        final own = accounts.where((a) => earlier.contains(a.user)).firstOrNull;
        final name = t['name'] as String, user = own?.user ?? t['user'] as String, known = own ?? teacher(user);
        if (i % 5 == 0) toast('Adding teachers · $i of ${list.length}');
        if (known != null && !known.active) continue;
        if (known == null) {
          setAccounts(await rpc('create', {'user': user, 'name': name, 'password': password}));
          result.teachers++;
        } else if (own != null) {
          result.reused.add(user);
        } else if (known.name.toLowerCase() != name.toLowerCase()) {
          result.taken.add(user);
          continue;
        }
        final data = await rpc('inspect', {'owner': user}), rows = data['rows'] as Json, diff = <String, String?>{};
        for (final (j, c) in (t['courses'] as List).cast<Json>().indexed) {
          final key = 'courses/${c['id']}';
          if (rows.containsKey(key)) continue;
          final batch = c['batch'] as String, group = c['group'] as String;
          final campus = online && _campusBatch.hasMatch(batch);
          final section = [batch, group].where((x) => x.isNotEmpty).join(campus ? ' · ' : ' ');
          diff[key] = jsonEncode({
            'id': c['id'], 'colour': colours[j % colours.length], 'name': c['name'], //
            'batch': campus ? batch : '', 'group': campus ? group : section, 'section': section,
            'room': c['room'], 'grace': 0, 'ids': <String>[], 'slots': c['slots'],
          });
        }
        if (diff.isEmpty) continue;
        result.courses += diff.length;
        if (rows['prefs'] == null) diff['prefs'] = jsonEncode({...freshPrefs(), 'name': name});
        await rpc('commit', {'owner': user, 'revision': (data['me'] as Json)['revision'], 'diff': diff});
      }
    } finally {
      if (unlocked) await reloadAdmin();
    }
    return result;
  }
}
