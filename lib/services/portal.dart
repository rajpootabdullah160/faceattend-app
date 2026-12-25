import 'dart:convert';
import 'dart:math';

import '../core/app_error.dart';
import '../core/format.dart';
import '../domain/outlook.dart';
import '../domain/register.dart';

/// Encrypted key/value rows. Every write is applied as a whole or not at all.
abstract class Store {
  Future<void> prepareLogin(String user, String password);
  Future<Json> read();

  /// A null value removes the row.
  Future<void> write(Map<String, String?> diff);
}

typedef Hasher = Future<String> Function(String password, String salt, int rounds);

class _Login {
  _Login(this.name, this.epoch) : last = nowMs();
  final String name;
  String kiosk = '', owner = '';
  int last, epoch;
}

const rounds = 210000;
const _hour = 3600000;
final _row = RegExp(r'^(?:prefs|(?:people|courses|sessions)/[a-f0-9]{20})$');
final _user = RegExp(r'^[a-z0-9][a-z0-9._-]{2,39}$');

void _require(bool test, String message) {
  if (!test) throw AppError(message, 'denied');
}

Json _object(Object? text) => jsonDecode(text as String) as Json;
String _text(Json p, String key) => p[key]?.toString() ?? '';
int _int(Json p, String key, [int otherwise = 0]) => (p[key] as num?)?.toInt() ?? otherwise;

/// The account and attendance service for records kept on this device.
/// It decides every identity, role, time limit and match. Callers are never trusted.
class Portal {
  Portal(this.store, this.hasher, {
    this.adminSalt = 'BD8aXmBU5kUfksBxP8hVFA==',
    this.adminHash = '8dwIrvEKpf2nzruqqVCH5b22P0m19ofLBmpVv0aTVTU=',
  });

  final Store store;
  final Hasher hasher;

  /// First administrator password of a new installation, `change-me-first`. It must be changed at sign-in.
  final String adminSalt, adminHash;

  Json? _data;
  final _logins = <String, _Login>{};

  static String randomToken() => base64Url.encode(randomBytes(32)).replaceAll('=', '');

  static bool _same(String actual, String expected) {
    final a = base64.decode(actual), b = base64.decode(expected);
    var bad = a.length ^ b.length;
    for (var i = 0; i < min(a.length, b.length); i++) {
      bad |= a[i] ^ b[i];
    }
    return bad == 0;
  }

  Future<void> _setPass(Json a, String pass) async {
    _require(pass.trim().length >= 10 && pass.length <= 128, 'Choose a password of 10 to 128 characters.');
    final salt = base64.encode(randomBytes(16));
    a
      ..['salt'] = salt
      ..['hash'] = await hasher(pass, salt, rounds)
      ..['epoch'] = _int(a, 'epoch') + 1
      ..['fail'] = 0
      ..['until'] = 0;
  }

  static Json _account(String user, String name, String role) => {
    'user': user, 'name': name, 'role': role, 'id': randomToken(), 'active': true, 'temp': true, 'epoch': 1, //
    'created': nowMs(), 'revision': 0,
  };

  Future<void> _init() async {
    if (_data != null) return;
    _data = await store.read();
    if (_data!.containsKey('account/admin')) return;
    try {
      final admin = _account('admin', 'Administrator', 'admin')
        ..['salt'] = adminSalt
        ..['hash'] = adminHash;
      await _persist({'account/admin': jsonEncode(admin)});
    } catch (_) {
      _data = null;
      rethrow;
    }
  }

  Future<void> _persist(Map<String, String?> diff) async {
    await store.write(diff);
    diff.forEach((k, v) => v == null ? _data!.remove(k) : _data![k] = v);
  }

  Json? _get(String user) {
    final v = _data!['account/$user'];
    return v == null ? null : _object(v);
  }

  Future<void> _put(Json a) => _persist({'account/${a['user']}': jsonEncode(a)});

  static String _prefix(Json a) => 'space/${a['id']}/';

  Json _owned(Json a) {
    final p = _prefix(a);
    return {
      for (final e in _data!.entries)
        if (e.key.startsWith(p)) e.key.substring(p.length): e.value,
    };
  }

  static Json _summary(Json a) => {
    for (final k in const ['user', 'name', 'role', 'temp', 'active', 'created', 'lastLogin', 'revision'])
      if (a.containsKey(k)) k: a[k],
  };

