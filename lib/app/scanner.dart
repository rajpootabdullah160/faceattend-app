import 'dart:async';
import 'dart:math';

import 'package:camera/camera.dart' show CameraException;
import 'package:flutter/foundation.dart';

import '../domain/trial.dart';
import '../face/camera_feed.dart';
import '../face/face_engine.dart';
import '../face/frame.dart';
import '../face/liveness.dart';
import '../face/orbit.dart';
import 'app.dart';

/// Whose face is being enrolled, or which session is being scanned.
class ScanJob {
  ScanJob({required this.mode, required this.front, this.sid, this.pid, this.profile, this.out = false, //
      this.central = false, this.allocation, this.trial});

  /// single, group, motion or enroll.
  final String mode;
  bool front;
  final String? sid, pid;
  final Json? profile;
  final bool out, central;

  /// Set while the administrator enrolls a student on this device.
  final Allocation? allocation;

  /// Set in an accuracy trial, where nothing is marked: who is really there.
  final ({String? expected, bool fake})? trial;

  /// The head-turn check, once the first look is taken.
  Liveness? live;
  Face? get first => live?.start;
  bool busy = false;
  Orbit orbit = Orbit();
  bool get enrolling => mode == 'enroll';
}

class Match {
  Match(this.index, this.face, this.person, this.detail, {required this.open});
  final int index;
  final Face face;
  final Person? person;
  final String detail;

  /// Can be confirmed by the teacher.
  final bool open;
  bool checked = false;
}

/// What the area below the camera offers.
enum ScanControls { none, retry, retryCamera, scan, review, orbit, orbitDone }

/// Runs the camera screens: teacher scan, guided enrolment and student mode.
/// Face frames exist only here. Only consented enrolment descriptors are saved.
class Scanner extends ChangeNotifier {
  Scanner(this.app, {CameraFeed? feed, FaceEngine? engine})
    : feed = feed ?? PluginCamera(), engine = engine ?? FaceEngine(app.device);

  final App app;
  final CameraFeed feed;
  final FaceEngine engine;
  int _token = 0;

  ScanJob? job;
  String stage = 'Starting…', hint = '';
  ScanControls controls = ScanControls.none;
  bool showGuide = true, showSwitch = true, showVideo = false, orbitGuide = false, finished = false;
  Frame? still;
  List<Match> matches = [];

  // Student mode.
  String gateTitle = '', gateDetail = '', gateKind = '';
  bool gateRetry = false;

  /// Shows why an enrolment was refused.
  void Function(String message) onDuplicate = (_) {};

  void launch(ScanJob next) {
    job = next;
    stage = 'Starting…';
    hint = 'Starting the camera and loading face models…';
    controls = ScanControls.none;
    showGuide = next.mode != 'group';
    showSwitch = true;
    showVideo = orbitGuide = finished = false;
    still = null;
    matches = [];
    app.go(Place('camera'));
  }

  void _closeFeed() {
    showVideo = false;
    unawaited(feed.close());
    notifyListeners();
  }

  void stop() {
    _token++;
    still = null;
    job = null;
    _closeFeed();
  }

  void _say(String text) {
    hint = text;
    notifyListeners();
  }

  static Future<void> _wait(int ms) => Future.delayed(Duration(milliseconds: ms));

  Future<void> startMedia() async {
    final token = ++_token, c = job;
    if (c == null) return;
    c
      ..live = null
      ..busy = true;
    controls = ScanControls.none;
    matches = [];
    still = null;
    showSwitch = showVideo = false;
    hint = 'Opening the camera…';
    notifyListeners();
    var models = false;
    try {
      await feed.open(front: c.front);
      if (token != _token) return;
      showVideo = true;
      _say('Loading on-device face models…');
      models = true;
      await Future.wait([engine.load(), _wait(120)]);
      models = false;
      if (token != _token) return;
      if (c.enrolling) return await _orbitScan();
      _ready();
    } catch (e) {
      if (token != _token) return;
      _closeFeed();
      c.busy = false;
      stage = 'Unavailable';
      showGuide = false;
      controls = ScanControls.retry;
      _say(e is CameraException && e.code.startsWith('CameraAccess')
          ? 'Camera permission is off. Allow camera access in ${app.device.system == 'iOS' ? 'iPhone' : 'Android'} settings, then retry.'
          : models
          ? 'Face models could not load. Check the internet connection, then reload and retry.'
          : 'Cannot open the camera. Close other camera apps, check permissions and retry.');
    }
  }

