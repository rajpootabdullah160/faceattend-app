import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart' show MaterialApp, TextSelectionThemeData, ThemeData;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Text;

import '../app/app.dart';
import 'forms.dart';
import 'dormant/class_tools.dart';
import 'screens/account.dart';
import 'screens/admin.dart';
import 'screens/batches.dart';
import 'screens/camera.dart';
import 'screens/classes.dart';
import 'screens/home.dart';
import 'screens/kiosk.dart';
import 'screens/reports.dart';
import 'screens/session.dart';
import 'screens/sign_in.dart';
import 'screens/student.dart';
import 'sheets.dart';
import 'widgets.dart';

/// Every page by name. A page is a list of blocks below each other.
final screens = <String, List<Widget> Function(BuildContext)>{
  'login': (_) => const [SignIn()],
  'change': (_) => const [FirstPassword()],
  'admin': (_) => const <Widget>[AdminHome()],
  'teachers': teachersPage,
  'adminRecords': adminRecordsPage,
  'adminHistory': adminHistoryPage,
  'batches': batchesPage,
  'home': homePage,
  'own': ownPage,
  'ownCourse': ownCoursePage,
  'timetable': timetablePage,
  'classes': classesPage,
  'course': coursePage,
  'student': studentPage,
  'directory': directoryPage,
  'session': sessionPage,
  'history': historyPage,
  'reports': reportsPage,
  'alerts': alertsPage,
  'settings': accountPage,
  'camera': (_) => const [CameraPage()],
  'kiosk': (_) => const [KioskPage()],
};