  Json _inspect(Json target) => {
    'me': _summary(target)
      ..['admin'] = true
      ..['temp'] = false,
    'rows': _owned(target),
  };

  Json _teacher(String user) {
    final target = _user.hasMatch(user) ? _get(user) : null;
    _require(target != null && target['role'] == 'teacher', 'Select a teacher first.');
    return target!;
  }

  Json _stats(Json target) {
    final keys = _owned(target).keys;
    int count(String type) => keys.where((k) => k.startsWith(type)).length;
    return _summary(target)
      ..['nclasses'] = count('courses/')
      ..['npeople'] = count('people/')
      ..['nsessions'] = count('sessions/');
  }

  List<dynamic> get _audit => jsonDecode(_data!['audit'] as String? ?? '[]') as List;

  String _audited(String action, String user) {
    final audit = _audit..add({'at': nowMs(), 'action': action, 'user': user});
    return jsonEncode(audit.length > 100 ? audit.sublist(audit.length - 100) : audit);
  }

  Json _overview(Json a) {
    final out = <String, dynamic>{'me': _summary(a)};
    if (a['temp'] == true || a['role'] == 'student') return out;
    out['place'] = _place;
    if (a['role'] == 'admin') {
      out['teachers'] = [
        for (final e in _data!.entries)
          if (e.key.startsWith('account/'))
            if (_object(e.value) case final t when t['role'] == 'teacher') _stats(t),
      ];
      out['audit'] = _audit;
    } else {
      out['rows'] = _owned(a);
      out['legacy'] = _data!.containsKey('prefs');
    }
    return out;
  }

  Json? get _place => _data!['place'] == null ? null : _object(_data!['place']);

  Iterable<Json> _accounts(String role) =>
      _data!.entries.where((e) => e.key.startsWith('account/')).map((e) => _object(e.value)).where((a) => a['role'] == role);

  /// A student's own finished attendance in every register on this device.
  Json _mine(Json a) => {
    'items': [
      for (final t in _accounts('teacher')) ...ownCourses(Register.fromRows(_owned(t)), a['user'], t['name']),
    ],
    'next': null,
  };

  Future<Json> _setPlace(Json admin, Object? place) async {
    if (place is Json) {
      final radius = place['radius'], lat = place['lat'], lng = place['lng'];
      _require(lat is num && lat.abs() <= 90 && lng is num && lng.abs() <= 180, 'Choose a place.');
      _require(radius is num && radius >= 50 && radius <= 5000, 'Choose a radius of 50 to 5000 metres.');
    }
    await _persist({
      'place': place == null ? null : jsonEncode(place),
      'audit': _audited(place == null ? 'Campus area removed' : 'Campus area set', 'admin'),
    });
    return _overview(admin);
  }

  static int _backoff(int fails) => min(300000, 30000 << min(4, fails - 5));

  Future<void> _authenticate(Json? a, String secret) async {
    final now = nowMs();
    _require(a != null && a['active'] == true, 'Invalid login or account disabled.');
    final wait = _int(a!, 'until') - now;
    _require(wait <= 0, 'Try again in ${wait ~/ 1000 + 1} seconds.');
    if (secret.length > 128 || !_same(await hasher(secret, a['salt'], rounds), a['hash'])) {
      final fails = _int(a, 'fail') + 1;
      a['fail'] = fails;
      if (fails >= 5) a['until'] = now + _backoff(fails);
      await _put(a);
      throw AppError(fails >= 5 ? 'Too many attempts. Try again later.' : 'Invalid login or password.', 'auth');
    }
    if (_int(a, 'fail') > 0) {
      a
        ..['fail'] = 0
        ..['until'] = 0;
      await _put(a);
    }
  }

  Future<void> _saveRows(Json a, Map<String, String?> diff) {
    a['revision'] = _int(a, 'revision') + 1;
    return _persist({...diff, 'account/${a['user']}': jsonEncode(a)});
  }