  void switchCamera() {
    if (job!.busy) return;
    job!.front = !job!.front;
    unawaited(startMedia());
  }

  void _ready([String message = '']) {
    final c = job!, motion = c.mode == 'motion';
    c.busy = false;
    still = null;
    matches = [];
    showVideo = showSwitch = true;
    showGuide = c.mode != 'group';
    stage = motion ? (c.first != null ? 'Step 2 of 2' : 'Step 1 of 2') : 'Ready';
    controls = ScanControls.scan;
    _say(message.isNotEmpty
        ? message
        : c.first != null
        ? '${c.live!.prompt}, then scan again.'
        : c.mode == 'group'
        ? 'Fit up to six faces in view with even lighting.'
        : 'Look straight ahead. Keep one face in view.');
  }

  void retake() {
    job!.live = null;
    _ready();
  }

  static final _known = RegExp(r'^(Keep |No face|Move |Views |Turn |Very |Could not save|Cannot read)');

  Future<void> capture() async {
    final c = job!, token = _token, group = c.mode == 'group';
    if (c.busy || c.enrolling) return;
    if (!feed.active || feed.width == 0) return startMedia();
    c.busy = true;
    final factor = min(1.0, (group ? 1120 : 760) / max(feed.width, feed.height));
    final frame = feed.grab((feed.width * factor).floor(), (feed.height * factor).floor());
    if (frame == null) {
      c.busy = false;
      return startMedia();
    }
    controls = ScanControls.none;
    showSwitch = showVideo = showGuide = false;
    still = frame;
    stage = 'Scanning…';
    _say('Checking this frame on your device…');
    await _wait(65);
    if (token != _token) return;
    try {
      var faces = await engine.detect(frame, group: group);
      if (token != _token) return;
      if (!group && faces[0].vector == null) throw const AppError('Move closer and keep your face centered.');
      final real = group ? 1.0 : await engine.live(frame, faces[0].box);
      if (token != _token) return;
      if (c.mode == 'motion') {
        if (c.live == null && real < photoLimit) {
          throw const AppError('Keep a real face in view. This looks like a photo or screen. '
              'If it is wrong, use better light or mark by hand.');
        }
        final current = faces[0], live = c.live;
        if (live == null) {
          c.live = Liveness(current, count: 1, now: nowMs(), limit: 30000);
          return _ready();
        }
        try {
          live.accept(current, nowMs());
        } catch (_) {
          c.live = null;
          rethrow;
        }
        if (!live.moved) throw AppError('Move further: ${live.prompt}, then scan again.');
        faces = [current..vector = live.start.vector];
        c.live = null;
      }
      final hits = <Face, String?>{};
      if (app.online) {
        final found = faces.where((x) => x.vector != null).toList();
        if (found.isNotEmpty) {
          final reply = await app.campusCall('identify', {'sid': c.sid, 'vectors': [for (final x in found) x.vector]});
          if (token != _token) return;
          final ids = reply['hits'] as List;
          for (final (i, x) in found.indexed) {
            x.vector = null;
            hits[x] = i < ids.length ? ids[i] as String? : null;
          }
        }
      }
      if (c.trial != null) return _record(c.trial!, faces[0], hits, real);
      _review(faces, hits, photo: real < photoLimit);
    } catch (e) {
      if (token != _token) return;
      var message = messageOf(e);
      if (e is! AppError || !_known.hasMatch(message)) {
        message = 'Scan failed. Retry with a clear front view or use manual attendance.';
        if (!engine.compatible) {
          await engine.useCompatible().catchError((_) {});
          message = 'Using compatibility mode. Please scan again.';
        }
      }
      if (token == _token) _ready(message);
    }
  }

