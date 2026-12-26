import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

import '../core/app_error.dart';
import '../core/format.dart';
import '../domain/csv.dart';
import '../domain/outlook.dart';
import '../domain/register.dart';
import '../domain/trial.dart';
import '../domain/reports.dart';
import '../face/face_engine.dart';
import '../services/backend.dart';
import '../services/campus.dart';
import '../services/device.dart';
import 'fields.dart';
import 'place.dart';
import 'scanner.dart';

export '../core/app_error.dart';
export '../core/format.dart';
export '../domain/register.dart' hide Mark;
export 'fields.dart' hide Submit;
export 'place.dart';
export 'scanner.dart';

part 'allocations.dart';
part 'personal.dart';
part 'records.dart';
part 'sync.dart';
part 'timetable.dart';

const _bottomTabs = ['home', 'classes', 'history', 'reports'];

/// The state of the running app: who is signed in, the open register, the page and the sheet.
/// Screens read it and call it. It holds no widgets apart from the open sheet's builder.
class App extends ChangeNotifier {
  App(this.device, {Backend? backend, Scanner Function(App)? scanner}) : backend = backend ?? Backend(device) {
    this.scanner = (scanner ?? Scanner.new)(this);
  }

  final Device device;
  final Backend backend;
  late final Scanner scanner;

  // Session.
  Me? me;
  bool unlocked = false, online = false, legacy = false, passwordStorage = false;
  String chosen = 'admin';
  Gate? gate;
  Register db = Register();
  Json _cache = {};
  List<Account> accounts = [];

  /// Registers the administrator has already loaded, valid while the teacher's revision is the same.
  final Map<String, (String, Register)> _loaded = {};
  List<Json> audit = [];

  /// What a signed-in student sees. Null until it has loaded.
  List<OwnCourse>? own;
  String ownError = '';

  /// Where attendance may be taken, when the administrator has set an area.
  Json? area;
  String _reminded = '';

  /// The campus server's version, from its last reply. Older servers do not send one.
  int serverVersion = 0;

  /// Student sign-in, campus area and removing accounts need the newer campus server.
  bool get modern => !online || serverVersion >= 5;

  /// Attempts of the accuracy trial. They are never saved.
  final List<Trial> trials = [];

  /// Campus face enrollment by student record.
  Json campusStates = {};
  int generation = 0, _clockOffset = 0;

  // Work in progress. New taps wait until it is done.
  bool busy = false, _saving = false, _writing = false, waitingForView = false, _hidden = false;
  bool get occupied => busy || _saving || _writing || waitingForView;

  // Navigation.
  Place page = Place('home');
  List<Place> stack = [];
  Sheet? sheet;
  final scroll = ScrollController();

  /// Grows whenever the page is drawn anew. [fresh] pages also slide in.
  int serial = 0;
  bool fresh = true;

  /// The sign-in and first password pages have a form outside a sheet.
  FormModel? pageForm;

  String toastText = '';
  Timer? _toastTimer, _watchTimer;
  bool _picking = false;

  /// Whether the session screen was drawn with editing controls.
  bool shownEditable = false;

  /// Shows the choices for edits that conflict with the campus. Set by the interface.
  Future<void> Function() reviewDraft = () async {};

  // Sync with the Online Campus.
  Draft? _pending;
  String _conflict = '';
  SyncState syncState = SyncState.ready;
  bool _polling = false, _draftFault = false;
  int _lastWatch = 0;

  bool get pending => _pending != null;
  bool get inKiosk => gate != null;
  bool get isTeacher => me != null && me!.isTeacher && !me!.admin;

  Future<void> start() async {
    await device.start();
    device.watch(sleep: sleep, wake: (expired) => wake(expired: expired));
    online = device.campus.isNotEmpty;
    unawaited(device.protect(false));
    _watchTimer = Timer.periodic(const Duration(seconds: 2), (_) => _tick());
    render();
  }

  @override
  void dispose() {
    _watchTimer?.cancel();
    _toastTimer?.cancel();
    scroll.dispose();
    super.dispose();
  }

  void touch() => notifyListeners();

  // ---------------------------------------------------------------- Requests

