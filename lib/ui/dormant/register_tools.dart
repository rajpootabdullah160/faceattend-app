import 'dart:async';

import 'package:flutter/material.dart' show Material, MaterialType, Slider, SliderTheme, SliderThemeData;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Text;

import '../../app/app.dart';
import '../../domain/backup.dart';
import '../../domain/demo.dart';
import '../forms.dart';
import '../sheets.dart';
import '../widgets.dart';

/// Tools of the earlier Settings page. Version 6.3 replaces that page with Account, so its
/// source still holds these sheets but nothing opens them. The same is true here.
extension RegisterTools on App {
  void editProfile() {
    adminOnly();
    dialog('Edit teacher', (_) => [
      Input('Your name', 'name', value: db.prefs.name, required: true, maxLength: 80),
      Input('School or university', 'org', value: db.prefs.org, maxLength: 100),
      const Submit('Save changes', icon: 'check'),
    ], (f) async {
      if (f['name']!.trim().isEmpty) throw const AppError('Enter a teacher name.');
      db.prefs.json.addAll({'name': f['name']!.trim(), 'org': f['org']!.trim()});
      await save();
      render(preserve: true);
    });
  }

  void addSamples() {
    adminOnly();
    ask('Add sample classes?', 'Adds two fictional classes with sample records. You can remove them here later.',
        'Add samples', () async {
      seedDemo(db, at: campusNow(), by: db.prefs.name);
      await save();
      go(Place('home'), reset: true);
    });
  }

  Future<void> toggleScreenshots() async {
    db.prefs.json['secure'] = !db.prefs.secure;
    await save();
    await device.protect(db.prefs.secure);
    render(preserve: true);
  }

  void attendanceRules() {
    adminOnly();
    var threshold = db.prefs.threshold;
    dialog('Attendance rules', (f) => [
      Input('Low attendance threshold (%)', 'target', value: '${db.prefs.target}', kind: 'number', min: 1, max: 100,
          required: true),
      const Small('Only finished sessions contribute to attendance rates.'),
      Stacked(gap: 7, [
        Text('Minimum face similarity', style: css(size: 13, weight: 650)),
        B(threshold.toStringAsFixed(2)),
        Material(
          type: MaterialType.transparency,
          child: SizedBox(
            height: 30,
            child: SliderTheme(
              data: const SliderThemeData(activeTrackColor: Ink.teal, thumbColor: Ink.teal, trackHeight: 5),
              child: Slider(value: threshold, min: .70, max: .87, divisions: 17, onChanged: (v) {
                threshold = (v * 100).round() / 100;
                f.changed();
              }),
            ),
          ),
        ),
      ]),
      const Small('Student mode always uses at least 0.77. Higher scores are stricter. '
          'Verify the register before finishing.'),
      const Info('Automatic check-ins use the service clock. Match the tablet and server time zones. Reopen a finished '
          'session to rescan students. Teachers have 72 hours from first opening. '
          'Administrators can make changes at any time.', icon: 'clock-3'),
      const Submit('Save rules', icon: 'check'),
    ], (f) async {
      db.prefs.json.addAll({'target': num.parse(f['target']!), 'threshold': threshold});
      await save();
      render(preserve: true);
      toast('Rules saved');
    });
  }