  void _record(({String? expected, bool fake}) trial, Face face, Map<Face, String?> hits, double real) {
    final s = app.db.sessions[job!.sid]!, students = [for (final id in s.ids) app.db.people[id]!];
    // A negative threshold keeps the best match, so that the results can be read at any threshold.
    final best = face.vector == null ? null : rankFace(face.vector!, students, -1);
    final x = Trial(expected: trial.expected, fake: trial.fake, found: best?.person?.id ?? hits[face], //
        score: best?.score, live: real, at: nowMs());
    app.trials.add(x);
    final name = (x.score ?? 1) >= app.db.prefs.threshold ? app.db.people[x.found]?.name : null;
    _ready('${app.trials.length} recorded · ${name ?? 'No match'} · '
        '${real < photoLimit ? 'Looks like a photo or screen' : 'Looks like a real face'}. Scan again or go back.');
  }

  void _review(List<Face> faces, Map<Face, String?> hits, {bool photo = false}) {
    final c = job!, s = app.db.sessions[c.sid]!, students = [for (final id in s.ids) app.db.people[id]!];
    final seen = <String>{};
    matches = [];
    for (final (i, face) in faces.indexed) {
      Person? person;
      double? score;
      String? reason = face.reason;
      if (hits.containsKey(face)) {
        person = app.db.people[hits[face]];
        if (hits[face] == null) reason = 'No clear match';
      } else if (face.vector != null) {
        (:person, :score, :reason) = rankFace(face.vector!, students, app.db.prefs.threshold);
      }
      if (person != null) {
        final v = app.db.state(s, person.id);
        if (seen.contains(person.id)) {
          reason = 'Repeated match';
        } else if (c.out) {
          reason = !isPresent(v) ? 'Check in first' : s.mark(person.id)!.o.isNotEmpty ? 'Already checked out' : null;
        } else {
          reason = isPresent(v) ? 'Already checked in' : v == 'E' ? 'Excused · edit manually' : null;
        }
        seen.add(person.id);
      }
      matches.add(Match(i + 1, face, person, [
        if (person != null) person.roll,
        if (person != null && (score ?? 0) != 0) score!.toStringAsFixed(2),
        ?reason,
        if (photo) 'May be a photo or screen',
      ].join(' · '), open: person != null && reason == null));
    }
    stage = 'Review';
    controls = ScanControls.review;
    c.busy = false;
    _say(photo && canConfirm
        ? 'This may be a photo or screen. Confirm only if the student is really here.'
        : canConfirm
        ? 'Check each name against the numbered face. Select only verified students.'
        : 'No new marks. Try again or return to the register.');
  }

  bool get canConfirm => matches.any((m) => m.open);

  void toggle(Match m) {
    m.checked = !m.checked;
    notifyListeners();
  }

  Future<void> accept() async {
    final c = job!, s = app.db.sessions[c.sid]!;
    final ids = [for (final m in matches) if (m.open && m.checked) m.person!.id];
    if (ids.isEmpty) throw const AppError('Select the matches you verified.');
    try {
      for (final id in ids) {
        app.faceMark(s, id, out: c.out);
      }
      await app.save(s);
    } catch (_) {
      app.restoreSaved();
      rethrow;
    }
    if (identical(job, c)) _ready();
    app.toast('${ids.length}${c.out ? ' checked out' : ' checked in'}');
  }

  // ---------------------------------------------------------------- Guided enrolment

  static final _coaching = RegExp(
      r'^(Move |Keep |No face|Center |Face changed|Turn |Use soft|Angle saved|Face the|Make a smaller|Return to)');

