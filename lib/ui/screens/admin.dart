import 'dart:async';

import 'package:flutter/widgets.dart' hide Text;

import '../../app/app.dart';
import '../bulk.dart';
import '../forms.dart';
import '../sheets.dart';
import '../widgets.dart';
import 'batches.dart';
import 'reports.dart';
import 'student.dart';

Input usernameField([String hint = 'Teacher username']) =>
    Input('Username', 'user', hint: hint, required: true, maxLength: 40);

class AdminHome extends StatefulWidget {
  const AdminHome({super.key});
  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> {
  String _students = '…';

  @override
  void initState() {
    super.initState();
    unawaited(_count());
  }

  /// Students in several registers count once.
  Future<void> _count() async {
    final app = context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
    String result;
    try {
      if (app.online) {
        result = '${await app.campusHeadcount()}';
      } else {
        final seen = <String>{};
        for (final a in app.accounts) {
          if (!mounted) return;
          final reg = Register.fromRows((await app.rpc('inspect', {'owner': a.user}))['rows'] as Json);
          for (final c in reg.courses.values.where((c) => !c.archived)) {
            seen.addAll(c.ids.map((id) => campusId(reg.people[id]!.roll)));
          }
        }
        result = '${seen.length}';
      }
    } catch (_) {
      result = '—';
    }
    if (mounted) setState(() => _students = result);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, accounts = app.accounts, n = accounts.where((a) => a.active).length, me = app.me!;
    int sum(int Function(Account) f) => accounts.fold(0, (a, t) => a + f(t));
    return Blocks([
      Bar([const Brand(), Btn.small('Sign out', app.lock, icon: 'log-out', look: Look.secondary)]),
      Header([
        Eyebrow('Administration · ${app.online ? 'Campus' : 'This device'}'),
        const H1('Teacher accounts'),
      ]),
      HeroBox([
        Line(
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const HeroEyebrow('Teaching staff'),
            HeroStat('$n active'),
            Small('${accounts.length} total · ${accounts.length - n} disabled'),
          ]),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0x0cffffff),
              border: Border.all(width: hair(1), color: const Color(0x44ffffff)),
              borderRadius: BorderRadius.circular(22),
            ),
            child: const Ico('users-round', size: 34, color: Color(0xffadfbdc)),
          ),
        ),
        Btn('Create teacher', app.newTeacher, icon: 'user-round-plus', look: Look.mint, full: true).pad(top: 14),
      ]),
      Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
            color: Ink.white, border: Border.all(width: hair(1), color: Ink.line), borderRadius: BorderRadius.circular(18)),
        child: Columns(gap: 0, [
          for (final (i, (value, label)) in [
            ('${sum((a) => a.classes)}', 'Classes'),
            (_students, 'Students'),
            ('${sum((a) => a.sessions)}', 'Sessions'),
          ].indexed)
            Container(
              decoration: i == 0 ? null : BoxDecoration(border: Border(left: edge(Ink.line))),
              child: Column(children: [B(value, size: 21), Small(label)]),
            ),
        ]),
      ).mtb,
      ListBox([
        if (app.online)
          ActionRow('Batches & courses', 'Choose a degree, assign a teacher or manage students', 'users-round',
              app.openBatches),
        ActionRow('Campus reports', 'Combined attendance and reports by class', 'chart-column', app.campusReports),
      ]).mt,
      section('Teachers', Btn.text('Refresh', app.reloadAdmin, icon: 'refresh-cw')),
      ..._teacherList(app, most: 5),
      section('Administration'),
      ListBox([
        ActionRow('Fall 2026 timetable', 'Add its teachers, courses and class times', 'calendar', app.timetableSheet),
        ActionRow('Student sign-ins', 'Let students see their own attendance', 'graduation-cap', app.studentSignIns),
        ActionRow('Campus area', app.area == null ? 'Attendance is allowed anywhere' : 'Within ${app.area!['radius']} m of the set point',
            'map-pin', app.areaSheet),
        ActionRow('Account activity', app.audit.isNotEmpty ? 'Access and register changes' : 'No changes yet', 'history',
            app.accountActivity, tone: Tone.blue),
        if (!app.online)
          ActionRow('Campus server',
              app.device.campus.isEmpty ? 'Optional · Connect other devices' : app.device.campus, 'landmark',
              app.serverSettings, tone: Tone.violet),
        ActionRow('Change password', 'Administrator · @${me.user}', 'key-round', app.changePasswordSheet),
      ]),
      P(app.online
          ? 'Online Campus · Sync across devices'
          : app.passwordStorage
          ? 'Offline · Password-protected storage'
          : 'Local accounts are available on this device.', align: TextAlign.center).mt,
    ]);
  }
}