  void privacy() => panel('Privacy & face matching', () => [
    Stacked([
      const Info('Use the camera only with permission from everyone in view. Follow your institution’s rules. '
          'Offer manual attendance without penalty.', icon: 'shield-check'),
      const H3('Where data goes'),
      P('${online ? 'This portal sends records, enrollment templates and check-in vectors to the configured campus '
                'server over HTTPS.' : 'Records stay on this device until you choose to export them.'} '
          'Your administrator can view and edit the register. The encrypted register includes names, IDs, courses, '
          'session marks, change logs and optional numerical face templates. The app saves no camera photos or video '
          'files. Templates are shared across this teacher’s classes. Delete a template from the student profile when '
          'permission ends.'),
      const H3('Supervise every session'),
      const P('Use good light and a clear front view. Matching compares a face to students in this session. It may '
          'reject a real student or suggest the wrong person. A photo or replay may fool the camera. A movement check '
          'is only a prompt. Verify identity in person before confirming.'),
      const H3('Keep a backup'),
      const P('Uninstalling or clearing app storage erases local records. Create a password-protected backup first. '
          'Backups exclude face templates and account passwords. Reports and CSV files are readable by anyone who has '
          'the file.'),
      Btn('Got it', closeSheet, full: true),
    ]),
  ]);

  void about() => panel('FaceAttend 4.3', () => [
    Stacked([
      const Brand().inline,
      const P('Campus edition · CSC303\nMobile Application Development'),
      const CardBox(child: Stacked([
        B('Syed Fazal e Abbas'),
        B('Muhammad Abdullah'),
      ])),
      const P('Based on the FaceAttend semester project. This edition uses Flutter, encrypted device storage and '
          'locally bundled face models.'),
      Btn.small('Open-source notices', licenses, icon: 'file-text', look: Look.secondary, full: true),
    ]),
  ]);

  Future<void> licenses() async {
    final text = await rootBundle.loadString('assets/NOTICES.txt');
    panel('Open-source notices', () => [Small(text)]);
  }

  void removeSamples() {
    adminOnly();
    ask('Remove sample classes?', 'All sessions and changes in the sample classes will be removed. Sample students used '
        'in other classes will be kept. Other classes will stay intact.', 'Remove samples', () async {
      db.sessions.removeWhere((_, s) => db.courses[s.cid]!.demo);
      db.courses.removeWhere((_, c) => c.demo);
      final used = {
        for (final c in db.courses.values) ...c.ids,
        for (final s in db.sessions.values) ...s.ids,
      };
      db.people.removeWhere((id, p) => p.demo && !used.contains(id));
      await save();
      go(Place('home'), reset: true);
      toast('Sample classes removed');
    }, risk: true);
  }

  void createBackup() => dialog('Create backup', (_) => [
    const Info('Includes students, timetables, sessions and correction logs. Face templates and account passwords are '
        'excluded. Save this password separately. It cannot be recovered.', icon: 'file-lock-2'),
    Input.password('Backup password', 'pass', fresh: true),
    Input.password('Repeat password', 'again', fresh: true),
    const Submit('Choose where to save', icon: 'file-down'),
  ], (f) async {
    if (f['pass'] != f['again']) throw const AppError('Passwords must match.');
    if (f['pass']!.trim().length < 10) throw const AppError('Use at least 10 characters.');
    final text = await writeBackup(device, db, f['pass']!);
    closeSheet();
    unawaited(saveFile('FaceAttend-${today()}.faceattend', 'application/octet-stream', text));
  });

  void restoreBackup() {
    adminOnly();
    var source = '';
    dialog('Restore backup', (f) => [
      const Info('This will replace your register and remove its face templates. Other teacher accounts stay unchanged. '
          'Make a backup first.', icon: 'triangle-alert', tone: Tone.amber),
      Btn('Choose backup file', () => pickFile((text) {
        source = text;
        f.changed();
      }), icon: 'file-up', look: Look.secondary, full: true),
      Small(source.isEmpty ? 'No file selected' : 'Selected · ${(source.length / 1024).ceil()} KB'),
      Input.password('Backup password', 'pass'),
      Input.password(me!.admin ? 'Administrator password' : 'Current teacher password', 'current'),
      const Submit('Review backup', icon: 'arrow-right'),
    ], (f) async {
      if (source.isEmpty) throw const AppError('Choose a backup first.');
      await rpc('verify', {'password': f['current']});
      final next = await readBackup(device, source, f['pass']!);
      next.prefs.json
        ..['name'] = me!.name
        ..['secure'] = db.prefs.secure;
      ask('Restore this register?', '${next.courses.length} classes · ${next.people.length} students · '
          '${next.sessions.length} sessions. You will need to enroll faces again.', 'Restore backup', () async {
        db = next;
        await save();
        go(Place('home'), reset: true);
        toast('Backup restored');
      }, risk: true);
    });
  }

  void clearRegister() {
    adminOnly();
    dialog('Clear your register?', (_) => [
      const Info('This permanently deletes your classes, students, attendance and face templates. '
          'Your account and exported files remain.', icon: 'triangle-alert', tone: Tone.red),
      Input.password(me!.admin ? 'Administrator password' : 'Teacher password', 'password'),
      Input('Type DELETE to confirm', 'confirm', hint: 'DELETE', required: true),
      const Submit('Clear my register', icon: 'trash-2', danger: true),
    ], (f) async {
      if (f['confirm'] != 'DELETE') throw const AppError('Type DELETE exactly to confirm.');
      await rpc('verify', {'password': f['password']});
      db = Register();
      db.prefs.json['name'] = me!.name;
      await save();
      lock();
    });
  }
}
