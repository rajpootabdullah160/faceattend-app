import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../core/app_error.dart';

/// Everything the app needs from Android or iOS itself. Tests supply their own.
abstract class Device {
  /// Address of the Online Campus. Empty when the connection was removed.
  String get campus;
  String get release;

  /// 'Android' or 'iOS'.
  String get system;

  /// Locale patterns of the phone for date and time fields, e.g. MM/dd/yyyy.
  String get datePattern;
  String get timePattern;

  /// Whether class reminders are switched on for this phone.
  bool get reminding;

  Future<void> start();

  /// Replaces the weekly reminders; null switches them off. False when the person does not allow notifications.
  Future<bool> remind(List<Map<String, dynamic>>? items);

  /// Where the phone is: lat, lng and acc in metres.
  Future<Map<String, dynamic>> locate();

  /// Tells when the app leaves the screen and returns. It has expired after a minute away.
  void watch({required void Function() sleep, required void Function(bool expired) wake});
  Future<void> setCampus(String origin);

  // Encrypted storage and cryptography.
  Future<void> vaultPrepare(String user, String password);
  Future<String> vaultRead();
  Future<void> vaultWrite(String diff);
  Future<bool> vaultPasswordMode();
  Future<String> pbkdf2(String password, String salt, int rounds);
  Future<Uint8List> aesGcm(Uint8List key, Uint8List iv, Uint8List data, {required bool encrypt});
  Future<String?> outbox(String campus, String user, String op, String? value);

  // Window and system screens.
  Future<void> kiosk(bool active);
  Future<void> protect(bool on);
  Future<void> minimize();
  Future<bool> saveFile(String name, String mime, String content);
  Future<String?> openFile();
  Future<void> printHtml(String html);
  Future<int?> pickOne(List<String> labels, int selected);

  /// ISO day, an empty string when cleared, null when cancelled.
  Future<String?> pickDate(String value, {String? min, String? max});
  Future<String?> pickTime(String value);

  // Face networks.
  Future<void> loadModel(String name, {required bool compatible});
  Future<Map<String, Float32List>> runModel(String name, Uint8List images, List<int> shape);
}

class NativeDevice implements Device {
  static const _channel = MethodChannel('faceattend/device');

  @override
  String campus = '';
  @override
  String release = '';
  @override
  String system = 'Android';
  @override
  String datePattern = 'MM/dd/yyyy';
  @override
  String timePattern = 'hh:mm a';
  @override
  bool reminding = false;

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      if (e.code == 'failure') rethrow;
      throw AppError(e.message ?? 'Please try again.', e.code);
    }
  }

  @override
  Future<void> start() async {
    final info = (await _call<Map<Object?, Object?>>('start'))!;
    campus = info['campus']! as String;
    release = info['release']! as String;
    system = info['system'] as String? ?? 'Android';
    datePattern = info['datePattern']! as String;
    timePattern = info['timePattern']! as String;
    reminding = info['reminding'] == true;
  }

  @override
  Future<bool> remind(List<Map<String, dynamic>>? items) async =>
      reminding = (await _call<bool>('remind', {'items': items})) ?? false;
  @override
  Future<Map<String, dynamic>> locate() async =>
      (await _call<Map<Object?, Object?>>('locate'))!.cast<String, dynamic>();

  @override
  void watch({required void Function() sleep, required void Function(bool expired) wake}) =>
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'sleep') sleep();
        if (call.method == 'wake') wake(call.arguments as bool);
      });

  @override
  Future<void> setCampus(String origin) async {
    await _call<void>('setCampus', {'origin': origin});
    campus = origin;
  }

  @override
  Future<void> vaultPrepare(String user, String password) =>
      _call('vaultPrepare', {'user': user, 'password': password});
  @override
  Future<String> vaultRead() async => (await _call<String>('vaultRead'))!;
  @override
  Future<void> vaultWrite(String diff) => _call('vaultWrite', {'diff': diff});
  @override
  Future<bool> vaultPasswordMode() async => (await _call<bool>('vaultPasswordMode'))!;
  @override
  Future<String> pbkdf2(String password, String salt, int rounds) async =>
      (await _call<String>('pbkdf2', {'password': password, 'salt': salt, 'rounds': rounds}))!;
  @override
  Future<Uint8List> aesGcm(Uint8List key, Uint8List iv, Uint8List data, {required bool encrypt}) async =>
      (await _call<Uint8List>('aesGcm', {'key': key, 'iv': iv, 'data': data, 'encrypt': encrypt}))!;
  @override
  Future<String?> outbox(String campus, String user, String op, String? value) =>
      _call('outbox', {'campus': campus, 'user': user, 'op': op, 'value': value});

  @override
  Future<void> kiosk(bool active) => _call('kiosk', {'on': active});
  @override
  Future<void> protect(bool on) => _call('protect', {'on': on});
  @override
  Future<void> minimize() => _call('minimize');
  @override
  Future<bool> saveFile(String name, String mime, String content) async =>
      await _call<bool>('saveFile', {'name': name, 'mime': mime, 'content': content}) ?? false;
  @override
  Future<String?> openFile() => _call('openFile');
  @override
  Future<void> printHtml(String html) => _call('printHtml', {'html': html});
  @override
  Future<int?> pickOne(List<String> labels, int selected) =>
      _call('pickOne', {'labels': labels, 'selected': selected});
  @override
  Future<String?> pickDate(String value, {String? min, String? max}) =>
      _call('pickDate', {'value': value, 'min': min, 'max': max});
  @override
  Future<String?> pickTime(String value) => _call('pickTime', {'value': value});

  @override
  Future<void> loadModel(String name, {required bool compatible}) =>
      _call('loadModel', {'name': name, 'compatible': compatible});
  @override
  Future<Map<String, Float32List>> runModel(String name, Uint8List images, List<int> shape) async =>
      (await _call<Map<Object?, Object?>>('runModel', {'name': name, 'images': images, 'shape': shape}))!
          .cast<String, Float32List>();
}

