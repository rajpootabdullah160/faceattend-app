  import 'package:flutter/material.dart';

import 'app/app.dart';
import 'services/device.dart';
import 'ui/shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final app = App(NativeDevice());
  runApp(FaceAttend(app));
  app.start();
}