  Future<Json> rpc(String op, [Json args = const {}]) async {
    final epoch = generation;
    if (me != null && me!.admin && const ['commit', 'watch'].contains(op)) args = {...args, 'owner': me!.owner};
    if (op == 'commit') _saving = true;
    final Json result;
    try {
      result = await backend.request(op, args);
    } finally {
      if (op == 'commit') _saving = false;
    }
    if (epoch != generation) throw const AppError('Signed out.');
    if (online && result['now'] != null) serverVersion = (result['v'] as num?)?.toInt() ?? 0;
    if (result['ok'] == true) {
      if (result['now'] != null && online) _clockOffset = (result['now'] as num).toInt() - nowMs();
      return result;
    }
    final code = result['code'] as String?, message = '${result['error'] ?? ''}';
    if (unlocked && op != 'logout' && code == 'expired') lock();
    if (code == 'connection' && online) updateSync(SyncState.disconnected);
    if (code == 'stale' && online) updateSync(SyncState.refresh);
    throw AppError(message.isEmpty ? 'Please try again.' : message, code);
  }

  Future<Json> campusCall(String cmd, [Json extra = const {}]) =>
      rpc('directory', {'cmd': cmd, 'batch': ?page.batch?.batch, ...extra});

  void hydrate(Json result) {
    final rows = (result['rows'] as Json?) ?? <String, dynamic>{}, next = Register.fromRows(rows);
    final account = Me(result['me'] as Json);
    if (next.prefs.name.isEmpty) next.prefs.json['name'] = account.name;
    _cache = rows;
    db = next;
    me = account;
    unlocked = true;
    legacy = result['legacy'] == true;
    accounts = _teachers(result['teachers']);
    audit = ((result['audit'] as List?) ?? []).reversed.toList().cast<Json>();
    unawaited(device.protect(db.prefs.secure || account.temp));
    area = result['place'] as Json?;
    if (account.isStudent && !account.temp) unawaited(loadOwn());
    if (account.isTeacher && !account.admin && !account.temp) unawaited(updateReminders());
  }

  static List<Account> _teachers(Object? list) => [
    for (final t in (list as List?) ?? const []) Account(t as Json),
  ]..sort((a, b) => natural(a.name, b.name));

  void setAccounts(Json result) => accounts = _teachers(result['teachers']);

  Account? teacher(String? user) => accounts.where((t) => t.user == user).firstOrNull;

  Future<void> signIn(String user, String password) async {
    final Json result;
    try {
      result = await rpc('login', {'user': user.trim(), 'password': password, 'role': chosen, 'campus': online});
    } on AppError catch (e) {
      if (chosen != 'student' || modern || e.code != 'auth') rethrow;
      throw const AppError('This campus server does not offer student sign-in yet. Ask the administrator to update it.');
    }
    passwordStorage = !online && result['passwordStorage'] == true;
    hydrate(result);
    await _recoverDraft();
    go(Place('home'), reset: true);
  }

  Future<void> changePassword(Map<String, String> f) async {
    if (f['password'] != f['again']) throw const AppError('The passwords do not match.');
    if (pending) throw const AppError('Sync pending changes first.');
    hydrate(await rpc('password', {'current': f['current'] ?? '', 'password': f['password']}));
    await _recoverDraft();
    go(Place('home'), reset: true);
    toast('Password updated');
  }

  void showStaff(Json result) {
    hydrate(result);
    page.query = '';
    render(preserve: true);
  }

  Future<void> reloadAdmin() async => showStaff(await rpc('home'));

  /// The signed-in identity remains the administrator. Owner is only the scope of the register.
  void _openRegister(Json data, String owner) {
    final target = data['me'] as Json;
    if (!unlocked || !me!.isAdmin || target['admin'] != true || target['user'] != owner) {
      throw const AppError('Cannot open this register.');
    }
    final rows = (data['rows'] as Json?) ?? <String, dynamic>{}, next = Register.fromRows(rows);
    if (next.prefs.name.isEmpty) next.prefs.json['name'] = target['name'];
    _cache = rows;
    db = next;
    me = Me(me!.json, admin: true, owner: owner, ownerName: target['name'], revision: (target['revision'] as num).toInt());
    _lastWatch = nowMs();
    updateSync(SyncState.ready);
  }

