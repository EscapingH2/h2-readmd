import 'dart:ui' show PointerDeviceKind;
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
      expect(t.getSize(box).height, 40);
      expect(t.getRect(box).right, t.getRect(find.text('优先使用相对路径')).right);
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
    testWidgets('Checkbox label shares hover, semantics and one click in $brightness', (t) async {
      var taps = 0;
      await t.pumpWidget(MaterialApp(
        theme: editorTheme(brightness, 'Segoe UI', const []),
        home: Scaffold(body: Center(child: EditorCheckbox(value: false,
            label: '相对路径', onChanged: (_) => taps++))),
      ));
      await t.pumpAndSettle();
      final box = find.byType(EditorCheckbox);
      final label = find.text('相对路径');
      final mark = find.descendant(of: box, matching: find.byType(Container));
      Color edge() => ((t.widget<Container>(mark).decoration! as BoxDecoration)
          .border! as Border).top.color;
      final normal = edge();
      final color = t.widget<Text>(label).style!.color;
      expect(t.getSemantics(box).label, '相对路径');
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      final pos = t.getCenter(label);
      await mouse.moveTo(pos);
      await t.pump();
      final hover = edge();
      expect(hover, isNot(normal));
      for (final point in [t.getCenter(mark), t.getTopLeft(label) + const Offset(-4, 4), pos]) {
        await mouse.moveTo(point);
        await t.pump();
        expect(edge(), hover);
        expect(t.widget<Text>(label).style!.color, color);
      }
      await mouse.down(pos);
      await t.pump();
      await mouse.up();
      await t.pump();
      expect(taps, 1);
      await mouse.moveTo(t.getRect(box).centerRight + const Offset(5, 0));
      await t.pump();
      expect(edge(), normal);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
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
