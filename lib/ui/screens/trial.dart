import '../../app/app.dart';
import '../../domain/trial.dart';
import '../forms.dart';
import '../sheets.dart';
import '../widgets.dart';

/// Measures how often recognition and the photo check are right. Nothing is marked.
extension TrialSheets on App {
  Future<void> trialSheet(String sid) async {
    await refreshFaces();
    final s = db.sessions[sid]!, ready = [for (final p in db.roster(db.courses[s.cid]!)) if (s.ids.contains(p.id) && enrolled(p)) p];
    if (ready.isEmpty) return toast('Enroll faces first.');
    dialog('Accuracy trial', (_) => [
      const P('Scan people whose identity you know. The app counts right and wrong answers. No attendance is marked and no picture is kept.'),
      Select('Who is really there', 'who', {for (final p in ready) p.id: '${p.name} · ${p.roll}', '': 'Someone who is not in this class'},
          value: ready[0].id),
      Select('What the camera sees', 'fake', const {'no': 'The person', 'yes': 'A photo or a screen of them'}, value: 'no'),
      Tick('This person agreed to take part.', 'consent', required: true),
      const Submit('Open camera', icon: 'camera'),
      if (trials.isNotEmpty)
        Btn('Results of ${trials.length} scans', trialResults, icon: 'chart-column', look: Look.secondary, full: true),
    ], (f) {
      if (f['consent'] == null) return;
      scanner.launch(ScanJob(mode: 'single', front: false, sid: sid,
          trial: (expected: f['who']!.isEmpty ? null : f['who'], fake: f['fake'] == 'yes')));
    });
  }

  void trialResults() {
    final t = db.prefs.threshold, now = TrialResult(trials, t), scored = trials.any((x) => x.score != null);
    ListItem line(String label, int part, int all) =>
        ListItem([Line(Text(label), B(all == 0 ? '–' : '$part of $all · ${rateLabel(pct(part, all))}'))]);
    panel('Trial results', () => [
      H3('${trials.length} scans'),
      ListBox([
        line('Student recognized', now.right, now.students),
        line('No name found', now.missed, now.students),
        line('Wrong name', now.wrong, now.students),
        line('Outsider got a name', now.let, now.strangers),
        line('Photo or screen caught', now.caught, now.fakes),
        line('Real person taken for a photo', now.doubted, now.people),
      ]).mt,
      if (scored) ...[
        section('Other match thresholds'),
        ListBox([
          for (final k in const [.70, .725, .75, .775, .80])
            if (TrialResult(trials, k) case final r)
              ListItem([
                B('$k${k == t ? ' · used now' : ''}').pad(bottom: 3),
                Small('Recognized ${r.right} of ${r.students} · Wrong name ${r.wrong} · Outsiders ${r.let} of ${r.strangers}'),
              ]),
        ]),
      ],
      const Info('Small trials say little: with no error in 30 scans, up to one in ten can still be wrong. '
          'Use at least 20 people, several scans each and different light.', icon: 'lightbulb').mt,
      const Info('Results are lost when you sign out. Save them first.', icon: 'triangle-alert', tone: Tone.amber).mt,
      Btn('Save as CSV', () => saveCsv('accuracy-trial', trialTable(trials, db)), icon: 'file-down', full: true).pad(top: 14),
      Btn.text('Clear results', () => ask('Clear trial results?', 'All ${trials.length} scans of this trial will be forgotten.',
          'Clear results', trials.clear, risk: true), icon: 'trash-2', full: true).pad(top: 14),
    ]);
  }
}