  Future<void> inspect(String user, [String? cid]) async {
    if (waitingForView || !me!.isAdmin || me!.admin) return;
    waitingForView = true;
    try {
      _openRegister(await rpc('inspect', {'owner': user}), user);
      go(Place('adminRecords'), reset: true);
      if (cid != null && db.courses.containsKey(cid)) reportClass(cid);
    } finally {
      waitingForView = false;
    }
  }

  Future<void> backAdmin() async {
    if (waitingForView || !(me?.admin ?? false)) return;
    final admin = me = Me(me!.json, admin: false);
    _cache = {};
    db = Register();
    _lastWatch = 0;
    go(Place('home'), reset: true);
    final stamp = generation;
    waitingForView = true;
    try {
      final result = await rpc('home');
      if (stamp == generation && identical(me, admin)) showStaff(result);
    } catch (_) {
      if (identical(me, admin)) toast('Showing saved teacher list. Refresh to retry.');
    } finally {
      waitingForView = false;
    }
  }

  Future<void> refreshFaces() async {
    if (online && isTeacher && !inKiosk) campusStates = (await campusCall('status'))['states'] as Json;
  }

  void adminOnly() {
    if (me?.isAdmin != true) throw const AppError('Administrator access required.');
  }

  /// Signs out and forgets everything on screen.
  void lock() {
    if (!unlocked && gate == null) return;
    scanner.stop();
    unawaited(device.kiosk(false));
    unawaited(device.protect(false));
    campusStates = {};
    ++generation;
    rpc('logout').ignore();
    _clearSync();
    unlocked = false;
    me = null;
    gate = null;
    accounts = [];
    _loaded.clear();
    own = null;
    ownError = _reminded = '';
    trials.clear();
    area = null;
    serverVersion = 0;
    audit = [];
    legacy = false;
    _cache = {};
    db = Register();
    stack = [];
    page = Place('home');
    toast('');
    render();
  }

  /// The app left the screen.
  void sleep() {
    _hidden = true;
    if (gate != null) {
      lock();
    } else if (page.name == 'camera') {
      scanner.stop();
      page = stack.isEmpty ? Place('home') : stack.removeLast();
      render();
    }
  }

  void wake({required bool expired}) {
    Campus.reset(); // The network may have changed.
    _hidden = false;
    if (expired) lock();
    _lastWatch = 0;
    unawaited(_checkCampus());
  }

  // ---------------------------------------------------------------- Student mode

  Future<void> startGate(Session s, {bool front = true}) async {
    final next = Gate(s.id, db.courses[s.cid]!.title, front: front);
    checkEdit(s);
    final at = await requireCampus();
    await rpc('begin', {'sid': s.id, 'revision': me!.revision, 'at': ?at});
    // Clear all register data and navigation history before handing over the tablet.
    gate = next;
    db = Register();
    _cache = {};
    stack = [];
    page = Place('kiosk');
    toast('');
    unawaited(device.kiosk(true));
    render();
  }

  Future<void> leaveGate(String password) async {
    final id = gate!.id, response = await rpc('leave', {'password': password});
    gate = null;
    unawaited(device.kiosk(false));
    hydrate(response);
    go(db.sessions.containsKey(id) ? Place('session', id: id) : Place('home'), reset: true);
  }

  // ---------------------------------------------------------------- Navigation

  /// The screen to draw now.
  String get view {
    if (!unlocked) return 'login';
    if (me!.temp) return 'change';
    if (me!.isStudent && page.name == 'home') return 'own';
    if (me!.isAdmin && !me!.admin && !const ['camera', 'batches', 'teachers'].contains(page.name)) return 'admin';
    return gate != null ? 'kiosk' : page.name;
  }

  bool get showsTabs => unlocked && me!.isTeacher && _bottomTabs.contains(view);

  void render({bool preserve = false}) {
    closeSheet();
    serial++;
    fresh = !preserve;
    pageForm = null;
    shownEditable = false;
    if (!preserve) _scrollTo(0);
    touch();
  }

