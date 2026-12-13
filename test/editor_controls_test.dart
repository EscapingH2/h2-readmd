import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_reader/editor_controls.dart';
import 'package:markdown_reader/editor_ui_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Every bundled Lucide icon decodes', () async {
    for (final symbol in EditorSymbol.values) {
      final data = await SvgAssetLoader('assets/lucide/${symbol.asset}.svg')
          .loadBytes(null);
      expect(data.lengthInBytes, greaterThan(0), reason: symbol.asset);
    }
  });
  for (final brightness in Brightness.values) {
    testWidgets('Checkbox toggles immediately by keyboard in $brightness', (t) async {
      var checked = false;
      await t.pumpWidget(MaterialApp(
        theme: editorTheme(brightness, 'Segoe UI', const []),
        home: Scaffold(body: StatefulBuilder(builder: (_, update) =>
          EditorCheckbox(value: checked, label: '优先使用相对路径',
              onChanged: (v) => update(() => checked = v)))),
      ));
      await t.pumpAndSettle();
      final box = find.byType(EditorCheckbox);
      expect(t.getSize(box), const Size.square(40));
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      for (final expected in [true, false]) {
        await t.sendKeyEvent(LogicalKeyboardKey.space);
        await t.pump();
        expect(checked, expected);
        final mark = find.descendant(of: box, matching: find.byType(Opacity));
        expect(t.widget<Opacity>(mark).opacity, expected ? 1 : 0);
        expect(find.descendant(of: box, matching: find.byType(InkWell)), findsNothing);
      }
    });
    testWidgets('Shared button state colors and geometry in ${brightness.name}',
        (t) async {
      await t.pumpWidget(MaterialApp(
          theme: editorTheme(brightness, 'Segoe UI', const []),
          home: Scaffold(
              body: Center(
                  child: EditorAction(
                      tip: '区分大小写',
                      onPressed: () {},
                      selected: true,
                      child: const Text('Aa'))))));
      final action = find.byType(IconButton);
      final style = t.widget<IconButton>(action).style!;
      expect(style.splashFactory, NoSplash.splashFactory);
      expect(style.animationDuration, Duration.zero);
      expect(
          style.backgroundColor!
              .resolve({WidgetState.selected, WidgetState.pressed}),
          isNot(style.backgroundColor!.resolve({WidgetState.selected})));
      expect(t.getSize(action).width, inInclusiveRange(32, 36));
      expect(style.backgroundColor!.resolve({WidgetState.selected}),
          isNot(style.backgroundColor!.resolve({})));
      expect(style.overlayColor!.resolve({WidgetState.hovered}),
          Colors.transparent);
      expect(style.overlayColor!.resolve({WidgetState.pressed}),
          Colors.transparent);
      expect(style.side!.resolve({WidgetState.focused})!.color,
          isNot(Colors.transparent));
      expect(style.iconColor!.resolve({WidgetState.disabled}),
          isNot(style.iconColor!.resolve({})));
      expect((style.shape!.resolve({}) as RoundedRectangleBorder).borderRadius,
          EditorUi.radius);
    });
  }
}
