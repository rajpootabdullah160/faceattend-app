import 'dart:convert';
import 'dart:typed_data';

import 'package:faceattend/core/app_error.dart';
import 'package:faceattend/services/device.dart';

/// Android replaced by memory. Records what was asked of it.
class FakeDevice implements Device {
  FakeDevice({this.campus = ''});

  @override
  String campus;
  @override
  String release = '15';
  @override
  String system = 'Android';
  @override
  String datePattern = 'MM/dd/yyyy';
  @override
  String timePattern = 'hh:mm a';

  final Map<String, dynamic> rows = {};
  final Map<String, String> drafts = {};
  final List<String> calls = [];
  final List<(String, String)> files = [];
  final List<String> prints = [];
  String? picked;
  Future<int?> Function(List<String> labels, int selected)? choose;
  late void Function() sleep;
  late void Function(bool expired) wake;

  @override
  bool reminding = false;
  List<Map<String, dynamic>> reminders = [];
  Map<String, dynamic>? place;

  @override
  Future<void> start() async {}
  @override
  Future<bool> remind(List<Map<String, dynamic>>? items) async {
    reminders = items ?? [];
    return reminding = items != null;
  }

  @override
  Future<Map<String, dynamic>> locate() async =>
      place ?? (throw const AppError('Turn on location in your phone’s settings, then try again.', 'place'));
  @override
  void watch({required void Function() sleep, required void Function(bool expired) wake}) {
    this.sleep = sleep;
    this.wake = wake;
  }

  @override
  Future<void> setCampus(String origin) async => campus = origin;
  @override
  Future<void> vaultPrepare(String user, String password) async {}
  @override
  Future<String> vaultRead() async => jsonEncode(rows);
  @override
  Future<void> vaultWrite(String diff) async => (jsonDecode(diff) as Map<String, dynamic>)
      .forEach((k, v) => v == null ? rows.remove(k) : rows[k] = v);
  @override
  Future<bool> vaultPasswordMode() async => false;

  /// Not a real hash. It is only stable and different per password and salt.
  @override
  Future<String> pbkdf2(String password, String salt, int rounds) async => fakeHash(password, salt);
  static String fakeHash(String password, String salt) => base64.encode(utf8.encode('$salt|$password'));

  @override
  Future<Uint8List> aesGcm(Uint8List key, Uint8List iv, Uint8List data, {required bool encrypt}) async {
    if (encrypt) return Uint8List.fromList([...key, ...data]);
    for (var i = 0; i < key.length; i++) {
      if (data[i] != key[i]) throw StateError('Wrong key');
    }
    return data.sublist(key.length);
  }

  @override
  Future<String?> outbox(String campus, String user, String op, String? value) async {
    final key = '$campus $user';
    if (op == 'draftWrite') drafts[key] = value!;
    if (op == 'draftClear') drafts.remove(key);
    return op == 'draftRead' ? drafts[key] : null;
  }

  @override
  Future<void> kiosk(bool active) async => calls.add('kiosk $active');
  @override
  Future<void> protect(bool on) async => calls.add('protect $on');
  @override
  Future<void> minimize() async => calls.add('minimize');
  @override
  Future<bool> saveFile(String name, String mime, String content) async {
    files.add((name, content));
    return true;
  }

  @override
  Future<String?> openFile() async => picked;
  @override
  Future<void> printHtml(String html) async => prints.add(html);
  @override
  Future<int?> pickOne(List<String> labels, int selected) async => choose?.call(labels, selected);
  @override
  Future<String?> pickDate(String value, {String? min, String? max}) async => picked;
  @override
  Future<String?> pickTime(String value) async => picked;
  @override
  Future<void> loadModel(String name, {required bool compatible}) async {}
  @override
  Future<Map<String, Float32List>> runModel(String name, Uint8List images, List<int> shape) async => {};
}
