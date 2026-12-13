import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:gpt_markdown/custom_widgets/unordered_ordered_list.dart';
import 'package:window_manager/window_manager.dart';
import 'package:markdown_reader/main.dart';
import 'package:markdown_reader/editor_controls.dart';
import 'package:markdown_reader/theme_preference.dart';
import 'package:markdown_reader/markdown_formatting.dart';
import 'package:markdown_reader/find_preview.dart';
import 'package:markdown_reader/document_find.dart';
import 'package:markdown_reader/document_history.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const windowChannel = MethodChannel('window_manager');
  final nativeTitles = <String>[];

  setUp(() {
    nativeTitles.clear();
    // Widget tests have no native window. Only startup/title calls are mocked.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, (call) async {
      switch (call.method) {
        case 'isMinimized':
          return false;
        case 'setTitle':
          nativeTitles.add((call.arguments as Map)['title'] as String);
          return null;
        case 'show':
        case 'focus':
          return null;
        default:
          throw StateError('Unexpected window method: ${call.method}');
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, null);
  });

  Future<void> startApp(WidgetTester tester, MarkdownApp app) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
  }

  Finder previewText(String text) => find.descendant(
        of: find.byType(SliverGptMarkdown),
        matching: find.textContaining(text, findRichText: true),
      );

  Future<void> ctrl(WidgetTester t, LogicalKeyboardKey key) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(key);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
  }



  Finder codeParagraph() => find.byWidgetPredicate((w) =>
      w is RichText && collectInlineCodeRuns(w.text).isNotEmpty);

  Rect glyphBounds(RenderParagraph p, int from, int to) =>
      p.getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: to))
          .map((b) => b.toRect().shift(p.localToGlobal(Offset.zero)))
          .reduce((a, b) => a.expandToInclude(b));

  Rect edgeGlyph(WidgetTester t, String text) {
    final matches = find.descendant(of: codeParagraph(), matching: find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains(text)));
    final p = t.renderObject<RenderParagraph>(matches.first);
    final i = p.text.toPlainText().indexOf(text);
    return glyphBounds(p, i, i + text.length);
  }

  testWidgets('Ordered body columns align at each nesting level and inline chip ranges match glyphs', (t) async {
    const source = '甲`code42`。`123`、中文\n\n8. eight\n9. nine\n10. ten\n    1. inner one\n    10. inner ten\n100. hundred';
    await startApp(t, const MarkdownApp(initialText: source));
    RenderParagraph paragraph(String label) => t.renderObject<RenderParagraph>(
      find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText(includePlaceholders: false).startsWith(label)).first);
    double x(String label) {
      final p = paragraph(label);
      return p.localToGlobal(p.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 1)).first.toRect().topLeft).dx;
    }
    for (final s in ['nine', 'ten', 'hundred']) {
      expect(x(s), closeTo(x('eight'), .1), reason: s);
    }
    expect(x('inner one'), greaterThan(x('eight')));
    expect(x('inner one'), closeTo(x('inner ten'), .1));
    final para = t.renderObject<RenderParagraph>(codeParagraph());
    final runs = collectInlineCodeRuns(para.text);
    expect(runs.length, 2);
    for (final (i, first, last) in [(0, 'c', '2'), (1, '1', '3')]) {
      final run = runs[i];
      final chip = glyphBounds(para, run.start, run.end);
      expect(edgeGlyph(t, first).left - chip.left, closeTo(4, .05));
      expect(chip.right - edgeGlyph(t, last).right, closeTo(4, .05));
      expect(chip.left, closeTo(glyphBounds(para, run.start - 1, run.start).right, .05));
      expect(chip.right, closeTo(glyphBounds(para, run.end, run.end + 1).left, .05));
      expect(run.style.padding!.horizontal, 0); // No second, paint-only inset.
    }
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, source);
  }, skip: !Platform.isWindows);

  testWidgets('Wrapped inline code keeps selectable text and locates its find result', (t) async {
    const body = 'alpha beta gamma delta epsilon zeta omega';
    const source = '前缀`$body`后缀';
    await startApp(t, const MarkdownApp(initialText: source));
    await t.binding.setSurfaceSize(const Size(396, 450));
    await t.pumpAndSettle();
    final rich = codeParagraph();
    final paragraph = t.renderObject<RenderParagraph>(rich);
    final run = collectInlineCodeRuns(paragraph.text).single;
    final bounds = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: run.start, extentOffset: run.end));
    expect(bounds.map((box) => box.top).toSet().length, greaterThan(1));
    final editor = t.widget<TextField>(find.byType(TextField));
    editor.focusNode!.requestFocus();
    final start = source.indexOf('omega');
    editor.controller!.selection = TextSelection(baseOffset: start, extentOffset: start + 5);
    await ctrl(t, LogicalKeyboardKey.keyF);
    expect(find.text('1/1'), findsOneWidget);
    final overlay = find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter is PreviewFindPainter);
    final highlight = (t.widget<CustomPaint>(overlay).foregroundPainter! as PreviewFindPainter).currentGlyphBox()!;
    expect(highlight.shift(t.getTopLeft(overlay)).contains(edgeGlyph(t, 'omega').center), isTrue);
  }, skip: !Platform.isWindows);
  testWidgets('Inline code at paragraph edges reserves room on both sides across soft wraps', (t) async {
    await startApp(t, const MarkdownApp());
    await t.tap(find.byTooltip('预览'));
    await t.pumpAndSettle();
    final editor = t.widget<TextField>(find.byType(TextField, skipOffstage: false)).controller!;
    for (final payload in ['甲乙 alpha beta gamma omega', 'abcdefghijklmnopqrstuvwxyz', '行内代码末尾']) {
      await t.binding.setSurfaceSize(const Size(1000, 550));
      editor.text = '`$payload`';
      await t.pumpAndSettle();
      final first = payload.characters.first;
      final last = payload.characters.last;
      final wide = t.renderObject<RenderParagraph>(codeParagraph());
      final range = collectInlineCodeRuns(wide.text).single;
      final full = glyphBounds(wide, range.start, range.end);
      final viewportInset = 1000 - wide.constraints.maxWidth;
      for (final width in [full.width + 1, full.width - 2, 131.0, 95.0]) {
        await t.binding.setSurfaceSize(Size(width + viewportInset, 550));
        await t.pumpAndSettle();
        final p = t.renderObject<RenderParagraph>(codeParagraph());
        final bounds = t.getRect(codeParagraph());
        final head = edgeGlyph(t, first);
        final tail = edgeGlyph(t, last);
        final current = collectInlineCodeRuns(p.text).single;
        final headBox = glyphBounds(p, current.start, current.start + 1);
        final tailBox = glyphBounds(p, current.end - 1, current.end);
        expect(head.left - headBox.left, closeTo(4, .1));
        expect(tailBox.right - tail.right, closeTo(4, .1),reason: '$payload width=$width max=${p.constraints.maxWidth} run=${current.start}..${current.end}');
        expect(tailBox.contains(tail.center), isTrue);
        expect(tailBox.right, lessThanOrEqualTo(bounds.right + .1));
        if (width < full.width - .5) {
          expect(tail.center.dy, greaterThan(head.center.dy));
        }
      }
    }
  }, skip: !Platform.isWindows);

  testWidgets('A word fitting the next line does not leave its first or last letter behind', (t) async {
    const source = '普通文字 `hello`';
    await startApp(t, const MarkdownApp(initialText: source));
    await t.tap(find.byTooltip('预览'));
    await t.pumpAndSettle();
    final p = t.renderObject<RenderParagraph>(codeParagraph());
    final inset = 1200 - p.constraints.maxWidth;
    final range = collectInlineCodeRuns(p.text).single;
    final chip = glyphBounds(p, range.start, range.end);
    final prefix = glyphBounds(p, 0, range.start);
    for (final remaining in [chip.width - 5, chip.width * .6, chip.width * .3]) {
      await t.binding.setSurfaceSize(Size(inset + prefix.width + remaining, 550));
      await t.pumpAndSettle();
      expect(edgeGlyph(t, 'h').center.dy, closeTo(edgeGlyph(t, 'o').center.dy, 1));
    }
  }, skip: !Platform.isWindows);

  testWidgets('Find resolves the first and last code grapheme and the next punctuation', (t) async {
    const source = '甲`👩‍💻code尾`，普通';
    await startApp(t, const MarkdownApp(initialText: source));
    final field = t.widget<TextField>(find.byType(TextField));
    field.focusNode!.requestFocus();
    await ctrl(t, LogicalKeyboardKey.keyF);
    for (final needle in ['👩‍💻', '尾', '，']) {
      await t.enterText(find.widgetWithText(TextField, '查找内容'), needle);
      await t.pumpAndSettle();
      expect(find.text('1/1'), findsOneWidget);
      final overlay = find.byWidgetPredicate((w) =>
          w is CustomPaint && w.foregroundPainter is PreviewFindPainter);
      final hit = (t.widget<CustomPaint>(overlay).foregroundPainter! as PreviewFindPainter)
          .currentGlyphBox()!.shift(t.getTopLeft(overlay));
      final p = t.renderObject<RenderParagraph>(codeParagraph());
      final pos = p.text.toPlainText().indexOf(needle);
      final actual = pos < 0 ? edgeGlyph(t, needle) : glyphBounds(p, pos, pos + needle.length);
      expect(hit.left, closeTo(actual.left, .1));
      expect(hit.right, closeTo(actual.right, .1));
      expect(hit.contains(actual.center), isTrue);
    }
  }, skip: !Platform.isWindows);

  testWidgets('Padded inline code remains clickable as a link label', (t) async {
    const source = '[`file`](attachment.txt)';
    const channel = MethodChannel('h2readmd/document_links');
    final calls = <MethodCall>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await startApp(t, const MarkdownApp(initialText: source, initialPath: r'C:\notes\a.md'));
    await t.tapAt(edgeGlyph(t, 'file').center);
    await t.pumpAndSettle();
    expect(calls.single.arguments, r'C:\notes\attachment.txt');
  }, skip: !Platform.isWindows);

  testWidgets('Preview copy omits layout edges from adjacent code and punctuation', (t) async {
    const source = '`甲`，x`123`。`末`';
    await startApp(t, const MarkdownApp(initialText: source));
    await t.tap(find.byTooltip('预览'));
    await t.pumpAndSettle();
    String? copied;
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final region = t.state<SelectableRegionState>(find.byType(SelectableRegion));
    region.selectAll();
    region.contextMenuButtonItems.firstWhere((item) => item.type == ContextMenuButtonType.copy).onPressed!();
    await t.pump();
    expect(copied, '甲，x123。末');
    expect(t.widget<TextField>(find.byType(TextField, skipOffstage: false)).controller!.text, source);
  }, skip: !Platform.isWindows);

  testWidgets('Image failure preserves surrounding preview copy and search', (t) async {
    const source = '前文![图](missing.jpg)后文';
    await startApp(t, const MarkdownApp(initialText: source));
    await t.tap(find.byTooltip('预览'));
    await t.pumpAndSettle();
    expect(find.byTooltip('图片无法加载'), findsOneWidget);
    String? copied;
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final region = t.state<SelectableRegionState>(find.byType(SelectableRegion));
    region.selectAll();
    region.contextMenuButtonItems.firstWhere((item) => item.type == ContextMenuButtonType.copy).onPressed!();
    await t.pump();
    expect(copied, '前文后文');
    await ctrl(t, LogicalKeyboardKey.keyF);
    await t.enterText(find.widgetWithText(TextField, '查找内容'), '后文');
    await t.pumpAndSettle();
    expect(find.text('1/1'), findsOneWidget);
    final painter = t.widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.foregroundPainter).whereType<PreviewFindPainter>().single;
    expect(painter.currentGlyphBox(), isNotNull);
    expect(t.takeException(), isNull);
  }, skip: !Platform.isWindows);

  testWidgets('Touching bold uses a single reversible edit and retains the source selection', (t) async {
    await startApp(t, const MarkdownApp(initialText: '这是**加粗文字**'));
    final field = t.widget<TextField>(find.byType(TextField));
    field.focusNode!.requestFocus();
    final c = field.controller!;
    c.selection = const TextSelection(baseOffset: 2, extentOffset: 1);
    final before = c.value;
    await ctrl(t, LogicalKeyboardKey.keyB);
    final after = c.value;
    expect(after.text, '这**是加粗文字**');
    expect(after.selection.textInside(after.text), '是');
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(c.value, before);
    await ctrl(t, LogicalKeyboardKey.keyY);
    expect(c.value, after);
  }, skip: !Platform.isWindows);
  testWidgets('Section commands retain focus, undo as one step and respect IME and preview', (t) async {
    await startApp(t, const MarkdownApp(initialText: 'first\nsecond'));
    final field = t.widget<TextField>(find.byType(TextField));
    final c = field.controller!;
    field.focusNode!.requestFocus();
    c.selection = const TextSelection(baseOffset: 8, extentOffset: 2);
    final original = c.value;
    await t.pumpAndSettle();
    final code = find.byKey(const ValueKey(BlockFormat.codeBlock));
    await t.tap(code);
    await t.pumpAndSettle();
    final wrapped = c.value;
    expect(wrapped.text, '```\nfirst\nsecond\n```');
    expect(find.text('代码块已按选区涉及的完整行处理。'), findsOneWidget);
    expect(t.widget<IconButton>(code).isSelected, isTrue);
    expect(field.focusNode!.hasFocus, isTrue);
    await ctrl(t,LogicalKeyboardKey.keyZ);
    expect(c.value,original);
    await ctrl(t,LogicalKeyboardKey.keyY);
    expect(c.value,wrapped);
    await ctrl(t,LogicalKeyboardKey.keyZ);
    c.value = original.copyWith(composing: const TextRange(start: 1,end: 3));
    await t.pumpAndSettle();
    expect(t.widget<IconButton>(code).onPressed,isNotNull);
    await t.tap(code);
    await t.pump();
    expect(c.text, original.text);
    expect(c.value.composing, const TextRange(start: 1,end: 3));
    c.value = original;
    await t.binding.setSurfaceSize(const Size(720,650));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('区块格式'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey(BlockFormat.codeBlock)), findsOneWidget);
    final rule = find.byKey(const ValueKey(BlockFormat.rule));
    expect(t.widget<IconButton>(rule).onPressed, isNull);
    expect(find.byTooltip('分隔线'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    c.selection = TextSelection.collapsed(offset: c.text.length);
    final atEnd = c.value;
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('区块格式'));
    await t.pumpAndSettle();
    await t.ensureVisible(rule);
    await t.pumpAndSettle();
    await t.tapAt(t.getCenter(rule));
    await t.pumpAndSettle();
    expect(c.text,'first\nsecond\n\n---');
    await ctrl(t,LogicalKeyboardKey.keyZ);
    expect(c.value,atEnd);
    await t.binding.setSurfaceSize(const Size(1200,800));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('预览'));
    await t.pumpAndSettle();
    expect(t.widget<IconButton>(code).onPressed,isNull);
    expect(t.widget<IconButton>(find.byKey(const ValueKey(BlockFormat.rule))).onPressed,isNull);
  }, skip: !Platform.isWindows);

  testWidgets('Block toolbar tracks mixed headings and applies one undoable task assignment', (t) async {
    await startApp(t, const MarkdownApp(initialText: '# 甲\n## 乙'));
    final field = t.widget<TextField>(find.byType(TextField));
    final c = field.controller!;
    field.focusNode!.requestFocus();
    c.selection = const TextSelection.collapsed(offset: 3);
    await t.pumpAndSettle();
    final heading = find.byTooltip('段落样式');
    final width = t.getSize(heading).width;
    expect(width, 78);
    final arrow = find.descendant(of: heading, matching: find.byWidgetPredicate((w)=>w is EditorIcon && w.symbol == EditorSymbol.down));
    final arrowPosition = t.getCenter(arrow);
    expect(find.text('标题1'), findsOneWidget);
    c.selection = TextSelection(baseOffset:c.text.length,extentOffset:0);
    await t.pump();
    expect(find.text('标题1'), findsNothing);
    expect(t.getCenter(arrow), arrowPosition);
    expect(t.getSize(heading).width,width);
    await t.tap(heading);
    await t.pumpAndSettle();
    await t.tapAt(t.getCenter(find.text('标题3')));
    await t.pumpAndSettle();
    expect(c.text,'### 甲\n### 乙');
    expect(t.getCenter(arrow), arrowPosition);
    expect(c.selection.baseOffset,greaterThan(c.selection.extentOffset));
    expect(field.focusNode!.hasFocus,isTrue);
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(c.text,'# 甲\n## 乙');
    await ctrl(t, LogicalKeyboardKey.keyY);
    expect(c.text,'### 甲\n### 乙');

    c.value = const TextEditingValue(text:'- [X] 甲\n- 乙',
        selection: TextSelection(baseOffset:0,extentOffset:11));
    await t.pumpAndSettle();
    final task = find.byKey(const ValueKey(BlockFormat.task));
    expect(find.text('正文'), findsOneWidget);
    expect(t.getCenter(arrow), arrowPosition);
    expect(t.widget<Semantics>(task).properties.selected,isFalse);
    await t.tap(find.byTooltip('任务状态'));
    await t.pumpAndSettle();
    await t.tapAt(t.getCenter(find.text('设为已完成')));
    await t.pumpAndSettle();
    expect(c.text,'- [X] 甲\n- [x] 乙');
    expect(t.widget<Semantics>(task).properties.selected,isTrue);
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(c.text,'- [X] 甲\n- 乙');
    await t.tap(find.byTooltip('预览'));
    await t.pumpAndSettle();
    expect(t.widget<Semantics>(task).properties.enabled,isFalse);
    expect(t.takeException(),isNull);
  }, skip: !Platform.isWindows);

  testWidgets('Quote split button and folded commands preserve the editor target', (t) async {
    await startApp(t, const MarkdownApp(initialText: '甲\n> 乙'));
    final field = t.widget<TextField>(find.byType(TextField));
    final c = field.controller!;
    field.focusNode!.requestFocus();
    c.selection = TextSelection(baseOffset: c.text.length, extentOffset: 0);
    await t.pumpAndSettle();
    final add = find.byTooltip('增加一级引用');
    final button = find.byKey(const ValueKey(BlockFormat.quote));
    expect(t.widget<Semantics>(button).properties.selected, isFalse);
    await t.tap(add);
    await t.pumpAndSettle();
    expect(c.text, '> 甲\n> > 乙');
    expect(t.widget<Semantics>(button).properties.selected, isTrue);
    await t.tap(add);
    await t.pumpAndSettle();
    expect(c.text, '> > 甲\n> > > 乙');
    Future<void> quoteAction(String label) async {
      await t.tap(find.byTooltip('引用选项'));
      await t.pumpAndSettle();
      await t.tapAt(t.getCenter(find.text(label)));
      await t.pumpAndSettle();
    }
    await quoteAction('减少一级引用');
    expect(c.text, '> 甲\n> > 乙');
    await quoteAction('取消全部引用');
    expect(c.text, '甲\n乙');
    expect(field.focusNode!.hasFocus, isTrue);
    expect(c.selection.baseOffset, greaterThan(c.selection.extentOffset));
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(c.text, '> 甲\n> > 乙');
    await ctrl(t, LogicalKeyboardKey.keyY);
    expect(c.text, '甲\n乙');
    expect(t.widget<EditorSplitButton>(find.byWidgetPredicate(
        (w) => w is EditorSplitButton && w.actionKey == const ValueKey(BlockFormat.quote))).menuEnabled, isFalse);
    // Restore the quote before testing the folded decrease action.
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(c.text, '> 甲\n> > 乙');
    await t.binding.setSurfaceSize(const Size(600, 250));
    await t.pumpAndSettle();
    expect(find.byTooltip('任务状态'), findsNothing);
    await t.tap(find.byTooltip('段落格式'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('引用选项'));
    await t.pumpAndSettle();
    expect(find.text('取消全部引用'), findsOneWidget);
    await t.tap(find.text('减少一级引用'));
    await t.pumpAndSettle();
    expect(find.byTooltip('引用选项'), findsNothing);
    expect(c.text, '甲\n> 乙');
    await t.tap(find.byTooltip('段落格式'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey(BlockFormat.quote)));
    await t.pumpAndSettle();
    expect(c.text, '> 甲\n> > 乙');
    expect(t.takeException(), isNull);
  }, skip: !Platform.isWindows);

  testWidgets('Unavailable shortcuts and buttons agree inside fences and empty pairs', (t) async {
    await startApp(t, const MarkdownApp(initialText: '~~~\nabc\n~~~'));
    final field = t.widget<TextField>(find.byType(TextField));
    final doc = field.controller!;
    field.focusNode!.requestFocus();
    doc.selection = const TextSelection.collapsed(offset: 5);
    await t.pumpAndSettle();
    final before = doc.value;
    IconButton button(FormatCommand f) => t.widget<IconButton>(find.byKey(f is InlineFormat ? ValueKey(f) : ValueKey(f as BlockFormat)));
    for (final cmd in <FormatCommand>[...InlineFormat.values, BlockFormat.bullet, BlockFormat.ordered, BlockFormat.rule]) {
      expect(button(cmd).onPressed, isNull, reason: '$cmd');
    }
    expect(button(BlockFormat.codeBlock).isSelected, isTrue);
    for (final tip in ['加粗 (Ctrl+B)', '斜体 (Ctrl+I)', '删除线', '行内代码',
      '段落样式', '无序列表', '有序列表', '任务列表', '任务状态', '增加一级引用',
      '引用选项', '代码块', '分隔线', '插入超链接 (Ctrl+K)', '插入图片', '插入表格']) {
      expect(find.byTooltip(tip), findsOneWidget, reason: tip);
    }
    const channel = MethodChannel('h2readmd/desktop_input');
    final messenger = t.binding.defaultBinaryMessenger;
    var finishes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'finishComposition') finishes++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> notify(String method) =>
        messenger.handlePlatformMessage(channel.name,
            const StandardMethodCodec().encodeMethodCall(MethodCall(method, 6)), null);
    await notify('imeStarted');
    for (final key in [LogicalKeyboardKey.keyB, LogicalKeyboardKey.keyI, LogicalKeyboardKey.keyK]) {
      await ctrl(t, key);
      expect(doc.value, before);
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    }
    expect(finishes, 0);
    await notify('imeEnded');
    await t.tap(find.byKey(const ValueKey(BlockFormat.codeBlock)));
    await t.pumpAndSettle();
    expect(doc.text, 'abc');
    await ctrl(t, LogicalKeyboardKey.keyI);
    expect(doc.text, 'a**bc');
    expect(button(InlineFormat.italic).isSelected, isTrue);
    expect(button(BlockFormat.codeBlock).onPressed, isNull);
    expect(button(BlockFormat.rule).onPressed, isNull);
    await ctrl(t, LogicalKeyboardKey.keyI);
    expect(doc.text, 'abc');
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(doc.text, 'a**bc');
    await ctrl(t, LogicalKeyboardKey.keyY);
    expect(doc.text, 'abc');
  }, skip: !Platform.isWindows);

  testWidgets('Inline commands share state, preserve reverse selection and undo separately', (t) async {
    await startApp(t, const MarkdownApp(initialText: '前 中文 后'));
    final field = t.widget<TextField>(find.byType(TextField));
    final c = field.controller!;
    field.focusNode!.requestFocus();
    c.selection = const TextSelection(baseOffset: 4, extentOffset: 2);
    await t.pump();
    final preview = t.widget<SliverGptMarkdown>(find.byType(SliverGptMarkdown));
    c.selection = const TextSelection(baseOffset: 3, extentOffset: 2);
    await t.pump();
    expect(t.widget<SliverGptMarkdown>(find.byType(SliverGptMarkdown)), same(preview));
    c.selection = const TextSelection(baseOffset: 4, extentOffset: 2);
    await ctrl(t, LogicalKeyboardKey.keyB);
    expect(c.text, '前 **中文** 后');
    expect(c.selection.baseOffset, greaterThan(c.selection.extentOffset));
    final bold = find.byKey(const ValueKey(InlineFormat.bold));
    expect(t.widget<IconButton>(bold).isSelected, isTrue);
    await ctrl(t, LogicalKeyboardKey.keyI);
    expect(c.text, '前 ***中文*** 后');
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(c.text, '前 **中文** 后');
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(c.text, '前 中文 后');
    expect(c.selection, const TextSelection(baseOffset: 4, extentOffset: 2));
    await ctrl(t, LogicalKeyboardKey.keyY);
    expect(c.text, '前 **中文** 后');
    await t.tap(bold);
    await t.pumpAndSettle();
    expect(c.text, '前 中文 后');
    expect(field.focusNode!.hasFocus, isTrue);
    c.value = const TextEditingValue(text: '前 拼 后', selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 2, end: 3));
    await t.pump();
    final composing = c.value;
    expect(t.widget<IconButton>(bold).onPressed, isNotNull);
    await ctrl(t, LogicalKeyboardKey.keyB);
    expect(c.value, composing);
    expect(t.takeException(), isNull);
  }, skip: !Platform.isWindows);

  for (final commit in [true, false]) {
    testWidgets('Formatting waits for native IME end (commit=$commit)', (t) async {
      const channel = MethodChannel('h2readmd/desktop_input');
      final messenger = t.binding.defaultBinaryMessenger;
      Future<void> notify(String method) async {
        await messenger.handlePlatformMessage(channel.name,
            const StandardMethodCodec().encodeMethodCall(MethodCall(method, 9)), null);
      }
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'finishComposition') return null;
        expect(call.arguments, 9);
        calls++;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await startApp(t, const MarkdownApp(initialText: '已提交'));
      final field = t.widget<TextField>(find.byType(TextField));
      final doc = field.controller!;
      field.focusNode!.requestFocus();
      doc.selection = const TextSelection.collapsed(offset: 3);
      await t.pumpAndSettle();
      final original = doc.value;
      await notify('imeStarted');
      if (commit) {
        t.testTextInput.updateEditingValue(const TextEditingValue(
          text: '已提交ni', selection: TextSelection.collapsed(offset: 5),
          composing: TextRange(start: 3, end: 5)));
      }
      await t.pump();
      final intermediate = doc.value;
      if (commit) {
        await t.tap(find.byKey(const ValueKey(BlockFormat.bullet)));
      } else {
        await ctrl(t, LogicalKeyboardKey.keyB);
      }
      await t.pump();
      expect(calls, 1);
      expect(doc.value, intermediate);
      if (commit) {
        t.testTextInput.updateEditingValue(intermediate.copyWith(composing: TextRange.empty));
      }
      final finished = doc.value;
      expect(finished.text, commit ? '已提交ni' : original.text);
      await notify('imeEnded');
      await t.pumpAndSettle();
      final formatted = doc.value;
      expect(formatted.text, commit ? '- 已提交ni' : '已提交****');
      expect(field.focusNode!.hasFocus, isTrue);
      await ctrl(t, LogicalKeyboardKey.keyZ);
      expect(doc.value, finished);
      await ctrl(t, LogicalKeyboardKey.keyY);
      expect(doc.value, formatted);
    }, skip: !Platform.isWindows);
  }

  testWidgets('A late IME end or changed selection cannot execute a pending format', (t) async {
    const channel = MethodChannel('h2readmd/desktop_input');
    final messenger = t.binding.defaultBinaryMessenger;
    Future<void> notify(String method, int id) async {
      await messenger.handlePlatformMessage(channel.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall(method, id)), null);
    }
    messenger.setMockMethodCallHandler(channel, (call) async =>
        call.method == 'finishComposition' ? true : null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await startApp(t, const MarkdownApp(initialText: '正文'));
    final field = t.widget<TextField>(find.byType(TextField));
    field.focusNode!.requestFocus();
    await t.pumpAndSettle();
    final doc = field.controller!;
    doc.selection = const TextSelection.collapsed(offset: 2);
    await notify('imeStarted', 1);
    await t.tap(find.byTooltip('段落样式'));
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    await notify('imeEnded', 1);
    await t.pumpAndSettle();
    expect(find.text('标题1'), findsNothing);
    expect(field.focusNode!.hasFocus, isTrue);
    await notify('imeStarted', 2);
    await ctrl(t, LogicalKeyboardKey.keyI);
    doc.selection = const TextSelection.collapsed(offset: 0);
    await notify('imeEnded', 2);
    await t.pumpAndSettle();
    expect(doc.text, '正文');
    expect(doc.selection.extentOffset, 0);
    await notify('imeStarted', 3);
    await t.tap(find.byTooltip('段落样式'));
    await t.pump();
    expect(find.text('标题1'), findsNothing);
    await notify('imeEnded', 3);
    await t.pumpAndSettle();
    await t.tap(find.text('标题1'));
    await t.pumpAndSettle();
    expect(doc.text, '# 正文');
  }, skip: !Platform.isWindows);

  testWidgets('Format overflow uses the editor selection and preview mode is read-only', (t) async {
    await startApp(t, const MarkdownApp(initialText: '普通任务'));
    final field = t.widget<TextField>(find.byType(TextField));
    field.focusNode!.requestFocus();
    final c = field.controller!;
    c.selection = const TextSelection(baseOffset: 4, extentOffset: 2);
    await t.binding.setSurfaceSize(const Size(396, 250));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('文字格式'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey(InlineFormat.strike)));
    await t.pumpAndSettle();
    expect(c.text, '普通~~任务~~');
    expect(c.selection.textInside(c.text), '任务');
    expect(c.selection.baseOffset, greaterThan(c.selection.extentOffset));
    expect(field.focusNode!.hasFocus, isTrue);
    await t.tap(find.byTooltip('文字格式'));
    await t.pumpAndSettle();
    c.value = const TextEditingValue(text: '新正文', selection: TextSelection.collapsed(offset: 2));
    await t.pump();
    await t.tap(find.byKey(const ValueKey(InlineFormat.bold)));
    await t.pumpAndSettle();
    expect(c.text, '新正文');
    await t.binding.setSurfaceSize(const Size(1200, 800));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('预览'));
    await t.pumpAndSettle();
    expect(t.widget<IconButton>(find.byKey(const ValueKey(InlineFormat.bold))).onPressed, isNull);
    await ctrl(t, LogicalKeyboardKey.keyI);
    expect(c.text, '新正文');
    expect(t.takeException(), isNull);
  }, skip: !Platform.isWindows);

  for (final brightness in Brightness.values) {
    testWidgets('Task list markers, formatting and nesting in ${brightness.name}', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      const source = '- plain\n- [ ] **Pending**\n  - [X] *Nested*\n'
          '- [x] `code` [link](https://example.com)\n\n1. numbered';
      await startApp(tester, const MarkdownApp(initialText: source));
      final editor = tester.widget<TextField>(find.byType(TextField)).controller!;
      for (final mode in ['分栏', '预览']) {
        if (mode == '预览') {
          await tester.tap(find.byTooltip(mode));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        final boxes = find.byType(EditorCheckbox);
        final widgets = tester.widgetList<EditorCheckbox>(boxes);
        expect(widgets.map((w) => w.value), [false, true, true]);
        expect(widgets.every((w) => w.onChanged == null), isTrue);
        final scheme = Theme.of(tester.element(boxes.first)).colorScheme;
        expect(scheme.brightness, brightness);
        final mark = find.descendant(of: boxes.last, matching: find.byType(Container));
        expect((tester.widget<Container>(mark).decoration! as BoxDecoration).color, scheme.onSurface);
        final check = find.descendant(of: boxes.last, matching: find.byType(EditorIcon));
        expect(IconTheme.of(tester.element(check)).color, scheme.surface);
        expect(tester.getTopLeft(boxes.at(1)).dx, greaterThan(tester.getTopLeft(boxes.first).dx));
        expect(find.byType(UnorderedListView), findsOneWidget);
        expect(find.byType(OrderedListView), findsOneWidget);
        InlineSpan rendered(String text) => tester.widget<RichText>(
          find.descendant(of: find.byType(SliverGptMarkdown), matching:
            find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText(includePlaceholders: false).startsWith(text))),
        ).text;
        expect(rendered('Pending').getSpanForPosition(const TextPosition(offset: 1))
            ?.style?.fontWeight, FontWeight.bold);
        expect(rendered('Nested').getSpanForPosition(const TextPosition(offset: 1))
            ?.style?.fontStyle, FontStyle.italic);
        final formatted = tester.widget<RichText>(codeParagraph()).text;
        expect(collectInlineCodeRuns(formatted), hasLength(1));
        expect(collectInlineTapRuns(formatted).single.onTap, isNotNull);
        await tester.tap(boxes.first);
        await tester.pump();
        expect(editor.text, source);
        expect(tester.widget<EditorCheckbox>(boxes.first).value, isFalse);
      }
    });
  }

  testWidgets('Task list source edits update the marker and Ctrl+F finds the label', (tester) async {
    await startApp(tester, const MarkdownApp(initialText: '- [ ] Target'));
    final field = find.byType(TextField);
    await tester.enterText(field, '- [x] Updated');
    await tester.pumpAndSettle();
    expect(tester.widget<EditorCheckbox>(find.byType(EditorCheckbox)).value, isTrue);
    final editor = tester.widget<TextField>(field);
    editor.controller!.selection = const TextSelection(baseOffset: 6, extentOffset: 13);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('1/1'), findsOneWidget);
    final painter = tester.widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.foregroundPainter).whereType<PreviewFindPainter>().single;
    expect(painter.currentGlyphBox(), isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Windows caret updates work with input tracing on or off', (tester) async {
    const channel = MethodChannel('h2readmd/desktop_input');
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await startApp(tester, const MarkdownApp(initialText: '甲乙'));
    final editor = tester.widget<TextField>(find.byType(TextField));
    editor.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    calls.clear();
    editor.controller!.value = const TextEditingValue(
      text: '甲乙拼',
      selection: TextSelection.collapsed(offset: 3),
      composing: TextRange(start: 2, end: 3),
    );
    await tester.pump();
    await tester.pump();

    final state = tester.state<EditableTextState>(find.byType(EditableText));
    final render = state.renderEditable;
    final rect = render.getLocalRectForCaret(const TextPosition(offset: 3));
    final point = render.localToGlobal(rect.bottomLeft) * View.of(state.context).devicePixelRatio;
    expect(calls.lastWhere((c) => c.method == 'caret').arguments, [point.dx, point.dy]);
    final traces = calls.where((c) => c.method == 'trace').map((c) => c.arguments as String);
    if (Platform.environment['H2READMD_INPUT_TRACE'] == '1') {
      expect(traces, contains(startsWith('Dart geometry requested')));
      expect(traces, contains(startsWith('Dart caret x=')));
    } else {
      expect(traces, isEmpty);
    }
  }, skip: !Platform.isWindows);

  test('Literal multiline replacements preserve CRLF, Unicode and replacement characters', () {
    final find = DocumentFind();
    const source = '甲.*\r\n😄甲.*\r\n尾';
    find.update(source, '.*\r\n', false);
    expect(find.hits.length, 2);
    find.move(-1);
    expect(find.replace('', all: false), '甲.*\r\n😄甲尾');
    expect(find.replace(r'$1', all: true), r'甲$1😄甲$1尾');
    find.update(source, '', false);
    expect(find.current, isNull);
  });

  testWidgets('Find uses source matches, retains query across modes and undoes replace all', (tester) async {
    const original = '[Word](Word) word 中文';
    await startApp(tester, const MarkdownApp(initialText: original));
    final editor = tester.widget<TextField>(find.byType(TextField));
    editor.focusNode!.requestFocus();
    editor.controller!.selection = const TextSelection(baseOffset: 1, extentOffset: 5);
    Future<void> shortcut(LogicalKeyboardKey key, {bool shift = false}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }
    await tester.pump(const Duration(seconds: 1));
    await shortcut(LogicalKeyboardKey.keyF);
    PreviewFindPainter previewHighlights() => tester.widgetList<CustomPaint>(
        find.byType(CustomPaint)).map((p) => p.foregroundPainter)
        .whereType<PreviewFindPainter>().single;
    final label = previewHighlights().currentGlyphBox();
    expect(label, isNotNull);
    expect(find.text('1/3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.text('2/3'), findsOneWidget);
    expect(previewHighlights().currentGlyphBox(), isNull); // Hidden URL.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(previewHighlights().currentGlyphBox()!.left, greaterThan(label!.left));
    await tester.tap(find.byTooltip('上一个'));
    await tester.pump();
    await tester.tap(find.text('Aa'));
    await tester.pump();
    expect(find.text('2/2'), findsOneWidget);
    await shortcut(LogicalKeyboardKey.keyH);
    for (final width in [1200.0, 300.0]) {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpAndSettle();
      final query = tester.getRect(find.widgetWithText(TextField, '查找内容'));
      final replacement = tester.getRect(find.widgetWithText(TextField, '替换为'));
      expect(query.left, replacement.left);
      expect(query.right, replacement.right);
      expect(tester.getCenter(find.text('2/2')).dx, lessThan(tester.getCenter(find.text('Aa')).dx));
      expect(tester.takeException(), isNull);
    }
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    await tester.pumpAndSettle();
    expect(find.text('2/2'), findsOneWidget);
    expect(editor.controller!.text, original);
    await tester.enterText(find.widgetWithText(TextField, '替换为'), '新');
    await tester.tap(find.text('全部替换'));
    await tester.pumpAndSettle();
    expect(editor.controller!.text, '[新](新) word 中文');
    expect(find.text('0/0'), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '替换')).onPressed, isNull);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '全部替换')).onPressed, isNull);
    expect(tester.widget<IconButton>(find.byWidgetPredicate((w) => w is IconButton && w.tooltip == '上一个')).onPressed, isNull);
    await tester.pump(const Duration(seconds: 1));
    await shortcut(LogicalKeyboardKey.keyZ);
    expect(editor.controller!.text, original);
    await shortcut(LogicalKeyboardKey.keyY);
    expect(editor.controller!.text, '[新](新) word 中文');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);

  for (final marker in ['~~~', '```']) {
    testWidgets('Open $marker fence keeps literal math and link payload glyphs', (tester) async {
      const body = r'Code $hit$ [hit](hit)';
      await startApp(tester, MarkdownApp(initialText: '$marker\r\n$body'));
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查找'));
      await tester.pumpAndSettle();
      final query = find.widgetWithText(TextField, '查找内容');
      final paragraph = tester.renderObject<RenderParagraph>(find.descendant(
        of: find.byType(SliverGptMarkdown),
        matching: find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == body),
      ));
      Future<void> checkBox(String needle, int index, int total) async {
        expect(find.text('$index/$total'), findsOneWidget);
        final painter = tester.widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.foregroundPainter).whereType<PreviewFindPainter>().single;
        final at = needle.allMatches(body).elementAt(index - 1).start;
        final expected = paragraph.getBoxesForSelection(
            TextSelection(baseOffset: at, extentOffset: at + needle.length)).first.toRect();
        final viewport = painter.viewportKey.currentContext!.findRenderObject()!;
        final rect = MatrixUtils.transformRect(paragraph.getTransformTo(viewport), expected);
        expect(painter.currentGlyphBox(), rect);
      }
      await tester.enterText(query, 'hit');
      await tester.pumpAndSettle();
      for (var i = 1; i <= 3; i++) {
        await checkBox('hit', i, 3);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      await tester.enterText(query, 'Code');
      await tester.pumpAndSettle();
      await checkBox('Code', 1, 1); // The renderer also inserts a "Code" header.
      await tester.pumpWidget(const SizedBox.shrink());
    }, skip: !Platform.isWindows);
  }

  testWidgets('Ambiguous rendered text reveals its source row without a false highlight', (tester) async {
    final source = [for (var i = 0; i < 100; i++) '段落 $i', '尾段 &amp; amp'].join('\n\n');
    await startApp(tester, MarkdownApp(initialText: source));
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查找'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '查找内容'), 'amp');
    await tester.pumpAndSettle();
    final painter = tester.widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.foregroundPainter).whereType<PreviewFindPainter>().single;
    expect(find.text('1/2'), findsOneWidget);
    expect(painter.scroll.offset, greaterThan(0));
    expect(previewText('尾段 & amp').hitTestable(), findsWidgets);
    expect(painter.currentGlyphBox(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);

  test('Escaped closing bracket does not expose a repeated link destination', () {
    const text = r'[same\]](same) same';
    final map = PreviewFindMap(text);
    final find = DocumentFind()..update(text, 'same', true);
    expect(find.hits.map((h) => h.start), [1, 9, 15]);
    expect(map.blocks.single.visibleSource.substring(9, 13), '\x00' * 4);
    expect(map.rowFor(9), 0);
  });

  test('Typing, replacement, and later typing have distinct history boundaries', () {
    final doc = TextEditingController(text: '甲');
    final history = DocumentHistory(doc);
    addTearDown(() { history.dispose(); doc.dispose(); });
    doc.text = '甲乙';
    doc.selection = const TextSelection.collapsed(offset: 1);
    history.replace(const TextEditingValue(text: '甲丙', selection: TextSelection.collapsed(offset: 2)));
    doc.text = '甲丙丁';
    history.undo();
    expect(doc.text, '甲丙');
    history.undo();
    expect(doc.text, '甲乙');
    expect(doc.selection.extentOffset, 1);
    history.undo();
    expect(doc.text, '甲');
    history.redo();
    expect(doc.text, '甲乙');
    doc.selection = const TextSelection.collapsed(offset: 0);
    history.redo();
    expect(doc.text, '甲丙');
    doc.text = '新分支';
    history.redo();
    expect(doc.text, '新分支');
  });

  for (final mode in ['分栏', '预览', '编辑']) {
    testWidgets('Rapid replacements have separate undo and redo steps ($mode)', (tester) async {
      await startApp(tester, const MarkdownApp(initialText: 'old old old'));
      final doc = tester.widget<TextField>(find.byType(TextField)).controller!;
      if (mode != '分栏') {
        await tester.tap(find.byTooltip(mode));
        await tester.pump();
      }
      Future<void> ctrl(LogicalKeyboardKey key) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
      }
      await ctrl(LogicalKeyboardKey.keyH);
      await tester.enterText(find.widgetWithText(TextField, '查找内容'), 'old');
      await tester.enterText(find.widgetWithText(TextField, '替换为'), 'new');
      await tester.tap(find.text('替换'));
      await tester.pump();
      expect(doc.text, 'new old old');
      await tester.tap(find.text('全部替换'));
      await tester.pump();
      expect(doc.text, 'new new new');
      if (mode == '预览') {
        await ctrl(LogicalKeyboardKey.keyZ);
        expect(doc.text, 'new new new');
        await tester.tap(find.byTooltip('编辑'));
        await tester.pump();
        tester.widget<TextField>(find.byType(TextField).first).focusNode!.requestFocus();
        await tester.pump();
      }
      await ctrl(LogicalKeyboardKey.keyZ);
      expect(doc.text, 'new old old');
      await ctrl(LogicalKeyboardKey.keyZ);
      expect(doc.text, 'old old old');
      await ctrl(LogicalKeyboardKey.keyY);
      expect(doc.text, 'new old old');
      await ctrl(LogicalKeyboardKey.keyY);
      expect(doc.text, 'new new new');
      await tester.pumpWidget(const SizedBox.shrink());
    }, skip: !Platform.isWindows);
  }

  for (final brightness in Brightness.values) {
    testWidgets('Theme menu toggles the displayed $brightness system theme', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await startApp(tester, const MarkdownApp());

      Brightness displayed() => Theme.of(tester.element(find.byType(Scaffold))).brightness;
      Future<void> choose(String name) async {
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await tester.tapAt(tester.getCenter(find.text(name)));
        await tester.pumpAndSettle();
      }

      expect(displayed(), brightness);
      await choose(brightness == Brightness.dark ? '浅色' : '深色');
      expect(displayed(), brightness == Brightness.dark ? Brightness.light : Brightness.dark);
      tester.platformDispatcher.platformBrightnessTestValue = brightness == Brightness.dark ? Brightness.light : Brightness.dark;
      await tester.pumpAndSettle();
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      await tester.pumpAndSettle();
      expect(displayed(),brightness == Brightness.dark ? Brightness.light : Brightness.dark);
      await choose('跟随系统');
      expect(displayed(), brightness);
      tester.platformDispatcher.platformBrightnessTestValue = brightness == Brightness.dark ? Brightness.light : Brightness.dark;
      await tester.pumpAndSettle();
      expect(displayed(), brightness == Brightness.dark ? Brightness.light : Brightness.dark);
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      await tester.pumpAndSettle();
      expect(displayed(), brightness);
      await tester.pumpWidget(const SizedBox.shrink());
    }, skip: !Platform.isWindows);

    testWidgets('Find paints readable preview text and both chevrons in $brightness', (tester) async {
      // Asset decoding uses an isolate. Finish it before advancing the widget
      // test's virtual clock and sampling the composited pixels.
      await tester.runAsync(() async {
        for (final arrow in [EditorSymbol.up, EditorSymbol.down]) {
          await SvgAssetLoader('assets/lucide/${arrow.asset}.svg').loadBytes(null);
        }
      });
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final capture = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: capture, child: const MarkdownApp(initialText: 'A A')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查找'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '查找内容'), 'A A');
      await tester.pumpAndSettle();

      final preview = find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter is PreviewFindPainter);
      final painter = tester.widget<CustomPaint>(preview).foregroundPainter! as PreviewFindPainter;
      final glyph = painter.currentGlyphBox()!.shift(tester.getTopLeft(preview));
      final surface = painter.colors.surface;
      final ink = painter.colors.onSurface;
      final highlight = Color.alphaBlend(findHighlight(true, brightness), surface);
      final boundary = capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      // Inspect the composited pixels, including the viewport's repaint layers.
      final image = boundary.toImageSync();
      final pixels = (await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
      bool hasColor(Rect box, Color color) {
        final rgb = color.toARGB32();
        for (var y = box.top.ceil(); y < box.bottom.floor(); y++) {
          for (var x = box.left.ceil(); x < box.right.floor(); x++) {
            final offset = (y * image.width + x) * 4;
            if ([0, 1, 2].every((c) =>
                (pixels.getUint8(offset + c) - ((rgb >> (16 - c * 8)) & 255)).abs() <= 2)) {
              return true;
            }
          }
        }
        return false;
      }
      try {
        expect(hasColor(glyph, ink), isTrue, reason: 'Preview glyph retains its text color');
        expect(hasColor(glyph.inflate(1), highlight), isTrue, reason: 'Preview uses editor highlight color');
        for (final tip in ['上一个', '下一个']) {
          expect(hasColor(tester.getRect(find.byTooltip(tip)).deflate(7), ink), isTrue, reason: tip);
        }
      } finally {
        image.dispose();
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }, skip: !Platform.isWindows);
  }

  testWidgets('Search reaches distant lazy blocks, wraps, and survives view switches', (tester) async {
    final source = ['# 海岸', for (var i = 0; i < 220; i++) '第 $i 段正文', '**海岸**'].join('\n\n');
    await startApp(tester, MarkdownApp(initialText: source));
    final document = tester.widget<TextField>(find.byType(TextField)).controller!;
    final preview = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查找'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '查找内容'), '海岸');
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.text('2/2'), findsOneWidget);
    expect(preview.offset, greaterThan(1000));
    expect(previewText('海岸').hitTestable(), findsWidgets);
    await tester.tap(find.byTooltip('预览'));
    await tester.pumpAndSettle();
    expect(find.text('2/2'), findsOneWidget);
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('分栏'));
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsOneWidget);
    expect(preview.offset, 0);
    expect(document.text, source);
    await tester.tap(find.byTooltip('关闭查找'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);

  testWidgets('New document previews edits and clears dirty state on restore',
      (tester) async {
    await startApp(tester, const MarkdownApp());
    expect(find.text('Untitled.md'), Platform.isWindows ? findsNothing : findsOneWidget);
    expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text, '');

    await tester.enterText(find.byType(TextField), '中文预览测试');
    await tester.pumpAndSettle();
    expect(find.text('*Untitled.md'), Platform.isWindows ? findsNothing : findsOneWidget);
    expect(previewText('中文预览测试'), findsWidgets);
    if (Platform.isWindows) {
      expect(nativeTitles.last, '*Untitled.md - H2 Readmd');
    }

    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('Untitled.md'), Platform.isWindows ? findsNothing : findsOneWidget);
    expect(find.text('*Untitled.md'), findsNothing);
    expect(previewText('中文预览测试'), findsNothing);
    if (Platform.isWindows) {
      expect(nativeTitles.last, 'H2 Readmd');
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final kind in ['Link', 'Image']) {
    testWidgets('$kind dialog routes native paste and editing keys to each field', (t) async {
      String? clipboard;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.hasStrings') return {'value': clipboard != null};
        if (call.method == 'Clipboard.getData') return {'text': clipboard};
        if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await startApp(t, const MarkdownApp(initialText: '原文'));
      final editor = t.widget<TextField>(find.byType(TextField));
      editor.focusNode!.requestFocus();
      editor.controller!.selection = const TextSelection(baseOffset: 2, extentOffset: 0);
      await t.pumpAndSettle();
      final original = editor.controller!.value;
      if (kind == 'Image') {
        await t.tap(find.byTooltip('插入图片'));
        await t.pumpAndSettle();
      } else {
        await ctrl(t, LogicalKeyboardKey.keyK);
      }
      final fields = find.descendant(of: find.byType(Dialog), matching: find.byType(TextField));
      for (var i = 0; i < 2; i++) {
        final input = fields.at(i);
        final controller = t.widget<TextField>(input).controller!;
        final other = t.widget<TextField>(fields.at(1 - i)).controller!;
        final previous = other.text;
        final text = i == 0 ? '文献' : 'https://example.org';
        await t.enterText(input, text);
        await t.pump(const Duration(seconds: 1));
        await ctrl(t, LogicalKeyboardKey.keyA);
        expect(controller.selection.textInside(controller.text), text);
        await ctrl(t, LogicalKeyboardKey.keyC);
        expect(clipboard, text);
        clipboard = null;
        await ctrl(t, LogicalKeyboardKey.keyX);
        expect(clipboard, text);
        expect(controller.text, isEmpty);
        await t.pump(const Duration(seconds: 1));
        await messenger.handlePlatformMessage('h2readmd/desktop_input',
            const StandardMethodCodec().encodeMethodCall(const MethodCall('paste')), null);
        await t.pumpAndSettle();
        expect(controller.text, text);
        await t.pump(const Duration(seconds: 1));
        await ctrl(t, LogicalKeyboardKey.keyZ);
        expect(controller.text, isEmpty);
        await ctrl(t, LogicalKeyboardKey.keyY);
        expect(controller.text, text);
        await ctrl(t, LogicalKeyboardKey.keyZ);
        await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await ctrl(t, LogicalKeyboardKey.keyZ);
        await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        expect(controller.text, text);
        expect(other.text, previous);
        expect(editor.controller!.value, original);
      }
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(editor.controller!.value, original);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows), skip: !Platform.isWindows);
  }

  testWidgets('Image insertion and editing preserve selection and separate undo steps', (t) async {
    await startApp(t, const MarkdownApp(initialText: '前图片后', initialPath: r'C:\笔记\说明.md'));
    final field = t.widget<TextField>(find.byType(TextField));
    final doc = field.controller!;
    field.focusNode!.requestFocus();
    doc.selection = const TextSelection(baseOffset: 3, extentOffset: 1);
    await t.pumpAndSettle();
    final original = doc.value;
    Future<void> openImage() async {
      await t.tap(find.byTooltip('插入图片'));
      await t.pumpAndSettle();
    }
    await openImage();
    expect(find.text('图片'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(doc.value, original);
    expect(field.focusNode!.hasFocus, isTrue);
    await openImage();
    await t.enterText(find.byType(TextField).last, r'照片\图 (1)#%.jpg');
    await t.tap(find.text('插入'));
    await t.pumpAndSettle();
    expect(doc.text, '前![图片](照片/图%20%281%29%23%25.jpg)后');
    expect(field.focusNode!.hasFocus, isTrue);
    final inserted = doc.value;
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(doc.value, original);
    await ctrl(t, LogicalKeyboardKey.keyY);
    expect(doc.value, inserted);
    doc.selection = const TextSelection.collapsed(offset: 4);
    final beforeEdit = doc.value;
    await openImage();
    expect(find.text('编辑图片'), findsOneWidget);
    expect(find.text('照片/图%20%281%29%23%25.jpg'), findsOneWidget);
    await t.enterText(find.byType(TextField).at(1), '');
    await t.enterText(find.byType(TextField).last, '另一张.png');
    await t.tap(find.text('确定'));
    await t.pumpAndSettle();
    expect(doc.text, '前![](另一张.png)后');
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(doc.value, beforeEdit);
    doc.value = doc.value.copyWith(composing: const TextRange(start: 1, end: 2));
    await t.pumpAndSettle();
    bool disabled() => t.widget<IconButton>(find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == '插入图片')).onPressed == null;
    expect(disabled(), isFalse);
    await t.tap(find.byTooltip('插入图片'));
    await t.pump();
    expect(find.byType(Dialog), findsNothing);
    expect(doc.value.composing, const TextRange(start: 1, end: 2));
    doc.clearComposing();
    await t.tap(find.byTooltip('预览'));
    await t.pumpAndSettle();
    expect(disabled(), isTrue);
  }, skip: !Platform.isWindows);

  for (final mode in Brightness.values) {
    testWidgets('Table picker and editor at 440x258 in $mode', (t) async {
      t.platformDispatcher.platformBrightnessTestValue = mode;
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      await startApp(t, const MarkdownApp());
      final field = t.widget<TextField>(find.byType(TextField));
      final doc = field.controller!;
      field.focusNode!.requestFocus();
      doc.selection = const TextSelection.collapsed(offset: 0);
      await t.binding.setSurfaceSize(const Size(440,258));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }
      Future<void> open() async {
        await tap(find.byTooltip('插入'));
        await tap(find.byTooltip('插入表格'));
      }
      await open();
      expect(find.byKey(const ValueKey('pick-7-7')).hitTestable(), findsOneWidget);
      final last = find.byKey(const ValueKey('pick-7-7'));
      final panel = find.ancestor(of: last, matching: find.byType(Material)).first;
      expect(t.getRect(panel).bottom - t.getRect(last).bottom, greaterThanOrEqualTo(10));
      await tap(find.byKey(const ValueKey('pick-3-3')));
      const source = '||||\n|:---|:---|:---|\n||||\n||||';
      expect(doc.text,source);
      await ctrl(t,LogicalKeyboardKey.keyZ);
      expect(doc.text,isEmpty);
      await ctrl(t,LogicalKeyboardKey.keyY);
      expect(doc.text,source);
      await open();
      await tap(find.byKey(const ValueKey('column-0')));
      await tap(find.byTooltip('右对齐'));
      await tap(find.text('取消'));
      expect(doc.text,source);
      await ctrl(t,LogicalKeyboardKey.keyZ);
      expect(doc.text,isEmpty);
    },skip: !Platform.isWindows);
  }

  testWidgets('Table scrolls both axes and switches between row and column selections', (t) async {
    final source = MarkdownTable.empty(14, 16).source();
    await startApp(t, MarkdownApp(initialText: source));
    final doc = t.widget<TextField>(find.byType(TextField)).controller!;
    doc.selection = const TextSelection.collapsed(offset: 1);
    await t.pumpAndSettle();
    Future<void> tap(Finder f, [LogicalKeyboardKey? key]) async {
      if (key != null) await t.sendKeyDownEvent(key);
      await t.tap(f);
      if (key != null) await t.sendKeyUpEvent(key);
      await t.pumpAndSettle();
    }
    await tap(find.byTooltip('插入表格'));
    final views = t.widgetList<SingleChildScrollView>(find.descendant(
      of: find.byType(Dialog), matching: find.byType(SingleChildScrollView)));
    expect(views, hasLength(2));
    for (final view in views) {
      final controller = view.controller!;
      expect(controller.position.maxScrollExtent, greaterThan(0));
      controller.jumpTo(controller.position.maxScrollExtent);
    }
    await t.pumpAndSettle();
    Finder header(String key) => find.byKey(ValueKey(key)).hitTestable();
    await tap(header('column-15'));
    await tap(header('row-13'));
    expect(find.byTooltip('删除列'), findsNothing);
    await tap(header('row-11'), LogicalKeyboardKey.shiftLeft);
    await tap(header('row-12'), LogicalKeyboardKey.controlLeft);
    await tap(find.byTooltip('在上方插入行'));
    expect(find.text('16 × 16'), findsOneWidget);
    await tap(find.text('确定'));
    expect(doc.text, MarkdownTable.empty(16, 16).source());
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(doc.text, source);
  }, skip: !Platform.isWindows);

  testWidgets('Table multiselect, draft history, delete confirmation and document undo', (t) async {
    const source = '|A|B|C|\n|:---|:---:|---:|\n|1|2|3|\n|4|5|6|';
    await startApp(t, const MarkdownApp(initialText:source));
    final field = t.widget<TextField>(find.byType(TextField));
    final doc = field.controller!;
    field.focusNode!.requestFocus();
    doc.selection = const TextSelection(baseOffset: 5, extentOffset: 1);
    await t.pumpAndSettle();
    final original = doc.value;
    Future<void> tap(Finder f,[LogicalKeyboardKey? key]) async {
      if (key!=null) await t.sendKeyDownEvent(key);
      await t.tap(f);
      if (key!=null) await t.sendKeyUpEvent(key);
      await t.pumpAndSettle();
    }
    bool active(String tip) => t.widget<IconButton>(find.byWidgetPredicate((w)=>w is IconButton && w.tooltip==tip)).isSelected!;
    Finder header(String key)=>find.byKey(ValueKey(key));
    await tap(find.byTooltip('插入表格'));
    await tap(header('column-0'));
    expect(active('左对齐'),isTrue);
    await tap(header('column-2'),LogicalKeyboardKey.controlLeft);
    expect(['左对齐','居中','右对齐'].any(active),isFalse);
    await tap(find.byTooltip('居中'));
    expect(active('居中'),isTrue);
    await tap(header('column-0'));
    await tap(header('column-2'),LogicalKeyboardKey.shiftLeft);
    expect(active('居中'),isTrue);
    await tap(find.byTooltip('在右侧插入列'));
    expect(find.text('3 × 6'),findsOneWidget);
    await ctrl(t,LogicalKeyboardKey.keyZ);
    expect(find.text('3 × 3'),findsOneWidget);
    await ctrl(t,LogicalKeyboardKey.keyY);
    expect(find.text('3 × 6'),findsOneWidget);
    await tap(header('row-0'));
    await tap(header('row-2'),LogicalKeyboardKey.controlLeft);
    await tap(find.byTooltip('删除行'));
    await tap(find.text('取消').last);
    expect(find.text('3 × 6'),findsOneWidget);
    await tap(find.byTooltip('删除行'));
    await tap(find.text('删除'));
    expect(find.text('1 × 6'),findsOneWidget);
    expect(doc.value,original);
    await tap(find.text('确定'));
    expect(doc.text,'|1||2||3||\n|${':---:|'*6}');
    final first = doc.value;
    await ctrl(t,LogicalKeyboardKey.keyZ);
    expect(doc.value,original);
    await ctrl(t,LogicalKeyboardKey.keyY);
    expect(doc.value,first);

    // No change, cancellation and undoing all drafts must be invisible
    // to the document history, even with a pending redo.
    await tap(find.byTooltip('插入表格'));
    await tap(header('column-0'));
    await tap(find.byTooltip('左对齐'));
    await tap(find.byTooltip('在左侧插入列'));
    await tap(find.text('确定'));
    final second = doc.value;
    expect(second.text, startsWith('||1|'));
    await ctrl(t,LogicalKeyboardKey.keyZ);
    expect(doc.value,first);
    for (final action in ['unchanged', 'cancel', 'undo']) {
      await tap(find.byTooltip('插入表格'));
      if (action != 'unchanged') {
        await tap(header('column-0'));
        await tap(find.byTooltip('右对齐'));
        if (action == 'undo') {
          await ctrl(t,LogicalKeyboardKey.keyZ);
          await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await ctrl(t,LogicalKeyboardKey.keyZ);
          await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tap(header('column-0'));
          expect(active('右对齐'),isTrue);
          await ctrl(t,LogicalKeyboardKey.keyZ);
        }
      }
      await tap(find.text(action == 'cancel' ? '取消' : '确定'));
      expect(doc.value,first);
    }
    await ctrl(t,LogicalKeyboardKey.keyZ);
    expect(doc.value,original);
    await ctrl(t,LogicalKeyboardKey.keyY);
    expect(doc.value,first);
    await ctrl(t,LogicalKeyboardKey.keyY);
    expect(doc.value,second);
  },skip: !Platform.isWindows);

  TextStyle previewLabelStyle(WidgetTester t, String label) {
    final rich = find.descendant(of: find.byType(SliverGptMarkdown),
        matching: find.byWidgetPredicate((w) =>
            w is RichText && w.text.toPlainText().contains(label)));
    final span = t.renderObject<RenderParagraph>(rich.first).text;
    final pos = span.toPlainText().indexOf(label);
    return span.getSpanForPosition(TextPosition(offset: pos))!.style!;
  }

  testWidgets('Struck links retain both decorations, color, copy and find', (t) async {
    const source = '[plain](a) ~~[struck](b)~~';
    await startApp(t, const MarkdownApp(initialText: source));
    await t.tap(find.byTooltip('预览'));
    await t.pumpAndSettle();
    final plain = previewLabelStyle(t, 'plain');
    final struck = previewLabelStyle(t, 'struck');
    expect(plain.decoration, TextDecoration.underline);
    expect(struck.color, plain.color);
    expect(struck.decoration!.contains(TextDecoration.underline), isTrue);
    expect(struck.decoration!.contains(TextDecoration.lineThrough), isTrue);
    String? copied;
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final region = t.state<SelectableRegionState>(find.byType(SelectableRegion));
    region.selectAll();
    region.contextMenuButtonItems.firstWhere((item) => item.type == ContextMenuButtonType.copy).onPressed!();
    await t.pump();
    expect(copied, 'plain struck');
    await ctrl(t, LogicalKeyboardKey.keyF);
    await t.enterText(find.widgetWithText(TextField, '查找内容'), 'struck');
    await t.pumpAndSettle();
    expect(find.text('1/1'), findsOneWidget);
    final overlay = find.byWidgetPredicate((w) =>
        w is CustomPaint && w.foregroundPainter is PreviewFindPainter);
    expect((t.widget<CustomPaint>(overlay).foregroundPainter! as PreviewFindPainter)
        .currentGlyphBox(), isNotNull);
  }, skip: !Platform.isWindows);

  testWidgets('Nested link emphasis keeps the preview click destination', (t) async {
    const channel = MethodChannel('h2readmd/document_links');
    final calls = <MethodCall>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await startApp(t, const MarkdownApp(
        initialText: '[file](folder/a%20b.txt)', initialPath: r'C:\notes\a.md'));
    final field = t.widget<TextField>(find.byType(TextField));
    field.focusNode!.requestFocus();
    field.controller!.selection = const TextSelection.collapsed(offset: 3);
    await t.pumpAndSettle();
    await ctrl(t, LogicalKeyboardKey.keyB);
    await ctrl(t, LogicalKeyboardKey.keyI);
    await t.tap(find.byTooltip('删除线'));
    await t.pumpAndSettle();
    final label = find.descendant(of: find.byType(SliverGptMarkdown),
        matching: find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == 'file'));
    final paragraph = t.renderObject<RenderParagraph>(label.first);
    final style = previewLabelStyle(t, 'file');
    expect(style.fontWeight, FontWeight.bold);
    expect(style.fontStyle, FontStyle.italic);
    expect(style.decoration!.contains(TextDecoration.underline), isTrue);
    expect(style.decoration!.contains(TextDecoration.lineThrough), isTrue);
    await t.tapAt(glyphBounds(paragraph, 0, 4).center);
    await t.pumpAndSettle();
    expect(calls.single.arguments, r'C:\notes\folder\a b.txt');
  }, skip: !Platform.isWindows);

  testWidgets('Link and image emphasis shares shortcuts, activation and undo', (t) async {
    const link = '[标签](https://example.org/a)';
    const image = '![图](image.png)';
    await startApp(t, const MarkdownApp(initialText: '$link $image'));
    final field = t.widget<TextField>(find.byType(TextField));
    final doc = field.controller!;
    field.focusNode!.requestFocus();
    for (final object in [link, image]) {
      final start = doc.text.indexOf(object);
      doc.selection = object == link
          ? TextSelection.collapsed(offset: start + 2)
          : TextSelection(baseOffset: start + object.length, extentOffset: start);
      await t.pumpAndSettle();
      final before = doc.value;
      IconButton button(InlineFormat f) => t.widget<IconButton>(find.byKey(ValueKey(f)));
      expect(button(InlineFormat.code).onPressed, isNull);
      await ctrl(t,LogicalKeyboardKey.keyB);
      expect(doc.text, contains('**$object**'));
      expect(button(InlineFormat.bold).isSelected, isTrue);
      final after = doc.value;
      await ctrl(t,LogicalKeyboardKey.keyZ);
      expect(doc.value,before);
      await ctrl(t,LogicalKeyboardKey.keyY);
      expect(doc.value,after);
      await t.tap(find.byTooltip('加粗 (Ctrl+B)'));
      await t.pumpAndSettle();
      expect(doc.value,before);
    }
  }, skip: !Platform.isWindows);

  testWidgets('Hyperlink shortcut edits, cancels and undoes a reverse selection', (t) async {
    await startApp(t, const MarkdownApp(initialText: '前文字后'));
    final field = t.widget<TextField>(find.byType(TextField));
    final doc = field.controller!;
    field.focusNode!.requestFocus();
    doc.selection = const TextSelection(baseOffset: 3, extentOffset: 1);
    await t.pumpAndSettle();
    final original = doc.value;
    await ctrl(t, LogicalKeyboardKey.keyK);
    expect(find.text('插入超链接'), findsOneWidget);
    expect(t.widget<EditorCheckbox>(find.byType(EditorCheckbox)).onChanged, isNull);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(doc.value, original);
    expect(field.focusNode!.hasFocus, isTrue);
    await t.tap(find.byTooltip('插入超链接 (Ctrl+K)'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'https://example.org/a(b)');
    await t.tap(find.text('插入'));
    await t.pumpAndSettle();
    expect(doc.text, '前[文字](https://example.org/a%28b%29)后');
    final inserted = doc.value;
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(doc.value, original);
    await ctrl(t, LogicalKeyboardKey.keyY);
    expect(doc.value, inserted);
    doc.selection = const TextSelection.collapsed(offset: 4);
    await ctrl(t, LogicalKeyboardKey.keyK);
    expect(find.text('编辑超链接'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'https://example.org/new');
    await t.tap(find.text('确定'));
    await t.pumpAndSettle();
    expect(doc.text, '前[文字](https://example.org/new)后');
    doc.selection = TextSelection(baseOffset: 1, extentOffset: doc.text.length - 1);
    await ctrl(t, LogicalKeyboardKey.keyK);
    expect(find.text('编辑超链接'), findsOneWidget);
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    doc.value = doc.value.copyWith(composing: const TextRange(start: 1, end: 2));
    await ctrl(t, LogicalKeyboardKey.keyK);
    expect(find.byType(Dialog), findsNothing);
    doc.clearComposing();
    await ctrl(t, LogicalKeyboardKey.keyF);
    await ctrl(t, LogicalKeyboardKey.keyK);
    expect(find.byType(Dialog), findsNothing);
    await t.tap(find.byTooltip('预览'));
    await t.pumpAndSettle();
    await ctrl(t, LogicalKeyboardKey.keyK);
    expect(find.byType(Dialog), findsNothing);
    expect(t.widget<IconButton>(find.byWidgetPredicate((w) => w is IconButton && w.tooltip == '插入超链接 (Ctrl+K)')).onPressed, isNull);
  }, skip: !Platform.isWindows);

  for (final brightness in Brightness.values) {
    testWidgets('Insert panel and find controls fit 440x250 in $brightness', (t) async {
      t.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      await startApp(t, const MarkdownApp());
      await t.binding.setSurfaceSize(const Size(440,250));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('插入'));
      await t.pumpAndSettle();
      expect(find.byTooltip('插入图片'), findsOneWidget);
      expect(find.byTooltip('插入表格'), findsOneWidget);
      await t.tap(find.byTooltip('插入图片'));
      await t.pumpAndSettle();
      expect(find.text('插入图片'), findsOneWidget);
      expect(t.widget<EditorCheckbox>(find.byType(EditorCheckbox)).onChanged, isNull);
      await t.enterText(find.byType(TextField).last, r'C:\照片\图 (1).png');
      await t.tap(find.text('插入'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text,
          '![](file:///C:/照片/图%20%281%29.png)');
      await ctrl(t, LogicalKeyboardKey.keyZ);
      await t.tap(find.byTooltip('插入'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('插入超链接 (Ctrl+K)'));
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      await t.enterText(find.byType(TextField).last, 'https://example.com');
      await t.tap(find.text('插入'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '[https://example.com](https://example.com)');
      for (final width in [440.0, 980.0]) {
        await t.binding.setSurfaceSize(Size(width, 250));
        await t.pumpAndSettle();
        await ctrl(t, LogicalKeyboardKey.keyF);
        Rect queryRect() => t.getRect(find.widgetWithText(TextField, '查找内容'));
        final first = queryRect();
        expect(first.width, greaterThanOrEqualTo(180));
        expect(t.getRect(find.text('0/0')).left - first.right, closeTo(12, .1));
        await ctrl(t, LogicalKeyboardKey.keyH);
        expect(queryRect(), first);
        final replacement = t.getRect(find.widgetWithText(TextField, '替换为'));
        expect(replacement.left, first.left);
        expect(replacement.width, first.width);
        final close = t.getRect(find.byTooltip('关闭查找'));
        expect(close.right, lessThan(width));
        expect(close.center.dy, closeTo(t.getCenter(find.byTooltip('区分大小写')).dy, .5));
        expect(t.getRect(find.widgetWithText(TextButton, '全部替换')).right, closeTo(close.right, .1));
      }
      expect(t.takeException(), isNull);
    }, skip: !Platform.isWindows);
  }

  testWidgets('Window shortcuts use the active route and preserve the draft on cancel', (t) async {
    const storage = MethodChannel('h2readmd/storage');
    final calls = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(storage, (call) async {
      calls.add(call.method);
      return null; // Save As cancelled.
    });
    addTearDown(() => messenger.setMockMethodCallHandler(storage, null));
    await startApp(t, const MarkdownApp(initialText: 'draft'));
    final doc = t.widget<TextField>(find.byType(TextField)).controller!;
    await t.enterText(find.byType(TextField), 'changed');
    await ctrl(t, LogicalKeyboardKey.keyH);
    final replacement = find.widgetWithText(TextField, '替换为');
    await t.enterText(replacement, 'input');
    await ctrl(t, LogicalKeyboardKey.keyA);
    expect(t.widget<TextField>(replacement).controller!.selection.textInside('input'), 'input');
    for (final key in [LogicalKeyboardKey.keyZ, LogicalKeyboardKey.keyB, LogicalKeyboardKey.keyI]) {
      await ctrl(t, key);
      expect(doc.text, 'changed');
    }
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await ctrl(t, LogicalKeyboardKey.keyS);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(calls, ['saveAs']);
    await ctrl(t, LogicalKeyboardKey.keyW);
    expect(find.text('有未保存的修改'), findsOneWidget);
    await ctrl(t, LogicalKeyboardKey.keyS);
    await ctrl(t, LogicalKeyboardKey.keyW);
    expect(calls, ['saveAs']);
    expect(find.text('有未保存的修改'), findsOneWidget);
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(doc.text, 'changed');
    expect(find.text('有未保存的修改'), findsNothing);
  }, skip: !Platform.isWindows);

  testWidgets('Window shortcuts respect composition and both redo bindings', (t) async {
    await startApp(t, const MarkdownApp(initialText: 'old'));
    final editor = find.byType(TextField);
    final controller = t.widget<TextField>(editor).controller!;
    await t.enterText(editor, 'update');
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(controller.text, 'old');
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await ctrl(t, LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(controller.text, 'update');
    await ctrl(t, LogicalKeyboardKey.keyZ);
    await ctrl(t, LogicalKeyboardKey.keyY);
    expect(controller.text, 'update');
    controller.value = controller.value.copyWith(composing: const TextRange(start: 1, end: 3));
    await t.pump();
    final composing = controller.value;
    for (final key in [LogicalKeyboardKey.keyW, LogicalKeyboardKey.keyZ, LogicalKeyboardKey.keyB]) {
      await ctrl(t, key);
      expect(controller.value, composing);
      expect(find.text('有未保存的修改'), findsNothing);
    }
  }, skip: !Platform.isWindows);

  testWidgets('Window shortcuts leave document editing to the focused control', (t) async {
    await startApp(t, const MarkdownApp(initialText: 'source'));
    final field = t.widget<TextField>(find.byType(TextField));
    final doc = field.controller!;
    field.focusNode!.requestFocus();
    doc.selection = const TextSelection(baseOffset: 0, extentOffset: 6);
    await ctrl(t, LogicalKeyboardKey.keyB);
    expect(doc.text, '**source**');
    await t.tap(find.byTooltip('更多'));
    await t.pumpAndSettle();
    for (final key in [LogicalKeyboardKey.keyZ, LogicalKeyboardKey.keyI]) {
      await ctrl(t, key);
      expect(doc.text, '**source**');
    }
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await ctrl(t, LogicalKeyboardKey.keyF);
    final query = find.byWidgetPredicate((widget) => widget is TextField && widget.decoration?.hintText == '查找内容');
    expect(query, findsOneWidget);
    await t.enterText(query, 'first');
    await t.pump(const Duration(seconds: 1));
    await t.enterText(query, 'second');
    await t.pump(const Duration(seconds: 1));
    final input = t.widget<TextField>(query).controller!;
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(input.text, 'first');
    await ctrl(t, LogicalKeyboardKey.keyY);
    expect(input.text, 'second');
    expect(doc.text, '**source**');
    await t.tap(find.byTooltip('更多'));
    await t.pumpAndSettle();
    await ctrl(t, LogicalKeyboardKey.keyH);
    expect(find.text('另存为'), findsNothing);
    expect(find.widgetWithText(TextField, '替换为'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows), skip: !Platform.isWindows);

  testWidgets('Window shortcut hints fit the minimum width in both themes', (t) async {
    await startApp(t, const MarkdownApp());
    await t.binding.setSurfaceSize(const Size(440, 250));
    await t.pumpAndSettle();
    for (final brightness in Brightness.values) {
      t.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      await t.tap(find.byTooltip('更多'));
      await t.pumpAndSettle();
      final right = t.getRect(find.text('Ctrl+N')).right;
      for (final hint in ['Ctrl+N','Ctrl+O','Ctrl+Shift+S','Ctrl+F','Ctrl+H']) {
        final box = t.getRect(find.text(hint));
        expect(box.right, closeTo(right, .1));
        expect(box.right, lessThan(440));
      }
      expect(t.getRect(find.text('另存为')).right, lessThan(t.getRect(find.text('Ctrl+Shift+S')).left));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
    }
  }, skip: !Platform.isWindows);

  testWidgets('Desktop menus pass the original click to the next target', (t) async {
    const storage = MethodChannel('h2readmd/storage');
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(storage, (call) async {
      calls.add(call);
      return {'path': r'C:\docs\menu.md', 'version': 'saved'};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(storage, null));
    await startApp(t, const MarkdownApp(initialText: '> first line\nsecond', initialPath: r'C:\docs\menu.md', initialVersion: 'opened'));
    final field = t.widget<TextField>(find.byType(TextField));
    final c = field.controller!;
    field.focusNode!.requestFocus();
    c.selection = const TextSelection(baseOffset: 7, extentOffset: 2);
    await t.pumpAndSettle();
    final original = c.value;
    Future<void> click(String tip) async {
      await t.tap(find.byTooltip(tip));
      await t.pumpAndSettle();
    }
    final taskItem = find.text('设为已完成');
    await click('任务状态');
    expect(taskItem, findsOneWidget);
    await click('任务状态');
    expect(taskItem, findsNothing);
    await click('任务状态');
    // The quote menu and bold command should already work during the crossfade.
    await t.tap(find.byTooltip('引用选项'));
    await t.pump();
    expect(find.text('减少一级引用').hitTestable(), findsOneWidget);
    expect(taskItem.hitTestable(), findsNothing);
    await t.tap(find.byKey(const ValueKey(InlineFormat.bold)));
    await t.pumpAndSettle();
    expect(find.text('减少一级引用'), findsNothing);
    expect(c.text, '> **first** line\nsecond');
    expect(c.selection.baseOffset, greaterThan(c.selection.extentOffset));
    expect(field.focusNode!.hasFocus, isTrue);
    await click('段落样式');
    await click('保存 (Ctrl+S)');
    expect(calls.map((call) => call.method), ['save']);
    expect(find.text('标题6'), findsNothing);
    await ctrl(t, LogicalKeyboardKey.keyZ);
    expect(c.value, original);
    await click('更多');
    await click('预览');
    expect(find.byType(TextField), findsNothing);
    expect(find.text('另存为'), findsNothing);
    await click('编辑');
    await click('任务状态');
    final render = t.state<EditableTextState>(find.byType(EditableText)).renderEditable;
    final clickAt = render.localToGlobal(render.getLocalRectForCaret(const TextPosition(offset: 14)).center);
    await t.tapAt(clickAt);
    await t.pumpAndSettle();
    expect(taskItem, findsNothing);
    expect(c.selection.isCollapsed, isTrue);
    expect(c.selection.extentOffset, 14);
    expect(field.focusNode!.hasFocus, isTrue);
    await click('更多');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('另存为'), findsNothing);
    expect(field.focusNode!.hasFocus, isTrue);
    expect(t.takeException(), isNull);
  }, skip: !Platform.isWindows);

  for (final brightness in Brightness.values) {
    testWidgets('Menu label column is shared in ${brightness.name}', (t) async {
      t.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      await startApp(t, const MarkdownApp(initialText: '> - [x] 完成'));
      final field = t.widget<TextField>(find.byType(TextField));
      field.focusNode!.requestFocus();
      field.controller!.selection = const TextSelection.collapsed(offset: 9);
      await t.pumpAndSettle();

      double checkRows(Set<String> expected, {String? checked, bool compact = false}) {
        final faces = find.byType(EditorChoiceFace);
        final labels = <String>{};
        final starts = <double>{};
        final widths = <double>{};
        for (final e in faces.evaluate()) {
          final face = e.widget as EditorChoiceFace;
          labels.add(face.label);
          final item = find.byWidget(face);
          final button = find.ancestor(of: item, matching: find.byType(TextButton));
          final text = find.descendant(of: item, matching: find.text(face.label));
          final bounds = t.getRect(button);
          widths.add(bounds.width);
          final trailing = face.shortcut == null ? text : find.descendant(of: item, matching: find.text(face.shortcut!));
          expect(bounds.right - t.getRect(trailing).right, greaterThanOrEqualTo(13.99));
          if (face.shortcut != null) {
            expect(bounds.right - t.getRect(trailing).right, closeTo(14, .01));
            expect(t.getRect(trailing).left - t.getRect(text).right, greaterThanOrEqualTo(15.99));
          }
          final left = t.getTopLeft(text).dx;
          starts.add(left);
          expect(left - bounds.left, closeTo(compact ? 14 : 22, .01));
          if (compact) expect(bounds.right - t.getRect(trailing).right, closeTo(14, .01));
          final mark = find.descendant(of: item, matching: find.byWidgetPredicate(
              (w) => w is EditorIcon && w.symbol == EditorSymbol.check));
          expect(mark, face.label == checked ? findsOneWidget : findsNothing);
        }
        expect(labels, expected);
        expect(starts.length, 1);
        return widths.single;
      }

      Future<void> open(String tip) async {
        await t.tap(find.byTooltip(tip));
        await t.pumpAndSettle();
      }
      await open('更多');
      final moreWidth = checkRows({'新建','打开','另存为','查找','替换','跟随系统','浅色','深色','恢复默认布局'}, checked: '跟随系统');
      await open('段落样式');
      checkRows({'正文',for (var i = 1; i <= 6; i++) '标题$i'}, checked: '正文');
      await open('任务状态');
      checkRows({'设为未完成','设为已完成','切换完成状态'}, checked: '设为已完成');
      await open('引用选项');
      final quoteWidth = checkRows({'减少一级引用','取消全部引用'});
      await t.tapAt(t.getTopLeft(find.byType(TextField)) + const Offset(4,8),
          buttons: 2, kind: ui.PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      final contextWidth = checkRows({'剪切','复制','粘贴','全选'}, compact: true);
      expect(quoteWidth, lessThan(moreWidth));
      expect(contextWidth, lessThan(moreWidth));
      expect(t.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows), skip: !Platform.isWindows);
  }

  testWidgets('Heading menu edges match its field in the toolbar and paragraph panel', (t) async {
    await startApp(t, const MarkdownApp(initialText: '## 标题'));
    final field = t.widget<TextField>(find.byType(TextField));
    field.focusNode!.requestFocus();
    field.controller!.selection = const TextSelection.collapsed(offset: 4);
    for (final width in [900.0, 396.0]) {
      await t.binding.setSurfaceSize(Size(width, 400));
      await t.pumpAndSettle();
      if (width == 396) {
        await t.tap(find.byTooltip('段落格式'));
        await t.pumpAndSettle();
      }
      final trigger = find.byTooltip('段落样式');
      final anchor = t.getRect(trigger);
      await t.tap(trigger);
      await t.pumpAndSettle();
      final panel = find.ancestor(of: find.text('标题6'),
          matching: find.byType(SingleChildScrollView)).first;
      expect(t.getRect(panel).left, closeTo(anchor.left, .001));
      expect(t.getRect(panel).right, closeTo(anchor.right, .001));
      await t.tap(trigger);
      await t.pumpAndSettle();
    }
    expect(t.takeException(), isNull);
  }, skip: !Platform.isWindows);

  testWidgets('An open theme menu follows changes made in another window', (t) async {
    final preference = ThemePreference();
    addTearDown(preference.dispose);
    await startApp(t, MarkdownApp(preference: preference));
    await t.tap(find.byTooltip('更多'));
    await t.pumpAndSettle();
    for (final mode in [ThemeMode.dark, ThemeMode.light, ThemeMode.system]) {
      preference.value = mode;
      await t.pumpAndSettle();
      final choice = t.widgetList<EditorChoiceFace>(find.byType(EditorChoiceFace))
          .singleWhere((face) => face.selected);
      expect(choice.label, {ThemeMode.dark: '深色', ThemeMode.light: '浅色', ThemeMode.system: '跟随系统'}[mode]);
      final label = find.text(choice.label);
      expect(t.widget<Text>(label).style!.color, Theme.of(t.element(label)).colorScheme.onSurface);
    }
    await t.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);

  testWidgets('Windows toolbar folds insert, block, paragraph and text at their measured widths', (t) async {
    await startApp(t, const MarkdownApp());
    for (final width in [848.0, 847.0, 784.0, 783.0, 754.0, 753.0, 538.0, 537.0, 440.0, 300.0]) {
      await t.binding.setSurfaceSize(Size(width, 250));
      await t.pumpAndSettle();
      final tips = [
        '保存 (Ctrl+S)','撤销 (Ctrl+Z)','重做 (Ctrl+Y)','更多',
        if (width < 538) '文字格式',
        if (width < 754) '段落格式',
        if (width < 784) '区块格式',
        if (width < 848) '插入' else '插入超链接 (Ctrl+K)',
        '分栏','编辑','预览',
      ];
      Rect? previous;
      for (final tip in tips) {
        final button = find.byTooltip(tip);
        expect(button, findsOneWidget);
        final rect = t.getRect(button);
        expect(rect.width, greaterThanOrEqualTo(32));
        expect(rect.height, greaterThanOrEqualTo(32));
        if (width >= 440) expect(rect.right, lessThanOrEqualTo(width));
        if (previous != null) expect(rect.left, greaterThanOrEqualTo(previous.right));
        previous = rect;
      }
      expect(find.byKey(const ValueKey(InlineFormat.bold)), width >= 538 ? findsOneWidget : findsNothing);
      expect(find.byType(EditorDropdownFace), width >= 754 ? findsOneWidget : findsNothing);
      expect(find.byKey(const ValueKey(BlockFormat.rule)), width >= 784 ? findsOneWidget : findsNothing);
      expect(find.byTooltip('格式'), findsNothing);
      expect(find.byTooltip('新建'), findsNothing);
      expect(find.byTooltip('打开'), findsNothing);
      expect(t.widget<Scaffold>(find.byType(Scaffold)).appBar!.preferredSize.height, 48);
      expect(t.takeException(), isNull);
    }
    await t.tap(find.byTooltip('更多'));
    await t.pumpAndSettle();
    expect(find.text('新建'), findsOneWidget);
    expect(find.text('打开'), findsOneWidget);
  }, skip: !Platform.isWindows);

  for (final brightness in Brightness.values) {
    testWidgets('Compact panels keep the target, history and first click in ${brightness.name}', (t) async {
      t.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      await startApp(t, const MarkdownApp(initialText: 'abc'));
      await t.binding.setSurfaceSize(const Size(440,250));
      final field = t.widget<TextField>(find.byType(TextField));
      final c = field.controller!;
      field.focusNode!.requestFocus();
      c.selection = const TextSelection(baseOffset:3, extentOffset:0);
      await t.pumpAndSettle();
      final original = c.value;
      Future<void> click(String tip) async {
        await t.tap(find.byTooltip(tip)); await t.pumpAndSettle();
      }
      bool enabled(String tip) => t.widget<IconButton>(find.byWidgetPredicate((w) => w is IconButton && w.tooltip == tip)).onPressed != null;
      expect(enabled('撤销 (Ctrl+Z)'), isFalse);
      expect(enabled('重做 (Ctrl+Y)'), isFalse);
      final editable = t.state<EditableTextState>(find.byType(EditableText));
      final highlight = editable.renderEditable.selectionColor;
      expect(highlight, isNotNull);
      void checkVisible() {
        expect(c.value, original);
        expect(editable.renderEditable.selectionColor, highlight);
        expect(field.focusNode!.hasFocus, isTrue);
      }
      await click('文字格式');
      checkVisible();
      await click('插入');
      checkVisible();
      await click('区块格式');
      checkVisible();
      await click('段落格式');
      checkVisible();
      expect(find.byKey(const ValueKey(BlockFormat.rule)), findsNothing);
      await click('段落样式');
      checkVisible();
      final last = find.text('标题6');
      await t.ensureVisible(last); await t.pumpAndSettle();
      await t.tap(last); await t.pumpAndSettle();
      expect(c.text, '###### abc');
      expect(find.byType(EditorDropdownFace), findsNothing);
      expect(enabled('撤销 (Ctrl+Z)'), isTrue);
      await click('文字格式');
      await click('撤销 (Ctrl+Z)');
      expect(c.value, original);
      expect(find.byKey(const ValueKey(InlineFormat.bold)), findsNothing);
      expect(enabled('重做 (Ctrl+Y)'), isTrue);
      await click('区块格式');
      await click('重做 (Ctrl+Y)');
      expect(c.text, '###### abc');
      await click('段落格式');
      await click('任务状态');
      await t.tap(find.text('设为已完成')); await t.pumpAndSettle();
      expect(c.text, contains('[x]'));
      expect(find.byTooltip('任务状态'), findsNothing);
      expect(field.focusNode!.hasFocus, isTrue);
      await click('段落格式');
      await t.sendKeyEvent(LogicalKeyboardKey.escape); await t.pumpAndSettle();
      expect(find.byType(EditorDropdownFace), findsNothing);
      await click('文字格式');
      await click('预览');
      for (final tip in ['撤销 (Ctrl+Z)','重做 (Ctrl+Y)','区块格式','段落格式','文字格式']) {
        expect(enabled(tip), isFalse, reason:tip);
      }
      expect(t.takeException(), isNull);
    }, skip: !Platform.isWindows);
  }

  for (final outcome in ['cancel', 'conflict', 'recovery', 'edit during save', 'overwrite']) {
    testWidgets('Save As preserves editor state: $outcome', (tester) async {
      const original = r'C:\docs\old.md';
      const selected = r'C:\docs\new.md';
      const channel = MethodChannel('h2readmd/storage');
      final reply = Completer<Object?>();
      final calls = <MethodCall>[];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return reply.future;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await startApp(tester, const MarkdownApp(initialPath: original, initialVersion: 'old'));
      await tester.enterText(find.byType(TextField), 'first');
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('另存为'));
      await tester.pumpAndSettle();
      expect(calls.single.method, 'saveAs');
      expect((calls.single.arguments as Map)['version'], 'old');
      if (outcome == 'edit during save') await tester.enterText(find.byType(TextField), 'second');
      switch (outcome) {
        case 'cancel': reply.complete(null);
        case 'conflict': reply.completeError(PlatformException(code: 'save_failed', message: '磁盘文件已被修改'));
        case 'recovery': reply.completeError(PlatformException(code: 'recovery', message: '请检查 previous.md'));
        default: reply.complete({'path': selected, 'version': 'next'});
      }
      await tester.pumpAndSettle();
      if (outcome == 'recovery') {
        expect(find.text('请核对磁盘文件'), findsOneWidget);
        await tester.tap(find.text('知道了'));
        await tester.pumpAndSettle();
      }
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          outcome == 'edit during save' ? 'second' : 'first');
      expect(nativeTitles.last, switch (outcome) {
        'edit during save' => '*new.md - H2 Readmd',
        'overwrite' => 'new.md - H2 Readmd',
        _ => '*old.md - H2 Readmd',
      });
      await tester.pumpWidget(const SizedBox.shrink());
    }, skip: !Platform.isWindows);
  }

  testWidgets('Evicting the opening snapshot preserves the dirty title and close check', (tester) async {
    await startApp(tester, const MarkdownApp(
      initialPath: r'C:\docs\budget.md', initialText: 'saved', initialVersion: 'opened',
    ));
    final field = tester.widget<TextField>(find.byType(TextField));
    final doc = field.controller!;
    doc.text = 'retained';
    await tester.pump(const Duration(milliseconds: 501));
    // Cross the production budget, then shrink the same typing group before layout.
    doc.text = 'a' * (32 * 1024 * 1024);
    doc.text = 'draft';
    field.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(doc.text, 'retained');
    }
    expect(nativeTitles.last, '*budget.md - H2 Readmd');
    (tester.state(find.byType(EditorPage)) as WindowListener).onWindowClose();
    await tester.pumpAndSettle();
    expect(find.text('有未保存的修改'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    doc.text = 'saved';
    await tester.pumpAndSettle();
    expect(nativeTitles.last, 'budget.md - H2 Readmd');
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);

  testWidgets('Windows edit menu follows clipboard, selection and composition', (t) async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? clipboard;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.hasStrings') return {'value': clipboard?.isNotEmpty == true};
      if (call.method == 'Clipboard.getData') return {'text': clipboard};
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await startApp(t, const MarkdownApp(initialText: '中文测试'));
    await t.binding.setSurfaceSize(const Size(396,250));
    final field = t.widget<TextField>(find.byType(TextField));
    final c = field.controller!;
    final edit = t.state<EditableTextState>(find.byType(EditableText));
    field.focusNode!.requestFocus();
    c.selection = const TextSelection.collapsed(offset: 2);
    await t.pumpAndSettle();
    Future<void> open() async {
      edit.showToolbar();
      await t.pumpAndSettle();
    }
    bool enabled(String label) => t.widget<TextButton>(find.widgetWithText(TextButton, label)).onPressed != null;
    await t.tapAt(t.getTopLeft(find.byType(TextField)) + const Offset(3, 8),
        buttons: 2, kind: ui.PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    final hintRight = t.getRect(find.text('Ctrl+X')).right;
    for (final shortcut in ['Ctrl+C', 'Ctrl+V', 'Ctrl+A']) {
      expect(t.getRect(find.text(shortcut)).right, closeTo(hintRight, .1));
    }
    expect(enabled('剪切'), isFalse);
    expect(enabled('复制'), isFalse);
    expect(enabled('粘贴'), isFalse);
    expect(enabled('全选'), isTrue);
    c.selection = const TextSelection(baseOffset: 2, extentOffset: 0);
    await t.pumpAndSettle();
    await t.tap(find.text('复制'));
    await t.pumpAndSettle();
    expect(clipboard, '中文');
    await open();
    expect(enabled('粘贴'), isTrue);
    await t.tap(find.text('剪切'));
    await t.pumpAndSettle();
    expect(c.text, '测试');
    await open();
    await t.tap(find.text('粘贴'));
    await t.pumpAndSettle();
    expect(c.text, '中文测试');

    c.value = c.value.copyWith(composing: const TextRange(start: 0,end: 2));
    await open();
    expect(enabled('粘贴'), isFalse);
    await t.tap(find.byTooltip('更多'));
    await t.pumpAndSettle();
    expect(find.text('剪切'), findsNothing);
    expect(find.text('打开'), findsOneWidget);
    expect(c.text, '中文测试');
    await t.tap(find.byTooltip('更多'));
    await t.pumpAndSettle();
    c.clearComposing();
    await ctrl(t, LogicalKeyboardKey.keyH);
    final replacement = find.widgetWithText(TextField, '替换为');
    final input = t.widget<TextField>(replacement).controller!;
    await t.enterText(replacement, '输入框');
    await ctrl(t, LogicalKeyboardKey.keyA);
    await ctrl(t, LogicalKeyboardKey.keyC);
    expect(clipboard, '输入框');
    await ctrl(t, LogicalKeyboardKey.keyX);
    expect(input.text, isEmpty);
    // The Windows runner forwards Ctrl+V to this channel for the active field.
    await messenger.handlePlatformMessage('h2readmd/desktop_input',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('paste')), null);
    await t.pumpAndSettle();
    expect(input.text, '输入框');
    expect(c.text, '中文测试');
    expect(t.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows), skip: !Platform.isWindows);

  testWidgets('Preview context menu stays in the minimum window and is read only', (t) async {
    await startApp(t, const MarkdownApp(initialText: '只读预览'));
    await t.binding.setSurfaceSize(const Size(440,250));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('预览'));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(434, 241), buttons: 2, kind: ui.PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(find.text('剪切'), findsNothing);
    expect(find.text('粘贴'), findsNothing);
    for (final label in ['复制', '全选']) {
      final item = find.widgetWithText(TextButton, label);
      final bounds = t.getRect(item);
      expect(bounds.right, lessThanOrEqualTo(440));
      expect(bounds.bottom, lessThanOrEqualTo(250));
    }
    await t.tap(find.text('全选'));
    await t.pumpAndSettle();
    expect(find.text('复制'), findsNothing);
    expect(t.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows), skip: !Platform.isWindows);

  testWidgets('Minimum window keeps the close actions and replace panel usable', (t) async {
    await startApp(t, const MarkdownApp());
    await t.binding.setSurfaceSize(const Size(396, 250));
    await t.enterText(find.byType(TextField), 'draft');
    await ctrl(t, LogicalKeyboardKey.keyH);
    expect(find.widgetWithText(TextField, '替换为'), findsOneWidget);
    final replaceAll = find.text('全部替换');
    await t.ensureVisible(replaceAll); await t.pumpAndSettle();
    expect(replaceAll.hitTestable(), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape); await t.pumpAndSettle();
    final page = t.state(find.byType(EditorPage)) as WindowListener;
    final methods = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, (call) async {methods.add(call.method); return null;});
    for (final choice in ['取消', '不保存']) {
      page.onWindowClose(); await t.pumpAndSettle();
      for (final label in ['取消','不保存','保存']) {
        final button = find.ancestor(of:find.text(label), matching:find.byWidgetPredicate((w) => w is ButtonStyleButton)).first;
        final rect = t.getRect(button);
        expect(rect.top, greaterThanOrEqualTo(0)); expect(rect.bottom, lessThanOrEqualTo(250));
        expect(rect.left, greaterThanOrEqualTo(0)); expect(rect.right, lessThanOrEqualTo(396));
        expect(button.hitTestable(), findsOneWidget);
      }
      await t.tap(find.text(choice)); await t.pumpAndSettle();
      expect(methods.contains('close'), choice == '不保存');
    }
    expect(t.takeException(), isNull);
  }, skip: !Platform.isWindows);

  for (final outcome in ['saved', 'failure', 'edited']) {
    testWidgets('Close rechecks snapshot after save: $outcome', (tester) async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final reply = Completer<Object?>();
      const storage = MethodChannel('h2readmd/storage');
      final saves = <String>[];
      messenger.setMockMethodCallHandler(storage, (call) async {
        saves.add(call.method);
        return reply.future;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(storage, null));
      const path = r'C:\docs\close.md';
      await startApp(tester, const MarkdownApp(initialPath: path, initialVersion: 'opened'));
      await tester.binding.setSurfaceSize(const Size(396, 250));
      final controller = tester.widget<TextField>(find.byType(TextField)).controller!;
      controller.text = 'draft';
      await tester.pumpAndSettle();
      final methods = <String>[];
      messenger.setMockMethodCallHandler(windowChannel, (call) async {
        methods.add(call.method);
        return null;
      });
      (tester.state(find.byType(EditorPage)) as WindowListener).onWindowClose();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      expect(saves, ['save']);
      if (outcome == 'edited') controller.text = 'newer draft';
      if (outcome == 'failure') {
        reply.completeError(PlatformException(code: 'save_failed', message: '只读文件'));
      } else {
        reply.complete({'path': path, 'version': 'saved'});
      }
      await tester.pumpAndSettle();
      expect(methods.contains('close'), outcome == 'saved');
      expect(methods.contains('setPreventClose'), outcome == 'saved');
      expect(controller.text, outcome == 'edited' ? 'newer draft' : 'draft');
      await tester.pumpWidget(const SizedBox.shrink());
    }, skip: !Platform.isWindows);
  }

  testWidgets('A clean buffer becomes unsaved when its disk baseline is lost', (tester) async {
    const channel = MethodChannel('h2readmd/storage');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'document_conflict', message: '原路径不存在');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await startApp(tester, const MarkdownApp(initialPath: r'C:\docs\lost.md', initialVersion: 'old'));
    await tester.tap(find.byTooltip('保存 (Ctrl+S)'));
    await tester.pumpAndSettle();
    expect(nativeTitles.last, '*lost.md - H2 Readmd');
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);

  for (final newDocument in [false, true]) {
    testWidgets('Ctrl+S saves ${newDocument ? "new" : "opened"} document with editor focus',
        (tester) async {
      const path = r'C:\Documents\中文 文档.md';
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('h2readmd/storage'), (call) async {
        calls.add(call);
        return {'path': path, 'version': 'saved-${calls.length}'};
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('h2readmd/storage'), null));
      await startApp(tester, MarkdownApp(initialPath: newDocument ? null : path, initialVersion: newDocument ? null : 'opened'));
      for (final text in ['首次保存', '再次保存']) {
        await tester.enterText(find.byType(TextField), text);
        await tester.pumpAndSettle();
        expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);
        expect(nativeTitles.last, startsWith('*'));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(calls.length, text == '首次保存' ? 1 : 2);
        final call = calls.last;
        expect(call.method, newDocument && calls.length == 1 ? 'saveAs' : 'save');
        final arguments = call.arguments as Map;
        expect(utf8.decode(arguments['bytes'] as List<int>), text);
        expect(arguments['path'], newDocument && calls.length == 1 ? '' : path);
        expect(arguments['version'], calls.length == 2 ? 'saved-1' : newDocument ? '' : 'opened');
        expect(nativeTitles.last, '中文 文档.md - H2 Readmd');
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }, skip: !Platform.isWindows);
  }

  testWidgets('Selection updates keep the preview and report IME caret geometry', (tester) async {
    const input = MethodChannel('h2readmd/desktop_input');
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(input, (call) async { calls.add(call); return null; });
    addTearDown(() => messenger.setMockMethodCallHandler(input, null));
    await startApp(tester, const MarkdownApp(initialText: '中文输入'));
    final field = find.byType(TextField);
    await tester.showKeyboard(field);
    await tester.pumpAndSettle();
    final sliver = find.byType(SliverGptMarkdown);
    final before = tester.widget(sliver);
    final controller = tester.widget<TextField>(field).controller!;
    calls.clear();
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '中文输入', selection: TextSelection(baseOffset: 1, extentOffset: 3)));
    await tester.pump();
    expect(controller.selection, const TextSelection(baseOffset: 1, extentOffset: 3));
    expect(tester.widget(sliver), same(before));
    void expectCaret(int offset) {
      final render = tester.state<EditableTextState>(find.byType(EditableText)).renderEditable;
      final local = render.getLocalRectForCaret(TextPosition(offset: offset)).bottomLeft;
      final expected = render.localToGlobal(local) * tester.view.devicePixelRatio;
      expect(calls.lastWhere((call) => call.method == 'caret').arguments, [expected.dx, expected.dy]);
    }
    expectCaret(3);
    const composing = TextEditingValue(text: '中文拼音',
        selection: TextSelection.collapsed(offset: 4), composing: TextRange(start: 2, end: 4));
    tester.testTextInput.updateEditingValue(composing);
    await tester.pump();
    expect(controller.value, composing);
    expectCaret(4);
    calls.clear();
    final moved = composing.copyWith(selection: const TextSelection.collapsed(offset: 2));
    tester.testTextInput.updateEditingValue(moved);
    await tester.pump();
    expect(controller.value, moved);
    expectCaret(2);
    tester.testTextInput.updateEditingValue(moved.copyWith(composing: TextRange.empty));
    await tester.pump();
    expect(controller.value.composing, TextRange.empty);
    expect(tester.widget<SliverGptMarkdown>(sliver).data, composing.text);
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);

  testWidgets('Hidden preview retains its text and viewport until shown', (tester) async {
    final text = List.generate(120, (i) => '第 $i 段').join('\n\n');
    await startApp(tester, MarkdownApp(initialText: text));
    final sliver = find.byType(SliverGptMarkdown, skipOffstage: false);
    final preview = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
    final position = preview.position;
    preview.jumpTo(400);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    final hidden = tester.widget(sliver);
    final controller = tester.widget<TextField>(find.byType(TextField)).controller!;
    for (final tail in ['中', '中文', '中']) {
      controller.text = text + tail;
      await tester.pump();
      expect(tester.widget(sliver), same(hidden));
      expect(tester.widget<SliverGptMarkdown>(sliver).data, text);
    }
    await tester.tap(find.byTooltip('预览'));
    await tester.pump();
    expect(tester.widget<SliverGptMarkdown>(sliver).data, controller.text);
    await tester.pumpAndSettle();
    expect(preview.position, same(position));
    expect(preview.offset, closeTo(400, 1));
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);

  testWidgets('Hidden preview search tracks source edits and reveals the latest hit', (tester) async {
    await startApp(tester, const MarkdownApp(initialText: '目标'));
    final doc = tester.widget<TextField>(find.byType(TextField)).controller!;
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查找'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '查找内容'), '目标');
    await tester.pumpAndSettle();
    doc.text = ['目标', for (var i = 0; i < 110; i++) '段落 $i', '**末尾目标**'].join('\n\n');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('下一个'));
    await tester.pumpAndSettle();
    expect(find.text('2/2'), findsOneWidget);
    Iterable<PreviewFindPainter> painters() => tester.widgetList<CustomPaint>(
        find.byType(CustomPaint, skipOffstage: false)).map((w) => w.foregroundPainter)
        .whereType<PreviewFindPainter>();
    expect(painters(), isEmpty);
    await tester.tap(find.byTooltip('分栏'));
    await tester.pumpAndSettle();
    expect(find.text('2/2'), findsOneWidget);
    final painter = painters().single;
    expect(painter.currentGlyphBox(), isNotNull);
    expect(painter.scroll.offset, greaterThan(1000));
    expect(previewText('末尾目标').hitTestable(), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);

  testWidgets('View switches retain both viewport states and independent offsets',
      (tester) async {
    await startApp(tester, MarkdownApp(
      initialText: List.generate(200, (i) => 'Line $i').join('\n\n')));
    final editorFinder = find.byType(SingleChildScrollView, skipOffstage: false);
    final previewFinder = find.byType(CustomScrollView, skipOffstage: false);
    final editorController = tester.widget<SingleChildScrollView>(editorFinder).controller!;
    final previewController = tester.widget<CustomScrollView>(previewFinder).controller!;
    final editorPosition = editorController.position;
    final previewPosition = previewController.position;
    final editableState = tester.state<EditableTextState>(
      find.byType(EditableText, skipOffstage: false));
    editorController.jumpTo(350);
    previewController.jumpTo(600);
    await tester.pumpAndSettle();
    for (final mode in ['编辑', '分栏', '预览', '分栏', '编辑', '分栏', '预览', '编辑']) {
      await tester.tap(find.byTooltip(mode));
      await tester.pumpAndSettle();
      expect(editorController.position, same(editorPosition));
      expect(previewController.position, same(previewPosition));
      expect(tester.state<EditableTextState>(
        find.byType(EditableText, skipOffstage: false)), same(editableState));
      expect(editorController.offset, closeTo(350, 1));
      expect(previewController.offset, closeTo(600, 1));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);

  testWidgets('Windows body and nested paragraphs keep stable line metrics at 225%', (t) async {
    t.view.devicePixelRatio = 2.25;
    addTearDown(t.view.resetDevicePixelRatio);
    await startApp(t, const MarkdownApp());
    final field = find.byType(TextField);
    for (final template in [
      '@', 'Hello@', '好好好@', '第一行\n111\n@',
      '- 111好好好\n@', '1. 第一行\n@', '- [ ] 第一行\n@',
      '- 父项\n  - @', '- 父项\n  @\n  - 子项',
      '> @', '> > @', '**@**', '*@*', '~~@~~', '[@](https://example.org)',
    ]) {
      double? original;
      for (final sample in ['123', '123好好好']) {
        final source = template.replaceFirst('@', sample);
        await t.enterText(field, source);
        await t.pumpAndSettle();
        final editor = t.state<EditableTextState>(find.byType(EditableText)).renderEditable;
        final paragraph = find.descendant(of: find.byType(SliverGptMarkdown),
            matching: find.byWidgetPredicate((w) => w is RichText &&
                w.text.toPlainText().contains(sample)));
        final preview = t.renderObject<RenderParagraph>(paragraph);
        final strut = preview.strutStyle!;
        expect(strut.forceStrutHeight, isTrue, reason: source);
        expect(strut.fontFamily, editor.strutStyle!.fontFamily);
        expect(strut.fontSize, editor.strutStyle!.fontSize);
        expect(strut.height, editor.strutStyle!.height);
        final painter = TextPainter(text: preview.text, textDirection: TextDirection.ltr,
            strutStyle: strut)..layout(maxWidth: preview.size.width);
        final lines = painter.computeLineMetrics();
        final y = preview.localToGlobal(Offset(0, lines.last.baseline)).dy;
        painter.dispose();
        expect(preview.size.height, closeTo(editor.preferredLineHeight * lines.length, .01));
        original ??= y;
        expect(y, closeTo(original, .01), reason: source);
        if (source == preview.text.toPlainText()) {
          final input = TextPainter(text: editor.text, textDirection: TextDirection.ltr,
              strutStyle: editor.strutStyle)..layout(maxWidth: editor.size.width);
          final baseline = input.computeLineMetrics().last.baseline;
          input.dispose();
          expect(y, closeTo(editor.localToGlobal(Offset(0, baseline)).dy, .01));
        }
      }
    }
  }, skip: !Platform.isWindows);

  testWidgets('Split scrollbars share the same panel-edge margin after drag and DPI changes', (t) async {
    await startApp(t, MarkdownApp(initialText: List.filled(180,'段落').join('\n\n')));
    addTearDown(t.view.resetDevicePixelRatio);
    for (final dpi in [1.0,1.5,2.25]) {
      t.view.devicePixelRatio = dpi;
      for (final width in [440.0,920.0]) {
        await t.binding.setSurfaceSize(Size(width,350));
        await t.pumpAndSettle();
        final divider = find.byType(VerticalDivider);
        for (final dx in [0.0,60.0,-120.0]) {
          if (dx != 0) await t.drag(divider,Offset(dx,0));
          await t.pumpAndSettle();
          final bars = find.byType(Scrollbar).evaluate().where((e) =>
            ScrollbarTheme.of(e).crossAxisMargin != null).toList()
            ..sort((a,b)=>t.getTopLeft(find.byWidget(a.widget)).dx.compareTo(t.getTopLeft(find.byWidget(b.widget)).dx));
          expect(bars,hasLength(2));
          double thumbRight(Element e) => t.getRect(find.byWidget(e.widget)).right - ScrollbarTheme.of(e).crossAxisMargin!;
          expect(t.getCenter(divider).dx - t.widget<VerticalDivider>(divider).thickness! / 2 - thumbRight(bars.first),closeTo(8,.01));
          expect(width-thumbRight(bars.last),closeTo(8,.01));
        }
      }
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows), skip: !Platform.isWindows);

  testWidgets('Windows editor exposes first and last lines after resize',
      (tester) async {
    final source = List.generate(160, (i) => '第 $i 行：长文档换行测试 ' * 5).join('\n');
    await startApp(tester, MarkdownApp(initialText: source));
    for (final mode in ['分栏', '编辑']) {
      await tester.tap(find.byTooltip(mode));
      await tester.pumpAndSettle();
      for (final size in [const Size(1200, 800), const Size(900, 500)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpAndSettle();
        final viewportFinder = find.byWidgetPredicate((widget) =>
            widget is SingleChildScrollView && widget.controller != null);
        expect(viewportFinder, findsOneWidget);
        final viewport = tester.widget<SingleChildScrollView>(viewportFinder);
        final controller = viewport.controller!;
        expect(controller.positions.length, 1);
        expect(controller.position.maxScrollExtent, greaterThan(0));
        final editable = tester.state<EditableTextState>(find.byType(EditableText)).renderEditable;
        final bounds = tester.getRect(viewportFinder);
        final scrollbarFinder = find.ancestor(
            of: viewportFinder, matching: find.byType(Scrollbar));
        expect(tester.getRect(scrollbarFinder), bounds);

        controller.jumpTo(controller.position.maxScrollExtent);
        await tester.pump();
        final last = editable.getLocalRectForCaret(TextPosition(offset: source.length));
        final lastBottom = editable.localToGlobal(last.bottomRight).dy;
        expect(lastBottom, lessThanOrEqualTo(bounds.bottom - 18));
        expect(lastBottom, greaterThan(bounds.top));

        controller.jumpTo(0);
        await tester.pump();
        final first = editable.getLocalRectForCaret(const TextPosition(offset: 0));
        expect(editable.localToGlobal(first.topLeft).dy,
            greaterThanOrEqualTo(bounds.top - 1));
        expect(tester.takeException(), isNull);
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isWindows);

  testWidgets('Initial document starts saved and renders Markdown',
      (tester) async {
    const source = '**初始文档**';
    await startApp(
        tester,
        MarkdownApp(
          initialPath: File('protocol.md').absolute.path,
          initialText: source,
        ));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        source);
    expect(find.text('protocol.md'), Platform.isWindows ? findsNothing : findsOneWidget);
    if (Platform.isWindows) {
      expect(nativeTitles.last, 'protocol.md - H2 Readmd');
    }
    expect(previewText('初始文档'), findsWidgets);
    expect(previewText('**初始文档**'), findsNothing);

    await tester.enterText(find.byType(TextField), '$source\n修改');
    await tester.pumpAndSettle();
    expect(find.text('*protocol.md'), Platform.isWindows ? findsNothing : findsOneWidget);
    if (Platform.isWindows) {
      expect(nativeTitles.last, '*protocol.md - H2 Readmd');
    }

    await tester.enterText(find.byType(TextField), source);
    await tester.pumpAndSettle();
    expect(find.text('protocol.md'), Platform.isWindows ? findsNothing : findsOneWidget);
    expect(find.text('*protocol.md'), findsNothing);
    if (Platform.isWindows) {
      expect(nativeTitles.last, 'protocol.md - H2 Readmd');
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