  void _drawOrbit() {
    final n = job!.orbit.count;
    showGuide = orbitGuide = true;
    stage = n == 10 ? 'Complete' : '$n / 10';
    controls = n == 10 ? ScanControls.orbitDone : ScanControls.orbit;
    notifyListeners();
  }

  int _check(Frame frame, Face f) {
    final b = f.box, w = frame.width, h = frame.height;
    if (min(b.w, b.h) < max(82, .20 * min(w, h))) throw const AppError('Move a little closer.');
    if (((b.x + b.w / 2) / w - .5).abs() > .24 || ((b.y + b.h / 2) / h - .5).abs() > .25 || //
        b.x < 1 || b.y < 1 || b.right > w - 1 || b.bottom > h - 1) {
      throw const AppError('Center your whole face in the ring.');
    }
    final light = frame.light(
        IntBox((b.x + b.w * .25).round(), (b.y + b.h * .25).round(), (b.w / 2).floor(), (b.h / 2).floor()));
    if (light < 27 || light > 241) throw const AppError('Use soft, even lighting.');
    return job!.orbit.slotFor(f);
  }

  Future<void> _orbitScan() async {
    final c = job!, token = ++_token;
    bool alive() => identical(c, job) && token == _token && app.unlocked;
    c
      ..orbit = Orbit()
      ..busy = false;
    finished = showSwitch = false;
    _drawOrbit();
    _say('Finding your face… Keep the phone still.');
    var misses = 0, failures = 0, stale = 0;
    final slow = Timer(const Duration(milliseconds: 5500), () {
      if (alive() && c.orbit.count == 0) _say('Still looking for a face. Try even light or use Compatibility mode.');
    });
    void retry(String message) {
      _closeFeed();
      controls = ScanControls.retryCamera;
      _say(message);
    }

    try {
      while (alive() && !c.orbit.complete) {
        await _wait(32);
        if (!alive()) return;
        try {
          if (!feed.active) return retry('Camera disconnected. Tap Retry camera.');
          final scale = feed.width == 0 ? 1.0 : min(1.0, 640 / max(feed.width, feed.height));
          final frame = feed.width == 0 ? null : feed.grab((feed.width * scale).round(), (feed.height * scale).round());
          if (frame == null) {
            if (++stale > 45) return retry('Camera paused. Tap Retry camera.');
            continue;
          }
          stale = 0;
          final faces = await engine
              .detect(frame, fast: misses % 6 != 5, pose: (f) => _check(frame, f))
              .timeout(const Duration(seconds: 12));
          if (!alive()) return;
          final f = faces[0];
          if (f.vector == null) throw const AppError('Move a little closer.');
          c.orbit.accept(f);
          misses = failures = 0;
          _drawOrbit();
          _say(f.slot == 9
              ? 'Review and save your scan.'
              : c.orbit.count == 9
              ? 'Look straight ahead again.'
              : 'Follow the dot with small turns. No need to hold still.');
        } catch (e) {
          if (!alive()) return;
          final message = e is AppError ? e.message : '';
          if (message.startsWith('No face')) misses++;
          if (_coaching.hasMatch(message)) {
            failures = 0;
            _say(message);
            continue;
          }
          if (e is TimeoutException || ++failures >= 3) {
            if (!engine.compatible) {
              _say('Switching to compatibility mode…');
              try {
                await engine.useCompatible().timeout(const Duration(seconds: 4));
                failures = 0;
                continue;
              } catch (_) {}
            }
            return retry('Face processing paused. Retry the camera with good lighting.');
          }
          _say('Checking the camera frame again…');
        }
      }
    } finally {
      slow.cancel();
    }
    if (alive()) {
      finished = true;
      _closeFeed();
    }
  }

