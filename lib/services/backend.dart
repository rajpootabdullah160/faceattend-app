import 'dart:convert';

import '../core/app_error.dart';
import '../domain/register.dart';
import 'campus.dart';
import 'device.dart';
import 'portal.dart';

class _VaultStore implements Store {
  _VaultStore(this.device);
  final Device device;
  @override
  Future<void> prepareLogin(String user, String password) => device.vaultPrepare(user, password);
  @override
  Future<Json> read() async => jsonDecode(await device.vaultRead()) as Json;
  @override
  Future<void> write(Map<String, String?> diff) => device.vaultWrite(jsonEncode(diff));
}

/// Routes requests to this device's register or to the campus server. Changes run one at a
/// time and in order. Campus reads between them run side by side. It alone holds the session token. Replies never contain it.
class Backend {
  Backend(this.device, {Portal? portal, this.exchange = Campus.exchange})
      : portal = portal ?? Portal(_VaultStore(device), device.pbkdf2);

  final Device device;
  final Portal portal;
  final Exchange exchange;

  bool _remote = false, _filesAllowed = false;
  String _token = '', _outboxUser = '';

  /// The last change, and everything asked so far.
  Future<void> _changed = Future.value(), _queue = Future.value();

  /// Exports and imports are only for a signed-in teacher or administrator.
  bool get filesAllowed => _filesAllowed;

  Future<Json> request(String op, Json args) {
    if (_remote && Campus.reads(op, args)) {
      final result = _changed.then((_) => _run(op, args));
      _queue = Future.wait([_queue, result]);
      return result;
    }
    final result = _queue.then((_) => _run(op, args));
    _queue = _changed = result.then((_) {});
    return result;
  }

  Future<Json> _run(String op, Json args) async {
    final draft = op.startsWith('draft') || op == 'localCopy';
    try {
      if (draft) return await _draft(op, args);
      if (op == 'configure') {
        if (_remote || !portal.canConfigure(_token)) throw const AppError('Denied');
        await device.setCampus(Campus.validate((args['url'] as String).trim()));
        return {'ok': true};
      }
      if (op == 'login') {
        _remote = args['campus'] == true;
        _token = _outboxUser = '';
        _filesAllowed = false;
      }
      final result = _remote
          ? await exchange(device.campus, _token, op, args)
          : await portal.request(_token, op, args);
      if (result['ok'] == true) {
        if (op == 'login') {
          _token = result['token'] as String;
          if (!_remote) result['passwordStorage'] = await device.vaultPasswordMode();
        }
        final user = result['me'] as Json?;
        if (user != null) {
          final teacher = user['role'] == 'teacher';
          _filesAllowed = (teacher || user['role'] == 'admin') && user['temp'] != true;
          _outboxUser = _remote && _filesAllowed && teacher && user['admin'] != true ? user['user'] as String : '';
        }
        if (op == 'begin') _filesAllowed = false;
      } else if (!_remote && (result['code'] == 'storage' || result['code'] == 'crypto')) {
        result['error'] = '${result['error']} · FaceAttend 4.0 · ${device.system} ${device.release}';
      }
      if (result['code'] == 'expired') _filesAllowed = false;
      return result..remove('token');
    } on Object {
      return {
        'ok': false,
        'code': draft ? 'storage' : op == 'configure' ? 'denied' : 'connection',
        'error': draft
            ? 'Could not open encrypted local storage. Reopen the app and check free space.'
            : op == 'configure'
            ? 'Use the campus HTTPS origin without a path.'
            : 'Server unreachable or reply interrupted. Reconnect to verify changes.',
      };
    } finally {
      if (op == 'logout') {
        _token = _outboxUser = '';
        _filesAllowed = _remote = false;
      }
    }
  }

  Future<Json> _draft(String op, Json args) async {
    if (!_remote || !_filesAllowed || _outboxUser.isEmpty || _token.isEmpty) throw const AppError('Denied');
    if (op != 'localCopy') {
      final value = await device.outbox(device.campus, _outboxUser, op, args['value'] as String?);
      return {'ok': true, 'value': ?value};
    }
    final local = await portal.request('', 'login', {...args, 'role': 'teacher'});
    if (local['ok'] != true) return local;
    try {
      if ((local['me'] as Json)['temp'] == true) {
        return {'ok': false, 'error': 'Sign in offline and set a personal password first.'};
      }
      return {'ok': true, 'rows': local['rows']};
    } finally {
      await portal.request(local['token'] as String, 'logout', {});
    }
  }
}