  void _scrollTo(double y) {
    void move() {
      if (scroll.hasClients) scroll.jumpTo(y.clamp(0, scroll.position.maxScrollExtent));
    }

    if (y == 0) move();
    WidgetsBinding.instance.addPostFrameCallback((_) => move());
  }

  void go(Place next, {bool reset = false}) {
    if (me != null && me!.admin && !const ['adminRecords', 'adminHistory', 'session'].contains(next.name)) return;
    if (page.name == 'camera') scanner.stop();
    if (reset) {
      stack = [];
    } else {
      stack.add(page.copy()..y = scroll.hasClients ? scroll.offset : 0);
    }
    page = next;
    render();
  }

  void goBack() {
    if (occupied) return;
    if (gate != null) {
      sheet != null ? resumeGate() : unlockGate();
      return;
    }
    if (sheet != null) return closeSheet();
    if (page.name == 'camera') scanner.stop();
    if (unlocked && stack.isNotEmpty) {
      page = stack.removeLast();
      render();
      _scrollTo(page.y);
    } else if (unlocked && me!.admin) {
      unawaited(backAdmin());
    } else if (unlocked && page.name != 'home') {
      go(Place('home'), reset: true);
    } else {
      unawaited(device.minimize());
    }
  }

  /// Set by the student mode screen.
  VoidCallback unlockGate = () {};

  void resumeGate() {
    closeSheet();
    unawaited(scanner.runGate());
  }

  // ---------------------------------------------------------------- Sheets, forms, messages

  void openSheet(Sheet next) {
    sheet = next;
    _picking = false;
    touch();
  }

  void closeSheet() {
    sheet = null;
    _picking = false;
    touch();
  }

  FormModel? get _form => pageForm ?? (sheet?.form.onSubmit == null ? null : sheet!.form);

  void fail(Object error) {
    final message = messageOf(error), form = _form;
    form != null ? form.fail(message) : toast(message);
  }

  void toast(String message) {
    _toastTimer?.cancel();
    toastText = message;
    _toastTimer = Timer(const Duration(milliseconds: 3100), () {
      toastText = '';
      touch();
    });
    if (message.isEmpty) _toastTimer!.cancel();
    touch();
  }

  /// Runs what a button does. Taps are ignored while other work is running, and
  /// student mode only allows its own controls.
  Future<void> act(FutureOr<void> Function() run, {bool inGate = false}) async {
    if (occupied || (gate != null && !inGate)) return;
    try {
      await run();
    } catch (e) {
      fail(e);
    }
  }

  Future<void> submit(FormModel form) async {
    if (occupied || form.onSubmit == null || !form.validate()) return;
    busy = true;
    form
      ..sending = true
      ..error = ''
      ..changed();
    touch();
    try {
      await form.onSubmit!(form.values);
    } catch (e) {
      fail(e);
    } finally {
      form
        ..sending = false
        ..changed();
      busy = false;
      touch();
    }
  }

  // ---------------------------------------------------------------- Files and printing

  Future<void> saveCsv(String name, Rows rows) => saveFile('FaceAttend-$name-${today()}.csv', 'text/csv', csv(rows));

  Future<void> saveFile(String name, String mime, String content) async {
    if (!backend.filesAllowed) return;
    try {
      if (await device.saveFile(name, mime, content)) toast('File saved');
    } on AppError catch (e) {
      toast(e.message);
    }
  }

  /// Gives the chosen file's text to [use] if the same sheet is still open.
  Future<void> pickFile(void Function(String text) use) async {
    if (!backend.filesAllowed) return;
    final target = sheet;
    _picking = true;
    try {
      final text = await device.openFile();
      if (text != null && identical(sheet, target)) use(text);
    } on AppError catch (e) {
      toast(e.message);
    } finally {
      _picking = false;
    }
  }

  Future<void> printTable(String name, String description, Rows rows) async {
    final html = printPage(db, name, description, rows);
    closeSheet();
    if (!backend.filesAllowed) return;
    try {
      await device.printHtml(html);
    } on AppError catch (e) {
      toast(e.message);
    }
  }
}