/// Every teacher, for a home page that shows only the first few.
List<Widget> teachersPage(BuildContext context) => [
  Head('Teachers', end: Pill('${context.app.accounts.length}', tone: Tone.neutral)),
  ..._teacherList(context.app),
];

/// The search box with the teachers found. Above [most], the rest is behind View all.
List<Widget> _teacherList(App app, {int? most}) {
  final accounts = app.accounts, q = app.page.query.trim().toLowerCase();
  final list = accounts.where((t) => '${t.name} ${t.user}'.toLowerCase().contains(q)).toList();
  final more = most != null && list.length > most, some = list.where(app.canDelete).toList();
  return [
    if (accounts.isNotEmpty)
      SearchBox('Find by name or username', value: app.page.query, onChanged: (v) {
        app.page.query = v;
        app.touch();
      }),
    // Delete all must never cover teachers who are not on the page.
    if (!more)
      BulkButtons(some.length, verb: 'Delete', select: () => app.selectTeachers(some), all: () => app.confirmTeachers(some)),
    if (list.isNotEmpty)
      ListBox([
        for (final t in more ? list.take(most) : list)
          ActionRow.custom(t.name, '@${t.user}', () => app.manageTeacher(t.user), leading: Avatar(t.name),
              more: Small('${t.classes} classes · ${t.sessions} sessions', weight: 450).pad(top: 4), end: [
            if (!t.active)
              const Pill('Disabled', tone: Tone.red)
            else if (t.temp)
              const Pill('First login', tone: Tone.amber)
            else
              const Pill('Active'),
            const Chevron(16),
          ]),
      ]).mt
    else
      Empty('school', accounts.isNotEmpty ? 'No teachers found' : 'Add your first teacher',
          accounts.isNotEmpty
              ? 'Try a different name.'
              : 'Each teacher gets a private class list, student directory and reports.').mt,
    if (more)
      Btn('View all ${list.length} teachers', () => app.go(Place('teachers', query: app.page.query)),
          icon: 'users-round', look: Look.secondary, full: true).pad(top: 12),
  ];
}

extension AdminSheets on App {
  void newTeacher() => dialog('Create teacher', (_) => [
    Input('Full name', 'name', hint: 'e.g. Ayesha Malik', required: true, maxLength: 80),
    usernameField('e.g. ayesha.malik'),
    Input.password('Temporary password', 'password', fresh: true),
    Input.password('Confirm temporary password', 'again', fresh: true),
    const Info('Give these credentials to the teacher privately. They must change the password at first sign-in.',
        icon: 'lock-keyhole'),
    const Submit('Create portal', icon: 'user-round-plus'),
  ], (f) async {
    if (f['again'] != f['password']) throw const AppError('Passwords do not match.');
    final name = f['name']!.trim();
    showStaff(await rpc('create', {'name': name, 'user': f['user']!.trim(), 'password': f['password']}));
    toast('Portal created for $name');
  });

  /// On an earlier campus server, an emptied and disabled account has nothing left to delete.
  bool canDelete(Account t) => modern || t.active || t.classes + t.people + t.sessions > 0;

  void selectTeachers(List<Account> list) => choose('Select teachers', [
    for (final t in list) ('${t.name} · @${t.user} · ${t.classes} ${t.classes == 1 ? 'class' : 'classes'}', t),
  ], 'Delete selected', confirmTeachers);

  void confirmTeachers(List<Account> list) {
    int sum(int Function(Account) f) => list.fold(0, (n, t) => n + f(t));
    askDelete('Delete ${counted(list.length, 'teacher')}?', [
      P('${list.take(6).map((t) => t.name).join(', ')}${list.length > 6 ? ' and ${list.length - 6} more' : ''}. '
          '${sum((t) => t.classes)} classes, ${sum((t) => t.people)} students and ${sum((t) => t.sessions)} sessions '
          'will be permanently deleted. This cannot be undone.'),
      if (!modern)
        const Info('Online Campus cannot remove the accounts themselves. They stay in the list as Disabled.'),
      if (list.length > 5) const Info('Keep the app open until it finishes.'),
    ], 'Delete ${counted(list.length, 'teacher')}', () => deleteTeachers([for (final t in list) t.user]));
  }

