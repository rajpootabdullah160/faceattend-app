import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/widgets.dart' hide Text;

import '../../app/app.dart';
import '../camera_view.dart';
import '../forms.dart';
import '../sheets.dart';
import '../widgets.dart';

/// Student mode. It knows nothing about the register: only the class label is on screen.
class KioskPage extends StatefulWidget {
  const KioskPage({super.key});
  @override
  State<KioskPage> createState() => _KioskPageState();
}

class _KioskPageState extends State<KioskPage> {
  late final App app;

  @override
  void initState() {
    super.initState();
    app = context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
    app.unlockGate = _unlock;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(app.scanner.runGate());
    });
  }

  void _unlock() {
    if (app.gate == null) return;
    final admin = app.me!.admin;
    app.scanner.pauseGate();
    app.dialog(admin ? 'Administrator unlock' : 'Teacher unlock', (_) => [
      const Info('Enter your password to review the full register. You can then finish the session.',
          icon: 'lock-keyhole'),
      Input.password(admin ? 'Administrator password' : 'Teacher password', 'password'),
      const Submit('Unlock register', icon: 'key-round'),
      Btn.text('Resume check-in', app.resumeGate, icon: 'scan-face', full: true, inGate: true),
    ], (f) => app.leaveGate(f['password']!));
  }

  @override
  Widget build(BuildContext context) => OnScan(app.scanner, _page);

  Widget _page(BuildContext context) {
    final scan = app.scanner, size = Screen.of(context), vh = context.vh, big = size.width >= 600 && size.height >= 720;
    if (app.gate == null) return const SizedBox();
    final lying = size.width > size.height && size.height <= 610;
    final side = big ? .19 : .13, edge = big ? .10 : .09;
    final height = lying ? 89 * vh : (54 * vh).clamp(210.0, 680.0);
    final stage = ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: Container(
        height: height,
        color: const Color(0xff10292c),
        child: LayoutBuilder(builder: (context, box) => Stack(children: [
          if (scan.showVideo)
            Positioned.fill(
                child: FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: scan.feed.preview())),
          Positioned(
            top: height * edge,
            bottom: height * edge,
            left: box.maxWidth * side,
            right: box.maxWidth * side,
            child: const CustomPaint(painter: DashedOval(Color(0xffd7fff0), shade: Color(0x55001712))),
          ),
          const Positioned(top: 16, left: 15, child: Pill('Student mode', icon: 'lock')),
        ])),
      ),
    );
    final name = Column(crossAxisAlignment: CrossAxisAlignment.start,
        children: [const Brand(), Small(app.gate!.label).pad(top: 4)]);
    final exit = Btn.small('Teacher', _unlock, icon: 'lock-keyhole', look: Look.secondary, inGate: true);
    final top = (lying
        ? Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8,
            runSpacing: 8, children: [name, exit])
        : Line(name, exit)).pad(top: 9, bottom: 9);
    final retry = scan.gateRetry
        ? Btn.small('Retry camera', scan.runGate, icon: 'refresh-cw', look: Look.secondary, inGate: true).centered
        : null;
    const foot = Small('One person at a time · No photos saved', align: TextAlign.center);
    final status = _Status(scan.gateTitle, scan.gateDetail, scan.gateKind, low: lying, big: big);
    if (lying) {
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: 95 * vh),
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(spacing: 16, children: [
            Expanded(flex: 12, child: stage),
            Expanded(
              flex: 10,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: 95 * vh - 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
                  // The page is a little taller than the camera. Five rows share that space.
                  for (final x in [top, status, ?retry, foot])
                    Padding(padding: EdgeInsets.symmetric(vertical: math.max(0, (6 * vh - 8) / 10)), child: x),
                ]),
              ),
            ),
          ]),
        ),
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: 95 * vh, maxWidth: 580),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [top, stage, status, ?retry, foot],
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(this.title, this.detail, this.kind, {required this.low, required this.big});
  final String title, detail, kind;
  final bool low, big;

  @override
  Widget build(BuildContext context) {
    final good = kind == 'success', warn = kind == 'warn';
    final tone = good
        ? const Tone(Color(0xff007664), Ink.white)
        : warn ? const Tone(Color(0xffffedda), Color(0xffa76113)) : Tone.teal;
    return Semantics(
      liveRegion: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.ease,
        constraints: BoxConstraints(minHeight: low ? 90 : 114),
        padding: EdgeInsets.all(low ? 12 : 17),
        decoration: BoxDecoration(
          color: good ? const Color(0xffdaf9e8) : Ink.white,
          border: Border.all(width: hair(1), color: good ? const Color(0xffaceacb) : Ink.line),
          borderRadius: BorderRadius.circular(19),
          boxShadow: cardShadow,
        ),
        child: Type(
          color: good ? const Color(0xff005748) : null,
          child: Row(spacing: context.narrow ? 9 : 12, children: [
            Tile(good ? 'check' : warn ? 'circle-alert' : 'scan-face', tone: tone, radius: 22),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              H2(title, size: big ? 26 : 20),
              P(detail, color: good ? const Color(0xff086450) : null).pad(top: 5),
            ])),
          ]),
        ),
      ),
    );
  }
}
