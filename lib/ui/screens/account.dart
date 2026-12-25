import 'package:flutter/widgets.dart' hide Text;

import '../../app/app.dart';
import '../sheets.dart';
import '../widgets.dart';

List<Widget> accountPage(BuildContext context) {
  final app = context.app, me = app.me!;
  return [
    const Head('Account'),
    Info('${me.name} · @${me.user}'),
    ListBox([
      if (!me.isAdmin)
        ActionRow('Class reminders', app.device.reminding ? 'On · 10 minutes before each class' : 'Off', 'bell',
            app.switchReminders),
      ActionRow('Change password', 'Update your sign-in password', 'key-round', app.changePasswordSheet),
      ActionRow('Sign out', 'Return to sign-in', 'log-out', app.lock),
    ]).mt,
  ];
}
