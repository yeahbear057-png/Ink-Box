import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/services/text_extract.dart';

const String sample = 'trfGxrLU8bcKCrXa0rvVwiDUycLktcTM7LLFCgqhsLa31q7BpqOsyP22zqOhobEKzfvXxbLi0enEp8qvsa7Jz8PmycHBwbXDyfXWwdPQ0Km0zNHbtcTO5bj2tPPX1qOsydnE6sPmzt6x7cfpo6y0vb3H09DXxdK7xKjX1LOwoaM=';

void main() {
  test('bench gb decode', () {
    final unit = base64Decode(sample);
    final b = BytesBuilder();
    while (b.length < 8500000) { b.add(unit); }
    final bytes = b.toBytes();
    // ignore: avoid_print
    print('bytes=${bytes.length}');
    final sw = Stopwatch()..start();
    final ext = TextExtractor.fromBytes(bytes, 'big.txt');
    sw.stop();
    // ignore: avoid_print
    print('decode ${sw.elapsedMilliseconds}ms encoding=${ext.encoding} chars=${ext.text.length}');
  }, timeout: const Timeout(Duration(minutes: 2)));
}
