part of 'app.dart';

const periodNames = {'all': 'All time', 'day': 'Today', 'week': 'This week', 'month': 'This month', 'range': 'Dates'};

/// Reading and changing the open register.
extension Records on App {
  int campusNow() => nowMs() + _clockOffset;
  num editUntil(Session s) => s.created + 72 * 3600000;
  bool canEdit(Session s) => (me?.admin ?? false) || campusNow() < editUntil(s);

  void checkEdit(Session s) {
    if (!canEdit(s)) throw const AppError('Editing has ended. Ask an administrator to update this session.');
  }

  String get _by => (me?.admin ?? false) ? 'Administrator' : db.prefs.name;

  void event(Session s, String message) => db.event(s, message, at: campusNow(), by: _by);

  Session newSession(Course c, String date, String start, String topic) =>
      db.newSession(c, date, start, topic, at: campusNow(), by: _by);

  void mark(Session s, String id, String v, {String source = 'Manual'}) =>
      db.mark(s, id, v, source: source, at: campusNow(), by: _by);

  void faceMark(Session s, String id, {required bool out}) {
    checkEdit(s);
    db.faceMark(s, id, out: out, at: campusNow(), by: _by);
  }

  void finalize(Session s) => db.finalize(s, at: campusNow(), by: _by);

  List<Session> openSessions([String? cid]) =>
      db.sessionList.where((s) => (cid == null || s.cid == cid) && !s.closed && canEdit(s)).toList();

  bool enrolled(Person? p) {
    if (p == null) return false;
    final campus = online ? campusStates[p.id] as Json? : null;
    if (campus != null) return campus['ready'] == true;
    return p.consent.isNotEmpty && ((p.json['face'] as List?)?.length ?? 0) >= 2;
  }

  /// Saves the register, or only one session of it. All changes are stored together.
  /// On failure the last good copy comes back.
  Future<void> save([Session? only]) async {
    try {
      final Json next;
      if (only != null) {
        next = {..._cache, 'sessions/${only.id}': jsonEncode(only)};
      } else {
        next = db.toRows();
      }
      final diff = <String, String?>{
        for (final e in next.entries)
          if (_cache[e.key] != e.value) e.key: e.value as String,
        for (final k in _cache.keys)
          if (!next.containsKey(k)) k: null,
      };
      if (diff.isNotEmpty) await _persist(diff, next);
      _cache = next;
    } catch (_) {
      restoreSaved();
      rethrow;
    }
  }

  void restoreSaved() {
    db = Register.fromRows(_cache);
    if (me != null && db.prefs.name.isEmpty) db.prefs.json['name'] = me!.name;
  }

  bool get nothingStored => _cache.isEmpty;

  // Report choices kept on the page.
  String get monthStart => '${today().substring(0, 8)}01';

  List<Session> filtered({bool all = false}) {
    final now = today();
    final start = switch (page.period) {
      'day' => now,
      'week' => monday(now),
      'month' => monthStart,
      'range' => page.from ?? monthStart,
      _ => '',
    };
    final end = page.period == 'range' ? page.to ?? now : now, cid = page.cid ?? '';
    return db.sessionList
        .where((s) =>
            (all || s.closed) && (cid.isEmpty || s.cid == cid) && s.date.compareTo(start) >= 0 && s.date.compareTo(end) <= 0)
        .toList();
  }

  String get rangeText =>
      page.period == 'range' ? '${page.from ?? monthStart} to ${page.to ?? today()}' : periodNames[page.period]!;

  void reportClass(String cid) {
    if (cid.isNotEmpty && !db.courses.containsKey(cid)) return;
    final next = Place(me!.admin ? 'adminRecords' : 'reports', cid: cid, period: page.period, from: page.from, to: page.to);
    if ((page.cid ?? '').isEmpty && cid.isNotEmpty) {
      go(next);
    } else {
      page = next;
      render();
    }
  }
}
