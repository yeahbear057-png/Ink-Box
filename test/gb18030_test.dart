import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/core/gb18030.dart';
import 'package:moxiap/services/text_extract.dart';

/// 《斗破苍穹》开头一小段，GBK/GB18030 编码。
const String _gbkSampleBase64 =
    'trfGxrLU8bcKCrXa0rvVwiDUycLktcTM7LLFCgqhsLa31q7BpqOsyP22zqOhobEK'
    'zfvXxbLi0enEp8qvsa7Jz8PmycHBwbXDyfXWwdPQ0Km0zNHbtcTO5bj2tPPX1qOs'
    'ydnE6sPmzt6x7cfpo6y0vb3H09DXxdK7xKjX1LOwoaM=';

/// 「第一章 夜行\n\n正文开始。」的 GBK 编码。
const String _gbkTailBase64 = 'tdrSu9XCINK50NAKCtX9zsS/qsq8oaM=';

const String _gbkSampleText = '斗破苍穹\n\n第一章 陨落的天才\n\n“斗之力，三段！”\n'
    '望着测验魔石碑上面闪亮得甚至有些刺眼的五个大字，少年面无表情，唇角有着一抹自嘲。';

void main() {
  test('GBK 字节流可解码成正确的中文', () {
    final bytes = base64Decode(_gbkSampleBase64);
    final result = Gb18030Decoder.decode(bytes);

    expect(result.text, _gbkSampleText);
    expect(result.invalid, 0);
  });

  test('导入 txt 时自动识别 GB18030 并转码', () {
    final bytes = base64Decode(_gbkSampleBase64);
    final extracted = TextExtractor.fromBytes(
      Uint8List.fromList(bytes),
      '斗破苍穹.txt',
    );

    expect(extracted.ok, isTrue);
    expect(extracted.encoding, 'GB18030');
    expect(extracted.transcoded, isTrue);
    expect(extracted.text, _gbkSampleText);
    expect(extracted.warning, isNull);
  });

  test('UTF-8 文件不会被误判成 GBK', () {
    final bytes = Uint8List.fromList(utf8.encode('长夜行\n\n第一章 夜行\n正文。' * 20));
    final extracted = TextExtractor.fromBytes(bytes, 'utf8.txt');

    expect(extracted.encoding, 'UTF-8');
    expect(extracted.transcoded, isFalse);
    expect(extracted.text, contains('长夜行'));
  });

  test('GB18030 四字节扩展字替换为 □，但后续正文照常解码', () {
    final tail = base64Decode(_gbkTailBase64);
    final bytes = Uint8List.fromList([
      0x95, 0x32, 0x82, 0x36, // 𠀀
      ...tail,
    ]);

    final decoded = Gb18030Decoder.decode(bytes);
    expect(decoded.invalid, 1);
    expect(decoded.text.startsWith('\uFFFD'), isTrue);
    expect(decoded.text, contains('第一章 夜行'));
    expect(decoded.text, contains('正文开始'));

    final extracted = TextExtractor.fromBytes(bytes, '生僻字.txt');
    expect(extracted.encoding, 'GB18030');
    expect(extracted.text, contains('第一章 夜行'));
    expect(extracted.warning, contains('扩展字符'));
  });

  test('损坏的 UTF-8 只有少量坏字节时仍按 UTF-8 处理', () {
    final good = utf8.encode('夜色很深，' * 200);
    final bytes = Uint8List.fromList([...good, 0xC3, 0x28, ...good]);
    final extracted = TextExtractor.fromBytes(bytes, 'broken.txt');

    expect(extracted.encoding, 'UTF-8');
    expect(extracted.text, contains('夜色很深'));
    expect(extracted.warning, isNotNull);
  });

  test('纯 ASCII 不受影响', () {
    final bytes =
        Uint8List.fromList(utf8.encode('Chapter 1\n\nIt was a dark night.'));
    final extracted = TextExtractor.fromBytes(bytes, 'en.txt');

    expect(extracted.encoding, 'UTF-8');
    expect(extracted.text, contains('dark night'));
  });
}