  Future<Json> _adminChange(Json admin, String op, Json p) async {
    final user = _text(p, 'user').trim().toLowerCase(), name = _text(p, 'name').trim();
    _require(_user.hasMatch(user) && user != 'admin',
        'Use a unique teacher username of 3–40 letters, digits, dots, dashes or underscores.');
    var target = _get(user);
    final String label;
    if (op == 'create') {
      _require(target == null, 'This username is already in use.');
      final student = p['role'] == 'student';
      _require(name.isNotEmpty && name.length <= 80, student ? 'Enter a name.' : 'Enter the teacher’s full name.');
      target = _account(user, name, student ? 'student' : 'teacher');
      await _setPass(target, _text(p, 'password'));
      label = student ? 'Student created' : 'Teacher created';
    } else {
      _require(target != null && target['role'] != 'admin', 'Teacher not found.');
      if (op == 'reset') {
        await _setPass(target!, _text(p, 'password'));
        target['temp'] = true;
        label = 'Password reset';
      } else if (op == 'status') {
        final active = p['active'] as bool;
        target!
          ..['active'] = active
          ..['epoch'] = _int(target, 'epoch') + 1;
        label = active ? 'Access enabled' : 'Access disabled';
      } else if (op == 'remove') {
        final space = _prefix(target!);
        await _persist({
          for (final k in _data!.keys)
            if (k.startsWith(space)) k: null,
          'account/$user': null,
          'audit': _audited(target['role'] == 'student' ? 'Student deleted' : 'Teacher deleted', user),
        });
        return _overview(admin);
      } else {
        throw const AppError('Administrator action required.', 'denied');
      }
    }
    await _persist({'account/$user': jsonEncode(target), 'audit': _audited(label, user)});
    return _overview(admin);
  }

  Json _authorized(_Login? login) {
    final now = nowMs();
    if (login == null || now - login.last > _hour) throw const AppError('Session expired. Sign in again.', 'expired');
    final a = _get(login.name);
    if (a == null || a['active'] != true || _int(a, 'epoch') != login.epoch) {
      throw const AppError('Access changed. Sign in again.', 'expired');
    }
    login.last = now;
    return a;
  }

  bool canConfigure(String token) {
    try {
      final a = _authorized(_logins[token]);
      return a['temp'] == false && a['role'] == 'admin';
    } catch (_) {
      return false;
    }
  }

  Future<Json> request(String token, String op, Json p) async {
    try {
      if (op == 'logout') {
        _logins.remove(token);
        return {'ok': true};
      }
      if (_data == null && op == 'login') {
        final user = _text(p, 'user').trim().toLowerCase(), pass = _text(p, 'password');
        _require(_user.hasMatch(user) && pass.isNotEmpty && pass.length <= 128, 'Enter your username and password.');
        await store.prepareLogin(user, pass);
      }
      await _init();
      return (await _execute(token, op, p))
        ..['ok'] = true
        ..['now'] = nowMs();
    } on AppError catch (e) {
      return {'ok': false, 'code': e.code ?? 'denied', 'error': e.message};
    } on Object catch (e) {
      final incomplete = e is TypeError || e is FormatException || e is NoSuchMethodError;
      return {
        'ok': false,
        'code': 'storage',
        'error': incomplete
            ? 'A saved record or request is incomplete. Keep the app installed and contact support. [DATA-01]'
            : 'The operation could not finish. Restart the app and keep your existing data. [APP-01]',
      };
    }
  }

