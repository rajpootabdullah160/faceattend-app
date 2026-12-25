import 'package:flutter/widgets.dart' hide Text;

import '../../app/app.dart';
import '../../domain/outlook.dart';
import '../bulk.dart';
import '../forms.dart';
import '../sheets.dart';
import '../widgets.dart';
import 'classes.dart';

Tone riskTone(Risk r) => switch (r) {
  Risk.low => Tone.red,
  Risk.risk => Tone.amber,
  Risk.ok => Tone.teal,
  Risk.none => Tone.neutral,
};

/// The first page of a signed-in student.
List<Widget> ownPage(BuildContext context) {
  final app = context.app, me = app.me!, own = app.own, now = weekday(parseDay(today()));
  final active = [for (final c in own ?? const <OwnCourse>[]) if (c.active) c];
  final past = [for (final c in own ?? const <OwnCourse>[]) if (!c.active) c];
  final marks = Tally([for (final c in active) for (final s in c.sessions) s['v'] as String]);
  final care = active.where((c) => const [Risk.low, Risk.risk].contains(c.outlook.level)).length;
  final due = [
    for (final c in active)
      for (final x in c.slots)
        if (x.day == now) (x.time, c),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  Widget row(OwnCourse c) {
    final o = c.outlook;
    return ActionRow(c.name, '${c.teacher} · ${c.active ? o.advice : 'No longer on your list'}', 'book-open', () => app.go(Place('ownCourse', id: c.id)),
        tone: Tone.course(c.colour), end: [Pill(rateLabel(o.rate), tone: riskTone(o.level)), const Chevron(15)]);
  }

  return [
    Bar([
      const Brand(),
      Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
        Circle('log-out', app.lock, 'Sign out'),
        Press(onTap: () => app.go(Place('settings')), label: 'Settings', child: Avatar(me.name)),
      ]),
    ]),
    Header([Eyebrow('Student · ${me.user.toUpperCase()}'), H1(me.name)]),
    if (own == null && app.ownError.isEmpty)
      const P('Loading your courses…')
    else if (app.ownError.isNotEmpty)
      Empty('refresh-cw', 'Could not load your courses', app.ownError,
          action: Btn('Try again', app.loadOwn, icon: 'refresh-cw'))
    else ...[
      HeroBox([
        Line(
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const HeroEyebrow('Your attendance'),
            HeroStat('${marks.here} of ${marks.total}'),
            Small(care > 0 ? '${counted(care, 'course')} need${care == 1 ? 's' : ''} care' : 'classes attended'),
          ]),
          Ring(marks.rate),
        ),
      ]),
      if (due.isNotEmpty) ...[
        section('Today'),
        ListBox([
          for (final (time, c) in due)
            ActionRow(c.name, '${timeText(time)}${c.room.isEmpty ? '' : ' · ${c.room}'}', 'clock-3',
                () => app.go(Place('ownCourse', id: c.id)), tone: Tone.course(c.colour)),
        ]),
      ],
      section('Courses', Btn.text('Refresh', app.loadOwn, icon: 'refresh-cw')),
      if (active.isEmpty)
        const Empty('book-open', 'No courses yet', 'Your courses appear when your teacher’s class list has your registration number.')
      else
        ListBox([for (final c in active) row(c)]),
      if (past.isNotEmpty) ...[section('Earlier courses'), ListBox([for (final c in past) row(c)])],
      const Small('Only finished classes count. Ask your teacher if a mark is wrong.').mt,
    ],
  ];
}

List<Widget> ownCoursePage(BuildContext context) {
  final app = context.app, c = (app.own ?? const <OwnCourse>[]).where((c) => c.id == app.page.id).firstOrNull;
  if (c == null) return const [Head('Course')];
  final o = c.outlook, t = Tally([for (final s in c.sessions) s['v'] as String]);
  return [
    Head(c.name),
    P([c.section, c.teacher, c.room].where((x) => x.isNotEmpty).join(' · ')).mb,
    CardBox(child: Blocks(statGrid(t))),
    if (c.active)
      Info(o.advice, icon: o.level == Risk.ok ? 'circle-check' : 'info', tone: riskTone(o.level)).mt
    else
      const Info('You are no longer on this course. Your earlier marks are kept.').mt,
    if (c.active && c.slots.isNotEmpty) ...[
      section('Class times'),
      ListBox([for (final x in c.slots) ListItem.text('${longDays[x.day]} · ${timeText(x.time)}')]),
    ],
    section('Finished classes', Pill('${c.sessions.length}', tone: Tone.neutral)),
    if (c.sessions.isEmpty)
      const P('Marks appear when your teacher finishes a class.')
    else
      ListBox([
        for (final s in c.sessions)
          ListItem([
            Line(
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                B('${shortDay(s['date'])} · ${timeText(s['start'])}').pad(bottom: 3),
                if ('${s['topic']}'.isNotEmpty) Small(s['topic']),
              ]),
              statusPill(s['v']),
            ),
          ]),
      ]),
  ];
}