class FaceAttend extends StatelessWidget {
  const FaceAttend(this.app, {super.key});
  final App app;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'FaceAttend 6.3',
    debugShowCheckedModeBanner: false,
    color: Ink.teal,
    theme: ThemeData(
      fontFamily: 'DM',
      textSelectionTheme: const TextSelectionThemeData(
          cursorColor: Ink.text, selectionColor: Color(0x66007568), selectionHandleColor: Color(0xff007568)),
    ),
    home: AppScope(app: app, child: const Shell()),
  );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  FormModel _page = FormModel();
  int _serial = -1;

  @override
  Widget build(BuildContext context) {
    final app = context.app, media = MediaQuery.of(context);
    screenRatio = media.devicePixelRatio;
    app.reviewDraft = app.showDraftReview;
    if (_serial != app.serial) {
      _serial = app.serial;
      _page = FormModel();
    }
    final insets = EdgeInsets.fromLTRB(media.viewPadding.left, media.viewPadding.top, media.viewPadding.right,
        math.max(media.viewPadding.bottom, media.viewInsets.bottom));
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Ink.page,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Ink.white,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) app.goBack();
        },
        child: ColoredBox(
          color: Ink.page,
          child: Padding(
            padding: insets,
            child: MediaQuery(
              data: media.copyWith(padding: EdgeInsets.zero, viewPadding: EdgeInsets.zero, viewInsets: EdgeInsets.zero),
              child: LayoutBuilder(
                builder: (context, box) => Screen(
                  size: box.biggest,
                  child: DefaultTextStyle(
                    style: css(),
                    child: Builder(builder: (context) => CallbackShortcuts(
                      bindings: {const SingleActivator(LogicalKeyboardKey.escape): app.goBack},
                      child: ClipRect(
                        child: Stack(children: [
                          // Behind an open sheet the page is out of reach, for screen readers too.
                          Positioned.fill(child: ExcludeSemantics(
                            excluding: app.sheet != null,
                            child: Stack(children: [
                              Positioned.fill(child: _content(context, app)),
                              if (app.showsTabs) const Positioned(left: 0, right: 0, bottom: 0, child: _Region(_Tabs())),
                              if (app.view == 'session' && app.unlocked)
                                const Positioned(left: 0, right: 0, bottom: 0, child: _Region(SessionBar())),
                            ]),
                          )),
                          if (app.sheet != null) Positioned.fill(child: _SheetView(app.sheet!, key: app.sheet!.key)),
                          if (app.toastText.isNotEmpty) _Toast(app.toastText),
                        ]),
                      ),
                    )),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, App app) {
    if (app.serial == 0) return const SizedBox();
    final size = Screen.of(context), side = size.width >= 650 ? 27.0 : size.width <= 365 ? 13.0 : 18.0;
    return ScrollConfiguration(
      behavior: const _Quiet(),
      child: ExcludeFocus(
        excluding: app.sheet != null,
        child: SingleChildScrollView(
          controller: app.scroll,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: size.height),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 700),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(side, 0, side, app.showsTabs ? 94 : 32),
                  child: FormScope(
                    key: ValueKey(app.serial),
                    form: _page,
                    child: Arrive(
                      moving: app.fresh,
                      child: Builder(builder: (context) => Blocks([
                        ..._status(context),
                        ..._records(context),
                      ])),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _shown = const [];

  /// While a deletion is being saved its page stays as it was, until the app moves on.
  List<Widget> _records(BuildContext context) {
    final app = context.app;
    if (!app.unlocked || app.exists(app.page)) _shown = screens[app.view]!(context);
    return _shown;
  }

  /// Who is viewing and whether the campus has everything.
  List<Widget> _status(BuildContext context) {
    final app = context.app;
    if (!app.unlocked || app.inKiosk || app.me!.temp || app.me!.isStudent || app.view == 'camera') return const [];
    Widget strip(Tone tone, Widget start, Widget end) => Margin(top: 8, child: Container(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 12),
      decoration: BoxDecoration(color: tone.back, borderRadius: BorderRadius.circular(13)),
      child: Type(size: 12, line: 1.35, weight: 650, color: tone.text, child: Line(gap: 8, start, end)),
    ));
    final wait = app.syncWaiting, text = wait ? const Color(0xff8d5307) : const Color(0xff095a4a);
    return [
      if (app.me!.admin)
        strip(const Tone(Color(0xff123f43), Ink.white), Text('Administrator · @${app.me!.user}'),
            _StripButton('Admin home', 'arrow-left', 16, app.backAdmin)),
      if (app.online)
        strip(
          Tone(wait ? const Color(0xfffff1d8) : const Color(0xffe0f2ec), text),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(
                  shape: BoxShape.circle, color: wait ? const Color(0xffc4790c) : const Color(0xff0e896d)),
            ),
            Flexible(child: Text(app.syncLabel)),
          ]),
          _StripButton(app.syncAction, 'refresh-cw', 14, app.syncNow),
        ),
    ];
  }
}

class _StripButton extends StatelessWidget {
  const _StripButton(this.label, this.icon, this.size, this.onTap);
  final String label, icon;
  final double size;
  final Run onTap;

  @override
  Widget build(BuildContext context) => Press(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Type(
        weight: 700,
        line: 1.42,
        child: Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: [Ico(icon, size: size), Text(label)]),
      ),
    ),
  );
}

/// No glow, stretch or bar when scrolling.
/// Keeps a fixed bar apart from the page for screen readers.
class _Region extends StatelessWidget {
  const _Region(this.child);
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(container: true, explicitChildNodes: true, child: child);
}

class _Quiet extends ScrollBehavior {
  const _Quiet();
  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;
  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) => child;
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const ClampingScrollPhysics();
}

/// New pages and sheets fade in while rising a little.
class Arrive extends StatefulWidget {
  const Arrive({required this.moving, required this.child, this.milliseconds = 150, super.key});
  final bool moving;
  final int milliseconds;
  final Widget child;
  @override
  State<Arrive> createState() => _ArriveState();
}

class _ArriveState extends State<Arrive> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: Duration(milliseconds: widget.milliseconds));

  @override
  void initState() {
    super.initState();
    widget.moving ? unawaited(_run.forward()) : _run.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _run.value = 1;
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _run,
    child: widget.child,
    builder: (context, child) {
      final t = Curves.easeOut.transform(_run.value);
      return Transform.translate(offset: Offset(0, 4 * (1 - t)), child: Opacity(opacity: .2 + .8 * t, child: child));
    },
  );
}