  Future<Json> _execute(String token, String op, Json p) async {
    if (op == 'login') {
      final user = _text(p, 'user').trim().toLowerCase();
      final a = _user.hasMatch(user) ? _get(user) : null;
      _require(a != null && a['role'] == p['role'], 'Invalid login or role.');
      await _authenticate(a, _text(p, 'password'));
      a!['lastLogin'] = nowMs();
      await _put(a);
      _logins.remove(token);
      _logins.removeWhere((_, l) => nowMs() - l.last > _hour);
      _require(_logins.length < 1024, 'Too many active sessions. Please try later.');
      final id = randomToken();
      _logins[id] = _Login(user, _int(a, 'epoch'));
      return _overview(a)..['token'] = id;
    }
    final l = _logins[token];
    var a = _authorized(l);
    final admin = a['role'] == 'admin';
    if (l!.kiosk.isNotEmpty) {
      if (op == 'leave') {
        await _authenticate(a, _text(p, 'password'));
        final out = admin ? _inspect(_teacher(l.owner)) : _overview(a);
        l
          ..kiosk = ''
          ..owner = '';
        return out;
      }
      _require(op == 'hit', 'Student mode is locked. The teacher must unlock first.');
      return _hit(admin ? _teacher(l.owner) : a, l.kiosk, p, admin);
    }
    if (op == 'password') {
      final pass = _text(p, 'password');
      if (a['temp'] != true) await _authenticate(a, _text(p, 'current'));
      _require(pass.length <= 128 && pass.trim().length >= 10, 'Your password needs at least 10 characters.');
      _require(!_same(await hasher(pass, a['salt'], rounds), a['hash']), 'Choose a different password.');
      await _setPass(a, pass);
      a['temp'] = false;
      await _put(a);
      l.epoch = _int(a, 'epoch');
      return _overview(a);
    }
    _require(a['temp'] == false, 'Set a new password to continue.');
    if (op == 'home') return _overview(a);
    if (a['role'] == 'student') {
      _require(op == 'mine', 'Access denied.');
      return _mine(a);
    }
    if (op == 'verify') {
      await _authenticate(a, _text(p, 'password'));
      return {};
    }
    if (admin) {
      if (op == 'watch' && _text(p, 'owner').isEmpty) return _overview(a);
      if (op == 'place') return _setPlace(a, p['place']);
      if (op == 'students') {
        return {'items': [for (final x in _accounts('student')) _summary(x)]};
      }
      if (!const ['inspect', 'commit', 'begin', 'watch'].contains(op)) return _adminChange(a, op, p);
      a = _teacher(_text(p, 'owner'));
      if (op == 'inspect') return _inspect(a);
    } else {
      _require(_text(p, 'owner').isEmpty && op != 'inspect', 'Access denied.');
      _require(op != 'claim', 'Administrator assignment required.');
    }
    if (op == 'watch') {
      if (_int(p, 'revision', -1) == _int(a, 'revision')) return {'same': true};
      return admin ? _inspect(a) : _overview(a);
    }
    if (_int(p, 'revision', -1) != _int(a, 'revision')) {
      throw const AppError('This register changed on another device. Sign in again to reload it.', 'stale');
    }
    final ns = _prefix(a);
    if (op == 'begin') {
      final sid = p['sid'] as String;
      _require(validId(sid), 'Invalid session.');
      if (!admin) requireOnCampus(_place, p['at']);
      _require(_openSession(ns, sid, admin).ids.isNotEmpty, 'Empty register.');
      l
        ..kiosk = sid
        ..owner = a['user'];
      return {};
    }
    _require(op == 'commit', 'Teacher action unavailable.');
    return _commit(a, ns, asJsonMap(p['diff']), admin);
  }

  Future<Json> _commit(Json a, String ns, Json diff, bool admin) async {
    final changes = <String, String?>{}, created = <String, dynamic>{};
    var removed = false, checkLinks = false;
    for (final MapEntry(:key, value: raw) in diff.entries) {
      _require(_row.hasMatch(key), 'Invalid record key.');
      final record = key.startsWith('sessions/');
      _require(admin || record, 'Only administrators can manage rosters.');
      final before = record && _data!.containsKey(ns + key) ? _object(_data![ns + key]) : null;
      if (before != null) _editable(before, admin);
      if (raw == null) {
        if (before != null) removed = true;
        if (!record) checkLinks = true;
        changes[ns + key] = null;
        continue;
      }
      var value = raw as String;
      _require(value.length < 1500000, 'Record too large.');
      final row = _object(value);
      if (key != 'prefs') _require(key.endsWith('/${row['id']}'), 'Incorrect record ID.');
      if (record) {
        for (final MapEntry(key: pid, value: m as Json) in (row['marks'] as Json).entries) {
          if (m['v'] == 'L') m['v'] = 'P';
          final v = m['v'];
          _require(
              v == 'P' || v == 'A' || (v == 'E' && ((before?['marks'] as Json?)?[pid] as Json?)?['v'] == 'E'),
              'Choose Present or Absent.');
        }
        final ids = row['ids'] as List;
        if (!admin) {
          final cid = row['cid'];
          _require(validId(cid) && _data!.containsKey('${ns}courses/$cid'), 'Choose an assigned course.');
          final c = _object(_data!['${ns}courses/$cid']);
          _require(before == null ? c['archived'] != true : cid == before['cid'], 'Course unavailable.');
          _require(ids.isNotEmpty && jsonEncode(ids) == jsonEncode((before ?? c)['ids']),
              'Assigned roster cannot change.');
        }
        if (before != null) {
          _require(_int(before, 'created') == _int(row, 'created'), 'Original session time cannot change.');
        } else {
          final now = nowMs();
          var stamp = _int(row, 'created', now);
          if (stamp <= 0 || stamp > now) stamp = now;
          row['created'] = stamp;
          created[row['id']] = stamp;
        }
        value = jsonEncode(row);
      }
      if (key.startsWith('people/') && row.containsKey('face')) {
        final views = row['face'] as List;
        _require(views.length == 2 && _text(row, 'consent').isNotEmpty, 'Enroll two views with consent.');
        for (final vector in views.cast<List<dynamic>>()) {
          _require(vector.length == 128, 'Face sample incomplete.');
          _require(vector.every((x) => (x as num).isFinite), 'Invalid face sample.');
        }
      }
      changes[ns + key] = value;
    }
    if (checkLinks) {
      final rows = _owned(a);
      diff.forEach((k, v) => v == null ? rows.remove(k) : rows[k] = v);
      for (final e in rows.entries) {
        if (!e.key.startsWith('sessions/') && !e.key.startsWith('courses/')) continue;
        final row = _object(e.value);
        if (e.key.startsWith('sessions/')) {
          _require(rows.containsKey('courses/${row['cid']}'), 'Keep the class associated with this session.');
        }
        _require((row['ids'] as List).every((id) => rows.containsKey('people/$id')),
            'Keep students associated with a register.');
      }
    }
    if (removed || admin) {
      changes['audit'] = _audited(
          '${admin ? 'Administrator' : 'Teacher'}${removed ? ' deleted session' : ' edited register'}', a['user']);
    }
    if (changes.isNotEmpty) await _saveRows(a, changes);
    return {'revision': _int(a, 'revision'), 'created': created};
  }

