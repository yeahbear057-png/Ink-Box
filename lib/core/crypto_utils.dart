import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 本地密码哈希工具（加固定盐，避免明文存储）。
class CryptoUtils {
  static const String _salt = 'moxiap::v1::';

  static String hashPassword(String raw) =>
      sha256.convert(utf8.encode(_salt + raw)).toString();
}
