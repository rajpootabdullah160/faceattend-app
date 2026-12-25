import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'fake_device.dart';

/// The same standard algorithms that Android provides, from Node.
class NodeCrypto extends FakeDevice {
  static Uint8List _node(String script, List<String> args) {
    final r = Process.runSync('node', ['-e', script, ...args]);
    if (r.exitCode != 0) throw StateError('Crypto failed');
    return base64.decode((r.stdout as String).trim());
  }

  @override
  Future<String> pbkdf2(String password, String salt, int rounds) async => base64.encode(_node(
      'const [p,s,n]=process.argv.slice(1);process.stdout.write(require("crypto").pbkdf2Sync(p,Buffer.from(s,"base64"),+n,32,"sha256").toString("base64"))',
      [password, salt, '$rounds']));

  @override
  Future<Uint8List> aesGcm(Uint8List key, Uint8List iv, Uint8List data, {required bool encrypt}) async {
    final file = File('${Directory.systemTemp.path}/faceattend-${DateTime.now().microsecondsSinceEpoch}')..writeAsBytesSync(data);
    try {
      return _node('''
const c=require("crypto"),[k,i,f,e]=process.argv.slice(1),b=x=>Buffer.from(x,"base64"),d=require("fs").readFileSync(f);let out;
if(e==="1"){const x=c.createCipheriv("aes-256-gcm",b(k),b(i));out=Buffer.concat([x.update(d),x.final(),x.getAuthTag()])}
else{const x=c.createDecipheriv("aes-256-gcm",b(k),b(i));x.setAuthTag(d.subarray(-16));out=Buffer.concat([x.update(d.subarray(0,-16)),x.final()])}
process.stdout.write(out.toString("base64"))''', [base64.encode(key), base64.encode(iv), file.path, encrypt ? '1' : '0']);
    } finally {
      file.deleteSync();
    }
  }
}
