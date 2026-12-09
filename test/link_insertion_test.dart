import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/plusparse/inline_parser.dart';
import 'package:gpt_markdown/plusparse/plusparse.dart';
import 'package:markdown_reader/document_link.dart';
import 'package:markdown_reader/link_destination.dart';
import 'package:markdown_reader/link_dialog.dart';
import 'package:markdown_reader/markdown_formatting.dart';

void main() {
  const doc = r'C:\笔记\正文.md';
  test(
      'Local links round-trip through the preview parser without double encoding',
      () {
    for (final path in [
      r'C:\笔记\同目录.txt',
      r'C:\笔记\子目录\中文 (1) 50%#%20.txt',
      r'C:\上级.txt',
      r'D:\其他文件.txt',
    ]) {
      for (final document in [doc, null]) {
        for (final relative in [true, false]) {
          final url = localLinkDestination(path, document, relative);
          expect(url.startsWith('file:///'),
              !relative || document == null || path.startsWith('D:'));
          expect(linkDestination(url, document, relative).address, url);
          final markup = markdownLink(r'文件[abc]\测试', url);
          final parsed = parseInline(markup, true).single as MdLink;
          expect(
              resolveDocumentLink(parsed.url, document)
                  .toFilePath(windows: true),
              path);
          final edit = MarkdownFormatting().linkTarget(TextEditingValue(
              text: markup,
              selection: const TextSelection.collapsed(offset: 2)));
          expect(edit.label, r'文件[abc]\测试');
          expect(edit.address, url);
        }
      }
    }
    expect(linkDestination('../abc #1.txt', doc, true).address,
        '../abc%20%231.txt');
    expect(linkDestination(r'C:\笔记\abc #1.txt', doc, true).address,
        'abc%20%231.txt');
    expect(
        () => linkDestination('custom:open', doc, true), throwsFormatException);
    expect(
        () => linkDestination('test.txt', null, true), throwsFormatException);
  }, skip: !Platform.isWindows);

  test('Complex selections and code are protected', () {
    for (final value in [
      ('a\nb', 0, 3),
      ('**bold**', 0, 4),
      ('[link](a)', 2, 4),
      ('![image](url)', 3, 3),
      ('~~~\nabc\n~~~', 5, 5),
      ('\x60abc\x60', 2, 2),
      ('[**a**](url)', 2, 2)
    ]) {
      expect(
          () => MarkdownFormatting().linkTarget(TextEditingValue(
              text: value.$1,
              selection:
                  TextSelection(baseOffset: value.$2, extentOffset: value.$3))),
          throwsA(isA<FormatUnavailable>()));
    }
  });

  testWidgets('Picker respects typed labels and the relative preference',
      (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: LinkDialog(
                target: (range: TextRange.empty, label: '', address: null),
                document: doc,
                pickFile: () async => r'C:\笔记\报告 (1).txt'))));
    Future<void> pick() async {
      await t.tap(find.byTooltip('选择本地文件'));
      await t.pumpAndSettle();
    }

    await pick();
    final fields = t.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields.first.controller!.text, '报告 (1).txt');
    expect(fields.last.controller!.text, contains('%20%281%29.txt'));
    await t.enterText(find.byType(TextField).first, '自定');
    await t.tap(find.byType(Checkbox));
    await t.pumpAndSettle();
    await pick();
    expect(fields.first.controller!.text, '自定');
    expect(fields.last.controller!.text, startsWith('file:///'));
  }, skip: !Platform.isWindows);
}