  Future<void> compatibility() async {
    final c = job;
    if (c == null || !c.enrolling || c.busy) return;
    c.busy = true;
    final token = ++_token;
    _say('Switching to compatibility mode…');
    try {
      await engine.useCompatible().timeout(const Duration(seconds: 5));
      if (token == _token && identical(job, c)) await startMedia();
    } catch (_) {
      if (identical(job, c) && token == _token) {
        c.busy = false;
        _closeFeed();
        _say('Could not switch modes. Reopen this page and retry.');
      }
    }
  }

  void restartOrbit() {
    if (!job!.busy) unawaited(startMedia());
  }

  Future<void> saveOrbit() async {
    final c = job;
    if (c == null || c.busy || c.orbit.count != 10) return;
    final pair = c.orbit.combine();
    if (c.central) return _saveCentral(c, pair);
    final p = app.db.people[c.pid]!;
    if (app.db.peopleList.any((k) => k.id != p.id && k.face != null && similarPair(pair, k.face!))) {
      return _say('Very similar to an existing student. Check the directory before enrolling.');
    }
    c.busy = true;
    p.json['face'] = pair;
    p.json['consent'] = today();
    try {
      await app.save();
    } catch (e) {
      if (identical(job, c)) {
        c.busy = false;
        _say(messageOf(e));
      }
      return;
    }
    if (identical(job, c)) {
      app.goBack();
      app.toast('Face enrolled for ${p.name}');
    }
  }

  Future<void> _saveCentral(ScanJob c, List<List<double>> pair) async {
    c.busy = true;
    final profile = c.profile!;
    try {
      if (c.allocation != null) {
        await app.saveDeviceFace(c.allocation!, c.pid!, profile, pair, () => identical(job, c));
        return;
      }
      await app.campusCall('face', //
          {'batch': profile['batch'], 'roll': profile['roll'], 'pid': c.pid, 'face': pair, 'consent': true});
      if (!identical(job, c)) return;
      (c.pid != null ? app.campusStates[c.pid] as Json : profile)['ready'] = true;
      app.goBack();
      app.toast('Campus face enrolled');
    } catch (e) {
      if (!identical(job, c)) return;
      c.busy = false;
      final message = messageOf(e);
      _say(message);
      if (message.contains('Possible duplicate')) onDuplicate(message);
    }
  }

  // ---------------------------------------------------------------- Student mode

  void _prompt(String title, String detail, [String kind = '']) {
    if (gateTitle == title && gateDetail == detail) return;
    gateTitle = title;
    gateDetail = detail;
    gateKind = kind;
    notifyListeners();
  }

  void pauseGate() {
    stop();
    _prompt('Check-in paused', 'Return the tablet to your teacher.');
  }