  static void _editable(Json session, bool admin) {
    if (!admin && _int(session, 'created') <= nowMs() - 72 * _hour) {
      throw const AppError('The 72-hour window has ended. Ask your administrator to make this change.', 'closed');
    }
  }

  Session _openSession(String ns, String sid, bool admin) {
    _require(_data!.containsKey('${ns}sessions/$sid'), 'Session unavailable.');
    final s = Session(_object(_data!['${ns}sessions/$sid']));
    _require(!s.closed, 'Session is closed.');
    _editable(s.json, admin);
    return s;
  }

  static double _similarity(List<dynamic> v, List<dynamic> w) {
    _require(v.length == 128 && w.length == 128, 'Invalid face sample.');
    var sum = .0;
    for (var j = 0; j < 128; j++) {
      final d = (v[j] as num) - (w[j] as num);
      sum += d * d;
    }
    return 1 - sqrt(sum) / 2;
  }

  /// A locked device may submit two live descriptors. It never names a student or a status.
  Future<Json> _hit(Json account, String sid, Json p, bool admin) async {
    final ns = _prefix(account), session = _openSession(ns, sid, admin);
    final one = p['a'] as List, two = p['b'] as List;
    final prefs = _object(_data!['${ns}prefs']);
    final threshold = max(.77, (prefs['threshold'] as num?)?.toDouble() ?? .77);
    _require(_similarity(one, two) >= .745, 'The two scans differ. Try again.');
    var best = .0, next = .0;
    Person? winner;
    for (final id in session.ids) {
      if (!validId(id) || !_data!.containsKey('${ns}people/$id')) continue;
      final student = Person(_object(_data!['${ns}people/$id']));
      final faces = student.json['face'];
      if (faces is! List || faces.length != 2 || student.consent.isEmpty) continue;
      var x = .0, y = .0;
      for (final view in faces) {
        if (view is! List || view.length != 128) continue;
        x = max(x, _similarity(one, view));
        y = max(y, _similarity(two, view));
      }
      final score = min(x, y);
      if (score > best) {
        next = best;
        best = score;
        winner = student;
      } else {
        next = max(next, score);
      }
    }
    _require(winner != null && best >= threshold && best - next >= .025, 'No clear match. Please try again.');
    final result = <String, dynamic>{'first': winner!.name.trim().split(RegExp(r'\s+'))[0]};
    final existing = session.mark(winner.id);
    if (existing != null) return result..['status'] = isPresent(existing.v) ? 'duplicate' : 'review';
    final time = session.date == today() ? clock() : '', at = nowMs();
    session.marks[winner.id] = {'v': 'P', 't': time, 'o': '', 'm': 'Tablet face', 'n': '', 'at': at};
    (session.json['log'] as List).add({
      'at': at,
      'by': 'Tablet check-in',
      'msg': '${winner.roll} · ${time.isEmpty ? 'Rescan' : time} · Present',
    });
    await _saveRows(account, {'${ns}sessions/$sid': jsonEncode(session)});
    return result..['status'] = 'done';
  }
}

Json asJsonMap(Object? value) => value as Json;
