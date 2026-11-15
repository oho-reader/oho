import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// Versioned portable envelope: magic/version, random salt, nonce, AES-GCM data.
/// Password derivation and authenticated encryption run off the UI isolate.
class BackupEncryption {
  static final _magic = Uint8List.fromList(utf8.encode('OHOENC\u0001'));
  static const _iterations = 600000;
  static bool isEncrypted(Uint8List bytes) =>
      bytes.length >= _magic.length &&
      List.generate(
        _magic.length,
        (i) => bytes[i] == _magic[i],
      ).every((v) => v);

  static Uint8List _random(int count) {
    final random = Random.secure();
    return Uint8List.fromList(List.generate(count, (_) => random.nextInt(256)));
  }

  static Uint8List _key(String password, Uint8List salt) {
    final kdf = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, _iterations, 32));
    return kdf.process(Uint8List.fromList(utf8.encode(password)));
  }

  static Future<Uint8List> encrypt(Uint8List bytes, String password) async {
    if (password.length < 8 || password.length > 1024) {
      throw const FormatException('备份密码需为 8 至 1024 个字符');
    }
    return Isolate.run(() {
      final salt = _random(16);
      final nonce = _random(12);
      final header = Uint8List.fromList([..._magic, ...salt, ...nonce]);
      final cipher = GCMBlockCipher(AESEngine())
        ..init(
          true,
          AEADParameters(
            KeyParameter(_key(password, salt)),
            128,
            nonce,
            header,
          ),
        );
      return Uint8List.fromList([...header, ...cipher.process(bytes)]);
    });
  }

  static Future<Uint8List> decrypt(Uint8List bytes, String password) =>
      Isolate.run(() {
        final headerLength = _magic.length + 28;
        if (!isEncrypted(bytes) ||
            bytes.length < headerLength + 16 ||
            password.length > 1024) {
          throw const FormatException('加密备份已损坏');
        }
        final header = Uint8List.sublistView(bytes, 0, headerLength);
        final salt = Uint8List.sublistView(
          bytes,
          _magic.length,
          _magic.length + 16,
        );
        final nonce = Uint8List.sublistView(
          bytes,
          _magic.length + 16,
          headerLength,
        );
        try {
          final cipher = GCMBlockCipher(AESEngine())
            ..init(
              false,
              AEADParameters(
                KeyParameter(_key(password, salt)),
                128,
                nonce,
                header,
              ),
            );
          return cipher.process(Uint8List.sublistView(bytes, headerLength));
        } catch (_) {
          throw const FormatException('密码错误或备份已损坏');
        }
      });
}