class _Tabs extends StatelessWidget {
  const _Tabs();
  static const _items = [
    ('home', 'house', 'Today'),
    ('classes', 'book-open', 'Classes'),
    ('history', 'history', 'History'),
    ('reports', 'chart-column', 'Reports'),
  ];

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return Container(
      decoration: BoxDecoration(
        color: Ink.white,
        border: Border(top: edge(Ink.line)),
        boxShadow: [shadow(const Color(0x051a3439), -4, 20)],
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 7, 4, 8),
            child: Row(children: [
              for (final (name, icon, label) in _items)
                Expanded(
                  child: Press(
                    onTap: () => app.tab(name),
                    selected: app.page.name == name,
                    child: Column(spacing: 2, children: [
                      Container(
                        width: 50,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: app.page.name == name ? Ink.soft : null, borderRadius: BorderRadius.circular(16)),
                        child: Ico(icon, size: 21, color: app.page.name == name ? Ink.teal : Ink.muted),
                      ),
                      Text(label, style: css(size: 11.5, weight: app.page.name == name ? 750 : 600, //
                          color: app.page.name == name ? Ink.teal : Ink.muted)),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _SheetView extends StatefulWidget {
  const _SheetView(this.sheet, {super.key});
  final Sheet sheet;
  @override
  State<_SheetView> createState() => _SheetViewState();
}

class _SheetViewState extends State<_SheetView> {
  @override
  void initState() {
    super.initState();
    // Opening a sheet takes the keyboard away from the page below.
    WidgetsBinding.instance.addPostFrameCallback((_) => FocusManager.instance.primaryFocus?.unfocus());
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, wide = context.wide, side = wide ? 24.0 : context.narrow ? 14.0 : 18.0;
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: widget.sheet.title,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 2, sigmaY: 2),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: () {
            if (app.occupied) return;
            app.inKiosk ? app.resumeGate() : app.closeSheet();
          },
          child: Container(
            color: const Color(0x80041c24),
            alignment: wide ? Alignment.center : Alignment.bottomCenter,
            child: Arrive(
              moving: true,
              milliseconds: 180,
              child: GestureDetector(
                onTap: () {},
                excludeFromSemantics: true,
                child: Container(
                  width: double.infinity,
                  constraints: BoxConstraints(maxWidth: wide ? 540 : 700, maxHeight: 93 * context.vh),
                  decoration: BoxDecoration(
                    color: Ink.page,
                    borderRadius: wide ? BorderRadius.circular(24) : const BorderRadius.vertical(top: Radius.circular(26)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ScrollConfiguration(
                    behavior: const _Quiet(),
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(side, wide ? 18 : 9, side, wide ? 26 : 25),
                      child: FormScope(
                        form: widget.sheet.form,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: Container(
                                width: 38,
                                height: 4,
                                margin: const EdgeInsets.only(bottom: 12),
                                decoration: BoxDecoration(
                                    color: const Color(0xffd1dcde), borderRadius: BorderRadius.circular(5)),
                              ),
                            ),
                            Line(H2(widget.sheet.title, size: 21), Circle('x', () {
                              app.inKiosk ? app.resumeGate() : app.closeSheet();
                            }, 'Close', inGate: true)).pad(bottom: 17),
                            Builder(builder: (context) => widget.sheet.body(widget.sheet.form)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Toast extends StatelessWidget {
  const _Toast(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    bottom: 90,
    child: IgnorePointer(
      child: Center(
        child: Semantics(
          liveRegion: true,
          child: Container(
            constraints: BoxConstraints(maxWidth: 89 * context.vw),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 17),
            decoration: BoxDecoration(
              color: const Color(0xff122f34),
              borderRadius: BorderRadius.circular(14),
              boxShadow: [shadow(const Color(0x24123637), 7, 22)],
            ),
            child: Text(text, style: css(size: 14, weight: 600, color: Ink.white)),
          ),
        ),
      ),
    ),
  );
}