/// The administrator's controls for student sign-ins.
extension StudentLogins on App {
  void _tooOld() => panel('Campus server update needed', () => [
    const Info('The Online Campus still runs the earlier server. Install the new server from the campus folder first. '
        'Student sign-in works on This device already.', icon: 'landmark', tone: Tone.amber),
  ]);

  Future<void> studentSignIns() async {
    adminOnly();
    if (!modern) return _tooOld();
    final list = await studentAccounts();
    panel('Student sign-ins', () => [
      const P('A student signs in with the registration number and sees only their own attendance.'),
      Btn('Create sign-ins', _chooseClass, icon: 'user-round-plus', full: true).pad(top: 14),
      section('Accounts', Pill('${list.length}', tone: Tone.neutral)),
      if (list.isEmpty) const P('No student can sign in yet.') else ...[
        BulkButtons(list.length, verb: 'Delete', select: () => choose('Select sign-ins', [
          for (final x in list) ('${x['name']} · ${x['user']}', x),
        ], 'Delete selected', _confirmLogins), all: () => _confirmLogins(list)),
        for (final MapEntry(:key, :value) in byClass(list, (x) => classOf(x['user'])).entries) ...[
          section(key, Pill('${value.length}', tone: Tone.neutral)),
          ListBox([
            for (final x in value)
              ActionRow(x['name'], '@${x['user']}', 'user-round', () => _studentAccount(x), end: [
                Pill(x['active'] != true ? 'Disabled' : x['temp'] == true ? 'First login' : 'Active',
                    tone: x['active'] != true ? Tone.red : x['temp'] == true ? Tone.amber : Tone.teal),
                const Chevron(15),
              ]),
          ]),
        ],
      ],
    ]);
  }

  Future<void> _chooseClass() async {
    final classes = await studentsByClass();
    if (classes.isEmpty) throw const AppError('Add students to a class first.');
    dialog('Create sign-ins', (_) => [
      Select('Students of class', 'class', {for (final k in classes.keys) k: '$k · ${counted(classes[k]!.length, 'student')}'}),
      const Submit('Choose students', icon: 'arrow-right'),
    ], (f) => createSignIns(classes[f['class']]!));
  }

  /// Lets the administrator tick students. Those who can sign in already start unticked.
  Future<void> createSignIns(List<Json> students) async {
    if (!modern) return _tooOld();
    final known = {for (final x in await studentAccounts()) x['user']};
    bool has(int i) => known.contains(studentUser(students[i]['roll'] as String));
    dialog('Choose students', (f) => [
      SelectAll(f, [for (var i = 0; i < students.length; i++) 's$i'], on: (i) => !has(i)),
      CardBox(child: Stacked([
        for (final (i, x) in students.indexed)
          Tick('${x['name']} · ${x['roll']}${has(i) ? ' · has a sign-in' : ''}', 's$i', on: !has(i)),
      ])),
      const Info('Each student gets a new first password. Choosing someone who already has a sign-in replaces their password.',
          icon: 'key-round'),
      const Submit('Create sign-ins', icon: 'key-round'),
    ], (f) async {
      final some = [for (final (i, x) in students.indexed) if (f['s$i'] != null) x];
      if (some.isEmpty) throw const AppError('Select at least one.');
      final done = await studentLogins(some);
      panel('First passwords', () => [
        const Info('These passwords are shown only now. Save the list, give each student only their own line, then delete the file.',
            icon: 'shield-alert', tone: Tone.amber),
        Btn('Save list as CSV', () => saveCsv('student-passwords', [
          ['Registration number', 'Name', 'Username', 'First password'],
          for (final x in done) [x.roll, x.name, studentUser(x.roll), x.password],
        ]), icon: 'file-down', full: true).pad(top: 14),
        ListBox([
          for (final x in done) ListItem([B('${x.name} · ${studentUser(x.roll)}').pad(bottom: 3), Text(x.password)]),
        ]).mt,
      ]);
    });
  }

  void _studentAccount(Json x) => panel('Student sign-in', () => [
    H3(x['name']),
    P('@${x['user']}'),
    ListBox([
      ActionRow('New password', 'Replaces the present one', 'key-round',
          () => createSignIns([{'roll': '${x['user']}'.toUpperCase(), 'name': x['name']}]), tone: Tone.amber),
      ActionRow(x['active'] == true ? 'Disable access' : 'Enable access', 'Attendance stays in the registers',
          x['active'] == true ? 'user-round-x' : 'user-round-check', () async {
        await rpc('status', {'user': x['user'], 'active': x['active'] != true});
        await studentSignIns();
      }),
      ActionRow('Delete sign-in', 'Attendance stays in the registers', 'trash-2', () => _confirmLogins([x]), tone: Tone.red),
    ]).mt,
  ]);

  void _confirmLogins(List<Json> list) => askDelete('Delete ${counted(list.length, 'sign-in')}?', [
    P('${counted(list.length, 'student')} can no longer sign in. Their attendance stays in the registers.'),
  ], 'Delete ${counted(list.length, 'sign-in')}', () => deleteAccounts([for (final x in list) x['user'] as String]));
}
