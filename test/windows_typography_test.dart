import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_reader/document_find.dart';
import 'package:markdown_reader/preview_inline_code.dart';
import 'package:markdown_reader/windows_typography.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Bundle maps all four Chinese faces to distinct nonempty assets',
      () async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    final faces = manifest.singleWhere(
        (f) => f['family'] == windowsFallback.first)['fonts'] as List;
    expect(faces.map((f) => (f['weight'], f['style'] ?? 'normal')).toSet(),
        {(400, 'normal'), (700, 'normal'), (400, 'italic'), (700, 'italic')});
    for (final face in faces) {
      expect((await rootBundle.load(face['asset'])).lengthInBytes,
          greaterThan(1000000));
    }
  });
  test('Emoji runs preserve graphemes, presentation selectors and exact source',
      () {
    const sample =
        '🤣 😂 🥰 😭 🤔 👍 👍🏻 👍🏼 👍🏽 👍🏿 👨‍👩‍👧‍👦 👩‍⚕️ 🏳️‍🌈 🇨🇳 🇺🇸 🇯🇵 ©️ ™️ ♥️ 1️⃣';
    final text = '中文 $sample End 123 © ™ ♥ ©︎';
    final spans = windowsTextRuns(text)!;
    expect(spans.map((s) => s.text).join(), text);
    expect(
        spans
            .where((s) => s.style?.fontFamily == 'Segoe UI Emoji')
            .map((s) => s.text),
        sample.split(' '));
    expect(spans.last.style?.fontFamily, 'Segoe UI Symbol');
    for (final span
        in spans.where((s) => s.style?.fontFamily == 'Segoe UI Emoji')) {
      expect(span.style!.fontWeight, FontWeight.normal);
      expect(span.style!.fontStyle, FontStyle.normal);
    }
    expect(windowsTextRuns('编辑 abc 123 © ™ ♥'), isNull);
  });
  testWidgets(
      'Preview uses regular emoji within emphasized blocks and link labels',
      (t) async {
    const marks = [
      '🤣',
      '😂',
      '🥰',
      '😭',
      '🤔',
      '👍🏿',
      '👍🏻',
      '👩‍⚕️',
      '🏳️‍🌈'
    ];
    const source =
        '普通🤣 **粗😂** *斜🥰* ***粗斜😭***\n\n# 标题🤔\n\n> 引用👍🏿\n\n- 列表👍🏻\n\n| 表头 |\n| --- |\n| **👩‍⚕️** |\n\n[链接🏳️‍🌈](https://example.org/)';
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CustomScrollView(
      slivers: [
        SliverGptMarkdown(source,
            config: PreviewMarkdownConfig(
                availableWidth: 800,
                document: null,
                style: const TextStyle(
                    fontFamily: windowsFont,
                    fontFamilyFallback: windowsFallback)))
      ],
    ))));
    await t.pumpAndSettle();
    final seen = <String>{};
    for (final rich in t.widgetList<RichText>(find.byWidgetPredicate((w) => w is RichText))) {
      rich.text.visitChildren((span) {
        if (span is TextSpan &&
            marks.contains(span.text) &&
            span.style?.fontFamily == 'Segoe UI Emoji') {
          expect(span.style!.fontWeight, FontWeight.normal);
          expect(span.style!.fontStyle, FontStyle.normal);
          seen.add(span.text!);
        }
        return true;
      });
    }
    expect(seen, marks.toSet());
  }, skip: !Platform.isWindows);
  testWidgets(
      'Partial search and composing decorations keep a single emoji glyph and source offsets',
      (t) async {
    final c = FindEditingController();
    addTearDown(c.dispose);
    c.value = const TextEditingValue(
        text: '甲👩‍⚕️乙', composing: TextRange(start: 1, end: 3));
    c.find.update(c.text, '⚕', false);
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: TextField(controller: c))));
    final span = c.buildTextSpan(
        context: t.element(find.byType(TextField)), withComposing: true);
    expect(span.toPlainText(), c.text);
    final emoji = span.children!
        .whereType<TextSpan>()
        .singleWhere((s) => s.text == '👩‍⚕️');
    expect(emoji.style!.decoration, TextDecoration.underline);
    expect(emoji.style!.backgroundColor, isNotNull);
    expect(c.find.current!.textInside(c.text), '⚕');
    expect(c.value.composing, const TextRange(start: 1, end: 3));
  }, skip: !Platform.isWindows);
}
