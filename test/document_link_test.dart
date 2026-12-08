import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_reader/document_link.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const document = r'C:\笔记\教程.md';
  test('Local targets are resolved relative to the document and decoded once',
      () {
    for (final target in [
      '附件/中文 文件.txt',
      '附件/中文%20文件.txt',
      'file:///C:/笔记/附件/中文%20文件.txt',
      'file://localhost/C:/笔记/附件/中文%20文件.txt',
      r'C:\笔记\附件\中文 文件.txt'
    ]) {
      expect(resolveDocumentLink(target, document).toFilePath(windows: true),
          r'C:\笔记\附件\中文 文件.txt');
    }
    expect(
        resolveDocumentLink('../a%2520b.txt', document)
            .toFilePath(windows: true),
        r'C:\a%20b.txt');
    for (final target in [
      '#anchor',
      'file://server/share/a.txt',
      '//server/share',
      'custom:open',
      'file:///C:/a.txt:stream'
    ]) {
      expect(
          () => resolveDocumentLink(target, document), throwsFormatException);
    }
    expect(() => resolveDocumentLink('a.txt', null), throwsFormatException);
  }, skip: !Platform.isWindows);
  test('Only local files reach the Windows channel and native errors propagate',
      () async {
    const channel = MethodChannel('h2readmd/document_links');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final paths = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'open');
      paths.add(call.arguments);
      if (paths.length == 2) {
        throw PlatformException(code: 'missing', message: '找不到文件');
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final urls = <Uri>[];
    Future<bool> launch(Uri u) async {
      urls.add(u);
      return true;
    }

    await openDocumentLink('附件/a%20b.txt', document, launch);
    await openDocumentLink('https://example.com/a%20b?q=1', null, launch);
    await expectLater(openDocumentLink('missing.txt', document, launch),
        throwsA(isA<PlatformException>()));
    expect(paths, [r'C:\笔记\附件\a b.txt', r'C:\笔记\missing.txt']);
    expect(urls.single.toString(), 'https://example.com/a%20b?q=1');
  }, skip: !Platform.isWindows);
}
