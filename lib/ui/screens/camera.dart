import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart' hide Text;

import '../../app/app.dart';
import '../camera_view.dart';
import '../forms.dart';
import '../sheets.dart';
import '../widgets.dart';

class CameraPage extends StatefulWidget {
  const CameraPage({super.key});
  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> {
  late final App app;

  @override
  void initState() {
    super.initState();
    app = context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
    app.scanner.onDuplicate = (message) => app.panel('Enrollment blocked', () => [
      Info(message),
      const Info('Verify the registration number. No face was saved.'),
    ]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(app.scanner.startMedia());
    });
  }

  @override
  Widget build(BuildContext context) => OnScan(app.scanner, _page);

  Widget _page(BuildContext context) {
    final scan = app.scanner, job = scan.job;
    if (job == null) return const SizedBox();
    final db = app.db, person = job.enrolling ? Person(job.profile ?? db.people[job.pid]!.json) : null;
    return Blocks([
      Head(job.trial != null ? 'Accuracy trial' : job.enrolling ? 'Enroll face' : job.out ? 'Face check-out' : 'Face check-in'),
      Stacked([
        Line(
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            H3(person?.name ?? db.courses[db.sessions[job.sid]!.cid]!.name),
            Small(person?.roll ?? switch (job.mode) {
              'group' => 'Small group',
              'motion' => 'Head-turn prompt',
              _ => 'Single student',
            }),
          ]),
          Pill(app.online ? 'Campus' : 'On device', icon: 'smartphone'),
        ),
        _picture(context, scan, job),
        Container(
          constraints: const BoxConstraints(minHeight: 40),
          child: Semantics(
              liveRegion: true, child: Text(scan.hint, textAlign: TextAlign.center, style: css(size: 14))),
        ),
        if (scan.matches.isNotEmpty) ListBox([for (final m in scan.matches) _MatchRow(m)]),
        _controls(scan, job),
        Btn.text(job.enrolling ? 'Cancel enrollment' : 'Back to register', app.goBack, icon: 'arrow-left', full: true),
        const Small('Keep the camera steady. No photos are saved.', align: TextAlign.center),
      ]),
    ]);
  }

  Widget _picture(BuildContext context, Scanner scan, ScanJob job) {
    final still = scan.still, height = max(225.0, 43 * context.vh);
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Container(
        height: height,
        color: camBack,
        child: LayoutBuilder(builder: (context, box) {
          final ring = min(box.maxWidth * .82, 36 * context.vh);
          return Stack(children: [
            if (scan.showVideo && !scan.finished)
              Positioned.fill(child: FittedBox(fit: BoxFit.scaleDown, child: scan.feed.preview())),
            if (still != null)
              Positioned.fill(child: FittedBox(fit: BoxFit.scaleDown, child: StillView(still, scan.matches))),
            if (scan.showGuide && scan.orbitGuide)
              Center(
                child: scan.finished
                    ? Text('✓\nScan complete', textAlign: TextAlign.center,
                        style: css(size: 23, weight: 700, color: const Color(0xff8ffadb)))
                    : CustomPaint(size: Size.square(ring), painter: OrbitPainter(job.orbit)),
              )
            else if (scan.showGuide)
              Positioned(
                top: height * .12,
                bottom: height * .12,
                left: box.maxWidth * .18,
                right: box.maxWidth * .18,
                child: const CustomPaint(painter: DashedOval(Color(0xaac0ffe3), radius: .48)),
              ),
            Positioned(
              top: 14,
              left: 13,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                decoration: BoxDecoration(color: const Color(0xae061b20), borderRadius: BorderRadius.circular(20)),
                child: camText(scan.stage),
              ),
            ),
            if (scan.showSwitch)
              Positioned(
                right: 13,
                bottom: 14,
                child: Circle('switch-camera', scan.switchCamera, 'Switch camera', dark: true),
              ),
          ]);
        }),
      ),
    );
  }

  Widget _controls(Scanner scan, ScanJob job) => switch (scan.controls) {
    ScanControls.none => const SizedBox(),
    ScanControls.retry => Btn('Retry', scan.startMedia, icon: 'refresh-cw', full: true),
    ScanControls.retryCamera => Btn('Retry camera', scan.startMedia, icon: 'camera', full: true),
    ScanControls.scan => Stacked(gap: 0, [
      Btn('Scan now', scan.capture, icon: 'scan-face', full: true),
      if (job.first != null) Btn.text('Start over', scan.retake, full: true).pad(top: 14),
    ]),
    ScanControls.review => Stacked(gap: 8, [
      if (scan.canConfirm)
        Btn(job.out ? 'Confirm check-out' : 'Confirm check-in', scan.accept, icon: 'check', full: true),
      Btn('Scan again', scan.retake, icon: 'refresh-cw', look: Look.secondary, full: true),
    ]),
    ScanControls.orbitDone => Stacked(gap: 0, [
      Btn('Save face', scan.saveOrbit, icon: 'check', full: true),
      Btn.text('Scan again', scan.restartOrbit, full: true).pad(top: 14),
    ]),
    ScanControls.orbit => Stacked(gap: 0, [
      Container(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 17),
        decoration: BoxDecoration(color: const Color(0xffdef6ee), borderRadius: BorderRadius.circular(16)),
        child: Type(
          color: const Color(0xff00564d),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Flexible(child: B(job.orbit.prompt)),
            Text('${job.orbit.count * 10}%',
                style: css(size: 18, weight: 700, color: const Color(0xff00564d), tabular: true)),
          ]),
        ),
      ),
      Btn.text('Start over', scan.restartOrbit, full: true).pad(top: 14),
      if (scan.engine.compatible)
        const Small('Compatibility mode', align: TextAlign.center)
      else
        Btn.text('Compatibility mode', scan.compatibility, full: true),
    ]),
  };
}

class _MatchRow extends StatelessWidget {
  const _MatchRow(this.match);
  final Match match;

  @override
  Widget build(BuildContext context) {
    final m = match, scan = context.app.scanner, tone = m.open ? Tone.teal : Tone.amber;
    return MergeSemantics(
      child: Semantics(
        checked: m.open ? m.checked : null,
        label: m.open ? 'Confirm ${m.person!.name}' : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: m.open ? () => scan.toggle(m) : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Type(
              size: 13,
              weight: 650,
              child: Row(spacing: 10, children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: tone.back, borderRadius: BorderRadius.circular(9)),
                  child: Text('${m.index}', style: TextStyle(color: tone.text)),
                ),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  B(m.person?.name ?? 'Unknown'),
                  Small(m.detail),
                ])),
                if (m.open) CheckBox(m.checked, size: 22),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
