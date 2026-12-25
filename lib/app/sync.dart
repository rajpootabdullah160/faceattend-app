part of 'app.dart';

enum SyncState { ready, disconnected, refresh }

/// Edits waiting on this device. One encrypted copy per campus and teacher. No login or password.
class Draft {
  Draft(this.user, this.revision, this.before, this.diff);
  Draft.parse(Json j)
    : user = j['user'],
      revision = (j['revision'] as num).toInt(),
      before = (j['before'] as Json).cast<String, String?>(),
      diff = (j['diff'] as Json).cast<String, String?>();
  final String user;
  final int revision;
  final Map<String, String?> before, diff;
  Json toJson() => {'user': user, 'revision': revision, 'before': before, 'diff': diff};
}

const _changedElsewhere = 'Another device changed the same records. Review your saved changes before editing.';

extension Sync on App {
  void _clearSync() {
    _pending = null;
    _conflict = '';
    syncState = SyncState.ready;
    _clockOffset = 0;
    _draftFault = false;
    _lastWatch = 0;
  }

  bool get _campusTeacher => online && me != null && !me!.admin && !me!.temp && me!.isTeacher;

  String get syncLabel {
    if (_draftFault) return 'Could not open saved changes';
    if (_conflict.isNotEmpty) return 'Saved edits need review';
    if (pending) return 'On device · Waiting to sync';
    return switch (syncState) {
      SyncState.disconnected => 'Connection interrupted',
      SyncState.refresh => 'Campus has newer records',
      SyncState.ready => 'Online Campus · Synced',
    };
  }

  bool get syncWaiting => pending || _draftFault || syncState != SyncState.ready;
  String get syncAction => _conflict.isNotEmpty ? 'Review' : 'Sync now';

  void updateSync(SyncState state) {
    syncState = state;
    touch();
  }

  static Json _patch(Json rows, Map<String, String?> diff) {
    final out = {...rows};
    diff.forEach((k, v) => v == null ? out.remove(k) : out[k] = v);
    return out;
  }

  void _canonical(Json next, Json response) {
    ((response['created'] as Json?) ?? {}).forEach((id, created) {
      final s = db.sessions[id];
      if (s == null) return;
      s.json['created'] = created;
      next['sessions/$id'] = jsonEncode(s);
    });
    me!.revision = (response['revision'] as num).toInt();
    _lastWatch = nowMs();
    updateSync(SyncState.ready);
  }

  Draft _draftFor(Map<String, String?> diff) {
    final before = {...?_pending?.before}, all = {...?_pending?.diff, ...diff};
    for (final MapEntry(:key, :value) in all.entries.toList()) {
      if (!before.containsKey(key)) before[key] = _cache[key] as String?;
      if (value == before[key]) {
        all.remove(key);
        before.remove(key);
      }
    }
    return Draft(me!.user, _pending?.revision ?? me!.revision, before, all);
  }

  Future<void> _writeDraft(Draft? value) async {
    if (value == null || value.diff.isEmpty) {
      await rpc('draftClear');
      _pending = null;
      _conflict = '';
      return;
    }
    await rpc('draftWrite', {'value': jsonEncode(value)});
    _pending = value;
  }

  Future<void> _persist(Map<String, String?> diff, Json next) async {
    if (_writing) throw const AppError('Please wait for the current save.');
    if (!me!.admin) {
      for (final k in diff.keys) {
        if (k.startsWith('sessions/') && _cache[k] != null) checkEdit(Session(jsonDecode(_cache[k]) as Json));
      }
    }
    final current = generation;
    _writing = true;
    try {
      if (_draftFault) throw const AppError('Saved edits could not be read. Reopen the app before editing.');
      if (_campusTeacher && pending && _conflict.isNotEmpty) {
        throw const AppError('Review the saved changes before continuing.');
      }
      if (_campusTeacher && (pending || syncState == SyncState.disconnected)) {
        await _writeDraft(_draftFor(diff));
        updateSync(SyncState.disconnected);
        return;
      }
      try {
        _canonical(next, await rpc('commit', {'diff': diff, 'revision': me!.revision}));
      } on AppError catch (e) {
        if (current != generation || !_campusTeacher || !const ['connection', 'stale'].contains(e.code)) rethrow;
        await _writeDraft(_draftFor(diff));
        updateSync(e.code == 'stale' ? SyncState.refresh : SyncState.disconnected);
        _lastWatch = 0;
      }
    } finally {
      _writing = false;
    }
  }

  static bool _different(Json rows, Draft p) =>
      p.diff.keys.any((k) => rows[k] != p.before[k] && rows[k] != p.diff[k]);

  Future<void> _recoverDraft() async {
    updateSync(SyncState.ready);
    _lastWatch = nowMs();
    if (!_campusTeacher) return;
    try {
      final saved = await rpc('draftRead');
      if (saved['value'] == null) return;
      final p = Draft.parse(jsonDecode(saved['value'] as String) as Json);
      if (p.user != me!.user) throw const AppError('Incorrect outbox.');
      _pending = p;
      if (_different(_cache, p)) {
        _conflict = _changedElsewhere;
        return;
      }
      final next = _patch(_cache, p.diff);
      db = Register.fromRows(next);
      _cache = next;
      _lastWatch = 0;
    } catch (_) {
      _draftFault = true;
    }
  }

  /// Whether the record behind a page is still there.
  bool exists(Place p) {
    if ((p.cid ?? '').isNotEmpty && !db.courses.containsKey(p.cid)) return false;
    return switch (p.name) {
      'course' => db.courses.containsKey(p.id),
      'session' => db.sessions.containsKey(p.id),
      'student' => db.people.containsKey(p.id),
      _ => true,
    };
  }

