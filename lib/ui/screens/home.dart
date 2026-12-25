import 'package:flutter/widgets.dart' hide Text;

import '../../app/app.dart';
import '../sheets.dart';
import '../widgets.dart';
import 'session.dart';

List<Widget> homePage(BuildContext context) {
  final app = context.app, db = app.db, now = today(), day = app.page.day ?? now;
  final sessions = db.sessionList.where((s) => s.date == now && s.closed).toList(), live = app.openSessions();
  final t = db.allMarks(sessions), items = db.scheduled(day), all = sessions.length, n = db.courseList().length;
  final over = db.alerts().length, hour = clockSource().hour;
  final hello = hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening';
  return [
    Bar([
      const Brand(),
      Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
        Circle('log-out', app.lock, 'Sign out'),
        Circle('bell', () => app.go(Place('alerts')), 'Attendance alerts', dot: over > 0),
        Press(
          onTap: () => app.go(Place('settings')),
          label: 'Settings',
          child: Avatar(db.prefs.name, size: Screen.of(context).width <= 360 ? 36 : null),
        ),
      ]),
    ]),
    Header([
      Eyebrow('${app.online ? 'Campus' : 'Teacher'} · ${longDay(now)}'),
      H1('$hello, ${firstWord(db.prefs.name)}').tiny,
    ]),
    HeroBox([
      Line(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const HeroEyebrow('Today’s register'),
          HeroStat('$all ${all == 1 ? 'session' : 'sessions'}'),
          Small(all > 0
              ? '${t.here} attended · ${t.absent} absent'
              : n > 0
              ? '$n active ${n == 1 ? 'class' : 'classes'} · ${live.length} open'
              : 'Awaiting course assignment'),
        ]),
        Ring(t.rate),
      ),
      if (live.isNotEmpty)
        Btn('Resume session', () => app.showSession(live[0].id), icon: 'play', look: Look.mint, full: true).pad(top: 14)
      else if (n > 0)
        Btn('Start a session', () => app.sessionForm(), icon: 'plus', look: Look.mint, full: true).pad(top: 14),
    ]),
    if (live.isNotEmpty) ...[
      section('In progress', Pill('${live.length}', tone: Tone.amber)),
      Stacked(gap: 8, [for (final s in live) LiveSession(s)]),
    ],
    section('This week', Btn.text('Timetable', () => app.go(Place('timetable')), icon: 'calendar-days')),
    _DayStrip(day),
    Stacked(gap: 8, [
      if (items.isEmpty)
        Empty(
          'calendar-days',
          day == now ? 'No classes scheduled today' : 'No classes on ${shortDay(day)}',
          n > 0 ? 'Start an extra session for an assigned course.' : 'Your administrator assigns courses and students.',
          action: n > 0 ? Btn.text('My classes', () => app.tab('classes'), icon: 'book-open') : null,
        ),
      for (final x in items) _ScheduleCard(x),
    ]).mt,
    if (over > 0)
      ListBox([
        ActionRow('Attendance alerts', '$over below the ${db.prefs.target}% target', 'bell-ring',
            () => app.go(Place('alerts')), tone: Tone.amber),
      ]).mt,
    section('Quick actions'),
    Columns([
      Btn('My classes', () => app.tab('classes'), icon: 'book-open', look: Look.secondary, full: true),
      Btn('Reports', () => app.tab('reports'), icon: 'chart-column', look: Look.secondary, full: true),
    ]),
  ];
}

class _DayStrip extends StatelessWidget {
  const _DayStrip(this.selected);
  final String selected;

  @override
  Widget build(BuildContext context) {
    final app = context.app, now = today(), first = monday(now);
    return Row(spacing: 5, children: [
      for (final d in [for (var i = 0; i < 7; i++) plusDay(first, i)])
        Expanded(
          child: Builder(builder: (context) {
            final active = d == selected, current = d == now && !active;
            final color = active ? Ink.white : current ? Ink.teal : Ink.text;
            return Press(
              onTap: () {
                app.page.day = d;
                app.render(preserve: true);
              },
              selected: active,
              child: Container(
                constraints: const BoxConstraints(minHeight: 61),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active ? Ink.teal : current ? const Color(0xffe1f5ef) : null,
                  border: Border.all(width: hair(1), color: current ? const Color(0xffaad6cc) : const Color(0x00000000)),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
                  Small(days[weekday(parseDay(d))], size: 11.5, weight: 600, color: active ? const Color(0xffd3f4e9) : null),
                  Text('${parseDay(d).day}', style: css(size: 16, weight: 650, color: color)),
                  Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle, color: app.db.scheduled(d).isEmpty ? const Color(0x00000000) : color),
                  ),
                ]),
              ),
            );
          }),
        ),
    ]);
  }
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard(this.due);
  final DueClass due;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final DueClass(course: c, :time, :day, session: s) = due;
    final now = day == today();
    return Press(
      onTap: () => s != null
          ? app.showSession(s.id)
          : now ? app.sessionForm(c.id, time) : app.showCourse(c.id),
      child: CardBox(
        padding: context.wide ? const EdgeInsets.all(19) : const EdgeInsets.symmetric(vertical: 14, horizontal: 15),
        radius: 17,
        child: Row(spacing: context.narrow ? 9 : 12, children: [
          Tile('book-open', tone: Tone.course(c.colour), width: 41, height: 43),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${timeText(time)}${c.room.isEmpty ? '' : ' · ${c.room}'}'.toUpperCase(),
                  style: css(size: 12, weight: 750, spacing: .55)),
              B(c.name, size: 16).pad(top: 6, bottom: 3),
              Small('${c.section.isEmpty ? '' : '${c.section} · '}${(s?.ids ?? c.ids).length} students'),
            ]),
          ),
          if (s != null)
            Pill(s.closed ? 'Done' : 'Resume', tone: s.closed ? Tone.teal : Tone.amber)
          else if (now)
            Builder(builder: const Btn.small('Start', null, look: Look.pale).face)
          else
            const Chevron(18, color: null),
        ]),
      ),
    );
  }
}

List<Widget> timetablePage(BuildContext context) {
  final app = context.app, now = today(), first = monday(now);
  return [
    const Head('Weekly timetable'),
    const Info('Tap a class to view its roster and its schedule. You can run extra sessions from Today.', icon: 'calendar-clock'),
    for (final d in [for (var i = 0; i < 7; i++) plusDay(first, i)]) ...[
      section(weekdayName(d), d == now ? const Pill('Today') : null),
      if (app.db.scheduled(d) case final list when list.isNotEmpty)
        ListBox([
          for (final x in list)
            ActionRow(x.course.title, '${timeText(x.time)}${x.course.room.isEmpty ? '' : ' · ${x.course.room}'}', 'clock-3',
                () => app.showCourse(x.course.id), tone: Tone.course(x.course.colour)),
        ])
      else
        const P('No classes'),
    ],
  ];
}