  /// Checks in one student after another. Only the authenticated service selects
  /// the student, attendance state and time.
  Future<void> runGate() async {
    stop();
    final current = ++_token, context = app.gate;
    bool live() => current == _token && context != null && identical(app.gate, context);
    if (!live()) return;
    gateRetry = false;
    _prompt('Preparing camera', 'Hold the tablet upright in good light.');
    Face? first;
    List<double>? previous;
    Liveness? check;
    var firstAt = 0, previousAt = 0, misses = 0, failed = 0;
    // Chances of a real face in the straight looks of this student.
    final real = <double>[];
    bool photo() => real.isNotEmpty && real.reduce((a, b) => a + b) / real.length < photoLimit;
    void ask() => _prompt(check!.prompt, 'Move slowly and keep your face inside the oval.');
    try {
      await feed.open(front: true, cropped: true);
      if (!live()) return;
      showVideo = true;
      notifyListeners();
      await Future.wait([engine.load(), _wait(360)]);
      if (!live()) return;
      _prompt('Look at the camera', 'Keep your face inside the oval.');
      while (live()) {
        await _wait(first != null ? 315 : 420);
        if (!live()) return;
        if (!feed.active || feed.width == 0) throw StateError('Camera stopped');
        final scale = min(1.0, 760 / max(feed.width, feed.height));
        final Face seen;
        final double? look;
        try {
          final frame = feed.grab((feed.width * scale).round(), (feed.height * scale).round())!;
          seen = (await engine.detect(frame, fast: first == null && misses % 3 != 2)).first;
          if (!live()) return;
          if (seen.vector == null) throw const AppError('Move closer');
          look = seen.yaw.abs() <= .16 ? await engine.live(frame, seen.box) : null;
          if (!live()) return;
        } catch (e) {
          if (!live()) return;
          misses++;
          // A check in progress goes on. Its time limit still applies.
          if (check == null) first = null;
          previous = null;
          final message = e is AppError ? e.message : '';
          if (message.startsWith('No face')) {
            _prompt('Look at the camera', 'Keep your face inside the oval.');
          } else if (message.startsWith('Keep one')) {
            _prompt('One person at a time', 'Ask others to step out of view.', 'warn');
          } else if (message.startsWith('Move closer')) {
            _prompt('Move closer', 'Center your face and keep still.');
          } else if (misses > 3) {
            rethrow;
          }
          continue;
        }
        misses = 0;
        if (previous != null && scoreOf(previous, seen.vector!) > .755 && nowMs() - previousAt < 12000) {
          _prompt('Next student', 'Please step away from the camera.');
          continue;
        }
        previous = null;
        if (first == null) real.clear();
        if (look != null) real.add(look);
        if (context!.turn) {
          try {
            if (check == null) {
              check = Liveness(seen, count: 3, now: nowMs());
              first = seen;
            } else {
              check.accept(seen, nowMs());
            }
            if (check.complete && photo()) throw const AppError('A real face could not be confirmed. Use even light.');
          } on AppError catch (e) {
            final started = check != null;
            check = first = null;
            if (started && ++failed >= 3) {
              failed = 0;
              _prompt('See your teacher', 'The live check did not pass. Check-in resumes in 20 seconds.', 'warn');
              await _wait(20000);
            } else {
              _prompt(started ? 'Try again' : 'Look at the camera', e.message, started ? 'warn' : '');
              if (started) await _wait(1600);
            }
            continue;
          }
          if (!check.complete) {
            ask();
            continue;
          }
          check = null;
          failed = 0;
        } else if (first == null || nowMs() - firstAt > 10500 || scoreOf(first.vector!, seen.vector!) < .745) {
          first = seen;
          firstAt = nowMs();
          _prompt('Hold still', 'Taking a second reading…');
          continue;
        } else if (photo()) {
          first = null;
          _prompt('See your teacher', 'A real face could not be confirmed.', 'warn');
          await _wait(3000);
          continue;
        }
        _prompt('Checking…', 'Wait for confirmation before moving away.');
        try {
          final reply = await app.rpc('hit', {'a': first!.vector, 'b': seen.vector});
          if (!live()) return;
          previous = seen.vector;
          previousAt = nowMs();
          switch (reply['status']) {
            case 'review':
              _prompt('See your teacher', 'Your existing record was left unchanged.', 'warn');
            case 'duplicate':
              _prompt('Already checked in', 'Attendance is already saved.', 'success');
            case 'done':
              _prompt('Done, ${reply['first']}!', 'Attendance saved. Please pass the tablet.', 'success');
            default:
              throw StateError('Invalid response');
          }
          await _wait(2100);
        } on AppError catch (e) {
          if (!live()) return;
          if (e.code != 'denied' || !RegExp('No clear match|scans differ').hasMatch(e.message)) rethrow;
          _prompt('Try again', 'Use even light or ask the teacher to check your entry.', 'warn');
          await _wait(1600);
        }
        if (!live()) return;
        first = null;
        _prompt('Next student', 'Center your face in the oval.');
      }
    } catch (e) {
      if (!live()) return;
      _closeFeed();
      _prompt('Check-in paused',
          e is AppError && e.code != null ? e.message : 'Check camera access and lighting, then retry.', 'warn');
      gateRetry = true;
      notifyListeners();
    }
  }
}