  void _paintCurrent() {
    stack = stack.where(exists).toList();
    if (!exists(page)) return go(Place(me!.admin ? 'adminRecords' : 'history'), reset: true);
    render(preserve: true);
  }

  Future<void> pushDraft({bool override = false, bool discard = false, int expected = -1}) async {
    if (!_campusTeacher || !pending) return;
    final current = generation, copy = _pending!;
    _writing = true;
    try {
      final remote = await rpc('home');
      if (current != generation || !identical(copy, _pending)) return;
      final account = remote['me'] as Json;
      var rows = (remote['rows'] as Json?) ?? <String, dynamic>{};
      if (expected >= 0 && account['revision'] != expected) {
        throw const AppError('Another change arrived. Review again.');
      }
      if (!override && !discard && _different(rows, copy)) {
        _conflict = 'The same record changed on another device. Choose which version of those edits to keep.';
        updateSync(SyncState.refresh);
        return;
      }
      final diff = {
        for (final e in copy.diff.entries)
          if (rows[e.key] != e.value) e.key: e.value,
      };
      if (!discard && diff.isNotEmpty) {
        final reply = await rpc('commit', {'diff': diff, 'revision': account['revision']});
        account['revision'] = reply['revision'];
        rows = _patch(rows, diff);
        ((reply['created'] as Json?) ?? {}).forEach((id, created) {
          rows['sessions/$id'] = jsonEncode((jsonDecode(rows['sessions/$id'] as String) as Json)..['created'] = created);
        });
        remote['rows'] = rows;
      }
      if (current != generation) return;
      await _writeDraft(null);
      hydrate(remote);
      updateSync(SyncState.ready);
      _paintCurrent();
      toast(discard ? 'Campus register restored' : 'Saved changes synced');
    } catch (e) {
      final code = e is AppError ? e.code : null;
      if (!const ['expired', 'connection', 'stale'].contains(code) && current == generation) {
        _conflict = messageOf(e);
        updateSync(SyncState.refresh);
      }
      if (override || discard) rethrow;
    } finally {
      _writing = false;
    }
  }

  /// What the review sheet needs: the reason, a line per change and the campus revision seen.
  Future<({String reason, List<String> lines, int expected})?> draftReview() async {
    if (!pending) return null;
    final remote = await rpc('home'), p = _pending!;
    String line(String k) {
      final v = p.diff[k], row = jsonDecode((v ?? p.before[k])!) as Json;
      if (k == 'prefs') return 'Profile and settings';
      if (k.startsWith('sessions/')) {
        final s = Session(row);
        return '${v != null ? 'Attendance · ' : 'Delete · '}${s.date} · ${timeText(s.start)} · '
            '${s.topic.isEmpty ? 'Session' : s.topic}';
      }
      return '${v != null ? 'Edit · ' : 'Delete · '}${row['roll'] ?? row['name']}';
    }

    return (
      reason: _conflict.isEmpty ? 'Pending records are still on this phone.' : _conflict,
      lines: p.diff.keys.map(line).toList(),
      expected: ((remote['me'] as Json)['revision'] as num).toInt(),
    );
  }

  bool get _canWatch =>
      unlocked && online && me != null && !me!.temp && !me!.isStudent && gate == null && !_hidden && !occupied && page.name != 'camera' &&
      sheet == null && !_picking;

  bool get _typing => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;

  Future<void> syncNow() => _checkCampus(force: true);

  Future<void> _checkCampus({bool force = false}) async {
    if (!_canWatch || _polling) return;
    if (!force && nowMs() - _lastWatch < (page.name == 'session' || pending ? 6000 : 12000)) return;
    if (!force && _typing) return;
    _polling = true;
    _lastWatch = nowMs();
    final user = me!, revision = user.revision, stamp = generation;
    try {
      if (_draftFault) {
        if (force) toast('Saved data is unavailable. Restart the phone and retry.');
        return;
      }
      if (pending && _conflict.isNotEmpty) {
        force ? await reviewDraft() : await rpc('watch', {'revision': revision});
        return;
      }
      if (pending) return await pushDraft();
      final data = await rpc('watch', {'revision': revision});
      if (stamp != generation || !identical(user, me) || revision != me!.revision || pending || !_canWatch) return;
      updateSync(SyncState.ready);
      if (data['same'] == true) {
        if (force) toast('Register is up to date');
        return;
      }
      if (me!.isAdmin && !me!.admin &&
          jsonEncode(accounts) == jsonEncode(App._teachers(data['teachers'])) &&
          jsonEncode(audit) == jsonEncode((data['audit'] as List).reversed.toList())) {
        if (force) toast('Teacher list is up to date');
        return;
      }
      me!.admin ? _openRegister(data, me!.owner!) : hydrate(data);
      _paintCurrent();
      toast('Updated from campus');
    } catch (e) {
      final code = e is AppError ? e.code : null;
      if (force || code == 'expired') {
        toast(messageOf(e));
      } else if (code == 'connection') {
        updateSync(SyncState.disconnected);
      }
    } finally {
      _polling = false;
    }
  }

  void _tick() {
    final s = page.name == 'session' && unlocked ? db.sessions[page.id] : null;
    if (s != null && gate == null && !_writing && !busy && !_saving && shownEditable && !canEdit(s)) {
      render(preserve: true);
      toast('The editing window has ended');
    }
    unawaited(_checkCampus());
  }
}