  void manageTeacher(String user) {
    final t = teacher(user)!;
    panel('Teacher account', () => [
      CardBox(
        child: Row(spacing: 12, children: [
          Avatar(t.name),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [H3(t.name), Small('@${t.user}')])),
          Pill(t.active ? 'Active' : 'Disabled', tone: t.active ? Tone.teal : Tone.red),
        ]),
      ).mb,
      P((t.lastLogin ?? 0) != 0 ? 'Last sign-in · ${accessDate(t.lastLogin!)}' : 'Has not signed in yet').mb,
      Blocks([
        Btn('Open records', () => inspect(user), icon: 'clipboard-check', full: true),
        Small('${t.classes} classes · ${t.people} students · ${t.sessions} sessions. No editing time limit.').tiny,
      ]).mb,
      ListBox([
        ActionRow('Course assignments', 'View courses and manage rosters', 'book-open', () => manageCourses(user)),
        ActionRow('Reset password', 'Require a new password at sign-in', 'key-round', () => _resetPassword(user),
            tone: Tone.amber),
        ActionRow(t.active ? 'Disable access' : 'Enable access', 'Classes and reports will be preserved',
            t.active ? 'user-round-x' : 'user-round-check', () => _toggleTeacher(user), tone: t.active ? Tone.red : Tone.teal),
        if (canDelete(t))
          ActionRow('Delete teacher', !modern ? 'Erase all records and block sign-in' : 'Remove the account and all records',
              'trash-2', () => _deleteTeacher(user), tone: Tone.red),
      ]),
    ]);
  }

  Future<void> timetableSheet() async {
    final table = await readTimetable(Timetable.fall2026);
    dialog('${table.title} timetable', (_) => [
      P('Adds ${table.teachers.length} teachers and ${table.courses} courses from the Computer Science timetable. '
          'Usernames follow the teacher’s name, for example ${table.teachers.first['user']}.'),
      Input.password('Temporary password for new teachers', 'password', fresh: true),
      Input.password('Confirm temporary password', 'again', fresh: true),
      const Info('Every new teacher starts with this password and must change it at first sign-in.',
          icon: 'lock-keyhole'),
      const Info('Existing accounts, passwords, courses and sessions are kept. Student lists start empty. '
          'Keep the app open until it finishes. If it stops, run it again to continue.'),
      const Submit('Add timetable', icon: 'calendar'),
    ], (f) async {
      if (f['password'] != f['again']) throw const AppError('Passwords do not match.');
      final done = await addTimetable(table, f['password']!);
      toast('Timetable added');
      panel('${table.title} timetable', () => [
        P('${done.teachers} teachers and ${done.courses} courses added.'),
        if (done.reused.isNotEmpty) Info('Courses went into existing accounts: ${done.reused.join(', ')}.'),
        if (done.taken.isNotEmpty) Info('Skipped, because the username belongs to someone else: ${done.taken.join(', ')}.'),
        const Info('Next, add students to each course under Course assignments.'),
        section('Classes without a named teacher', Pill('${table.unassigned.length}')),
        const P('The timetable lists these as TA or leaves the teacher blank. Assign them yourself if needed.'),
        ListBox([
          for (final c in table.unassigned)
            ListItem([
              B(c['name']).pad(bottom: 3),
              Small('${c['section']} · ${[
                for (final x in (c['slots'] as List).cast<Json>()) '${longDays[x['day'] as int]} ${timeText(x['time'])}',
              ].join(' · ')}'),
            ]),
        ]).mt,
      ]);
    });
  }

  /// Attendance is only taken near this point when it is set.
  void areaSheet() {
    if (!modern) return toast('Update the Online Campus server to use a campus area.');
    dialog('Campus area', (f) => [
      const P('Teachers can start classes, scan faces and use student mode only inside this area. '
          'Administrators and corrections by hand are not limited.'),
      Btn('Use my present location', () async {
        final at = await device.locate();
        f
          ..set('lat', (at['lat'] as num).toStringAsFixed(6))
          ..set('lng', (at['lng'] as num).toStringAsFixed(6));
        toast('Accurate to about ${(at['acc'] as num).round()} m');
      }, icon: 'map-pin', look: Look.secondary, full: true),
      Columns([
        Input('Latitude', 'lat', value: '${area?['lat'] ?? ''}', required: true, maxLength: 12),
        Input('Longitude', 'lng', value: '${area?['lng'] ?? ''}', required: true, maxLength: 12),
      ]),
      Input('Radius in metres', 'radius', value: '${area?['radius'] ?? 200}', required: true, maxLength: 4),
      const Info('A phone can be made to report a false place, so this does not replace supervision.',
          icon: 'triangle-alert', tone: Tone.amber),
      const Submit('Save area', icon: 'save'),
      if (area != null) Btn.text('Allow attendance anywhere', () => saveArea(null), icon: 'trash-2', full: true),
    ], (f) async {
      final lat = double.tryParse(f['lat']!.trim()), lng = double.tryParse(f['lng']!.trim()), radius = int.tryParse(f['radius']!.trim());
      if (lat == null || lng == null || radius == null) throw const AppError('Enter numbers only.');
      await saveArea({'lat': lat, 'lng': lng, 'radius': radius});
    });
  }

  void _resetPassword(String user) => dialog('Reset teacher password', (_) => [
    Info('Changing the temporary password signs @$user out on their next request.'),
    Input.password('Temporary password', 'password', fresh: true),
    Input.password('Confirm password', 'again', fresh: true),
    const Submit('Reset password', icon: 'key-round'),
  ], (f) async {
    if (f['password'] != f['again']) throw const AppError('Passwords do not match.');
    showStaff(await rpc('reset', {'user': user, 'password': f['password']}));
    toast('Password reset');
  });

  void _deleteTeacher(String user) {
    final t = teacher(user)!;
    dialog('Delete teacher?', (_) => [
      P('${t.name} (@$user) · ${t.classes} classes, ${t.people} students and ${t.sessions} sessions will be '
          'permanently deleted. This cannot be undone.'),
      if (!modern)
        const Info('Online Campus cannot remove the account itself. It stays in the list as Disabled, and its username '
            'cannot be used again for someone else.'),
      const Info('To keep the records, use Disable access instead.'),
      Input('Type $user to confirm', 'confirm', hint: user, required: true, maxLength: 40),
      const Submit('Delete teacher', icon: 'trash-2', danger: true),
    ], (f) async {
      if (f['confirm']!.trim().toLowerCase() != user) throw AppError('Type $user exactly to confirm.');
      await deleteTeachers([user]);
    });
  }

  void _toggleTeacher(String user) {
    final t = teacher(user)!, verb = t.active ? 'Disable' : 'Enable';
    ask('$verb access?', '$verb sign-in for ${t.name} (@$user). Their records will be kept.', '$verb access', () async {
      showStaff(await rpc('status', {'user': user, 'active': !t.active}));
      toast('Teacher access updated');
    });
  }

  void accountActivity() => panel('Account activity', () => [
    if (audit.isEmpty)
      const P('No changes yet.')
    else
      ListBox([
        for (final k in audit)
          ListItem([B('${k['action']} · @${k['user']}').pad(bottom: 3), Small(accessDate(k['at'] as num))]),
      ]),
  ]);

  void serverSettings() => dialog('Campus server', (_) => [
    const Info('Set only an approved university server. Choosing Campus at sign-in sends credentials, class records '
        'and numerical face templates there. Local data stays separate.', icon: 'shield-alert', tone: Tone.amber),
    Input('HTTPS address', 'url', value: device.campus, hint: 'https://attendance.example.edu', kind: 'url', maxLength: 255),
    const Small('Use the server origin without a path. Leave blank to remove the connection. '
        'Sign out and select Campus to use it.'),
    Input.password('Administrator password', 'password'),
    const Submit('Save connection', icon: 'save'),
  ], (f) async {
    await rpc('verify', {'password': f['password']});
    await rpc('configure', {'url': f['url']!.trim()});
    render(preserve: true);
    toast('Connection settings saved');
  });
}
