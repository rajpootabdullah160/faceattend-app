import 'package:flutter/widgets.dart' hide Text;

import '../art.dart';
import '../forms.dart';
import '../sheets.dart';
import '../widgets.dart';

class SignIn extends StatefulWidget {
  const SignIn({super.key});
  @override
  State<SignIn> createState() => _SignInState();
}

class _SignInState extends State<SignIn> {
  @override
  void initState() {
    super.initState();
    final app = context.getInheritedWidgetOfExactType<AppScope>()!.notifier!, form = FormScope.read(context);
    if (app.device.campus.isEmpty) app.online = false;
    form.onSubmit = (f) => app.signIn(f['user']!, f['password']!);
    app.pageForm = form;
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, size = Screen.of(context), admin = app.chosen == 'admin', student = app.chosen == 'student', host = app.device.campus;
    final w = size.width, low = size.height <= 850, tiny = size.height <= 716, large = w >= 750 && size.height >= 740;
    final pad = w <= 370
        ? const EdgeInsets.fromLTRB(14, 18, 14, 18)
        : tiny ? const EdgeInsets.all(16) : large ? const EdgeInsets.fromLTRB(30, 28, 30, 22) : const EdgeInsets.fromLTRB(22, 23, 22, 20);
    final art = low
        ? const Size(150, 86)
        : w <= 360 ? const Size(128, 81) : large ? const Size(240, 135) : const Size(184, 107);
    const tint = Color(0xfffcfdfd);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 470, minHeight: 96 * context.vh),
        child: Padding(
          padding: low ? const EdgeInsets.only(top: 4, bottom: 12) : const EdgeInsets.symmetric(vertical: 21),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              height: low ? 147 : large ? 210 : 178,
              decoration: const BoxDecoration(
                gradient: CssGradient(120, Color(0xff073f40), Color(0xff086e60)),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(children: [
                Positioned(
                  right: large ? -15 : tiny || w <= 360 ? -11 : -12,
                  top: large ? 19 : w <= 360 ? 5 : tiny ? 6 : 13,
                  child: Transform.rotate(angle: .05236, child: WelcomeArt(width: art.width, height: art.height)),
                ),
                Padding(
                  padding: tiny
                      ? const EdgeInsets.symmetric(vertical: 14, horizontal: 20)
                      : EdgeInsets.all(large ? 28 : 22),
                  child: Brand(mark: Mark.flat(const Color(0xffabf0d6), const Color(0xff06433c)), color: Ink.white,
                      size: w <= 360 ? 19 : 21),
                ),
                Positioned(
                  left: large ? 29 : tiny ? 21 : 23,
                  bottom: low ? 15 : large ? 27 : 21,
                  child: Type(
                    color: Ink.white,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Eyebrow('Campus edition · 4.3', size: 10, spacing: 1.9, color: Color(0xff9be0cb)).pad(bottom: 4),
                      H1('Class attendance', size: large ? 32 : tiny ? 23 : 27),
                    ]),
                  ),
                ),
              ]),
            ),
            Container(
              padding: low ? pad.copyWith(top: 19) : pad,
              decoration: BoxDecoration(
                color: Ink.white,
                border: Border(
                    left: edge(Ink.line), right: edge(Ink.line), bottom: edge(Ink.line)),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
                boxShadow: [shadow(const Color(0x0a10332e), 14, 38)],
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FormBody(gap: low ? 13 : 16, [
                  Blocks([
                    const H2('Sign in', size: 24),
                    P(admin
                        ? 'Manage teachers and all class records.'
                        : student ? 'See your own attendance and class times.' : 'Open your classes, sessions and reports.').tiny,
                  ]),
                  Segments(const {'admin': 'Administrator', 'teacher': 'Teacher', 'student': 'Student'}, app.chosen, minHeight: 41, size: 13, (v) {
                    app.chosen = v;
                    app.render();
                  }),
                  if (host.isNotEmpty)
                    Select('Workspace', 'location', const {
                      'online': 'Online Campus · Sync across devices',
                      'offline': 'This device · Offline records',
                    }, value: app.online ? 'online' : 'offline', size: 14, weight: 600, color: Ink.teal, back: const Color(0xfff1faf7),
                        onChanged: (v) {
                      app.online = v == 'online';
                      FormScope.read(context).set('password', '');
                      app.touch();
                    }),
                  Input('Username', 'user', hint: admin ? 'Administrator username' : student ? 'e.g. sp24-bai-001' : 'Teacher username', required: true,
                      maxLength: 40, back: tint),
                  Input.password('Password', 'password', back: tint),
                  Submit(admin ? 'Sign in as administrator' : student ? 'Sign in as student' : 'Sign in as teacher', icon: 'log-in'),
                  // The line box around this row is taller than the row itself.
                  if (!app.online)
                    Container(height: 21.3, alignment: Alignment.topCenter, child: const IconText('hard-drive', 'This device · Works offline', fontSize: 11)),
                ]),
                Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.only(top: 13),
                  decoration: BoxDecoration(border: Border(top: edge(Ink.line))),
                  child: P(admin
                      ? 'Use the administrator password for the selected workspace.'
                      : student
                      ? 'Your username is your registration number. The administrator gives you the first password.'
                      : 'Your administrator provides your username and first password.', size: 12, align: TextAlign.center),
                ),
                Text('FaceAttend 4.3', textAlign: TextAlign.center,
                    style: css(size: 11, line: 1.45, spacing: .25, color: const Color(0xff61797b))).pad(top: 8),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class FirstPassword extends StatefulWidget {
  const FirstPassword({super.key});
  @override
  State<FirstPassword> createState() => _FirstPasswordState();
}

class _FirstPasswordState extends State<FirstPassword> {
  @override
  void initState() {
    super.initState();
    final app = context.getInheritedWidgetOfExactType<AppScope>()!.notifier!, form = FormScope.read(context);
    form.onSubmit = app.changePassword;
    app.pageForm = form;
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app, me = app.me!, low = Screen.of(context).height <= 850;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 470, minHeight: 96 * context.vh),
        child: Padding(
          padding: low ? const EdgeInsets.only(top: 4, bottom: 12) : const EdgeInsets.symmetric(vertical: 21),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Bar([const Brand(), Circle('log-out', app.lock, 'Sign out')]),
            CardBox(
              padding: const EdgeInsets.all(24),
              child: Stacked(gap: 16, [
                // A stack stretches its children, so the tile fills the width.
                const Tile('key-round', width: double.infinity, height: 44),
                Blocks([Eyebrow('${me.user} · First sign-in'), const H1('Set your password').tiny]),
                P('Choose a personal password of at least 10 characters. You’ll need it to sign in'
                    '${me.isTeacher ? ' and unlock student mode' : ''}.'),
                FormBody([...newPassword, const Submit('Save and continue', icon: 'arrow-right')]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
