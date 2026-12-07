import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_reader/editor_controls.dart';
import 'package:markdown_reader/editor_menu.dart';
import 'package:markdown_reader/editor_ui_theme.dart';

const canvas = Color(0xff888888);

Future<int> pixel(WidgetTester t, GlobalKey key, int x, int y) async {
  final render =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = render.toImageSync();
  try {
    final data = (await t
        .runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
    return data.getUint8((y * image.width + x) * 4);
  } finally {
    image.dispose();
  }
}

Future<void> mount(
    WidgetTester t, Brightness brightness, GlobalKey key, Widget widget) async {
  await t.pumpWidget(MaterialApp(
      theme: editorTheme(brightness, 'Segoe UI', const []),
      home: Scaffold(
          body: Center(
              child: RepaintBoundary(
                  key: key,
                  child: ColoredBox(color: canvas, child: widget))))));
}

void main() {
  testWidgets(
      'Dropdown fades in 90 ms and out in 60 ms without consuming the outside tap',
      (t) async {
    int presses = 0;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Row(children: [
      EditorMenu(
          tip: '菜单',
          face: const Text('选'),
          enabled: true,
          width: 34,
          items: (_) =>
              [EditorMenuItem(onPressed: () {}, child: const Text('菜单项'))]),
      EditorAction(
          tip: '其他按钮', onPressed: () => presses++, child: const SizedBox()),
    ]))));
    final item = find.text('菜单项');
    double opacity() => t
        .widgetList<FadeTransition>(
            find.ancestor(of: item, matching: find.byType(FadeTransition)))
        .first
        .opacity
        .value;
    await t.tap(find.byTooltip('菜单'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 45));
    expect(opacity(), closeTo(.5, .02));
    await t.pump(const Duration(milliseconds: 45));
    expect(opacity(), 1);
    await t.tap(find.byTooltip('其他按钮'));
    expect(presses, 1);
    await t.pump();
    await t.pump(const Duration(milliseconds: 30));
    expect(opacity(), closeTo(.5, .02));
    await t.pump(const Duration(milliseconds: 30));
    expect(opacity(), 0);
    await t.pump(const Duration(milliseconds: 16));
    await t.pump();
    expect(item, findsNothing);
    expect(presses, 1);
  });
  for (final brightness in Brightness.values) {
    final dark = brightness == Brightness.dark;
    final hover = dark ? 0x48 : 0xc6;
    final press = dark ? 0x58 : 0xb0;
    final active = dark ? 0x38 : 0xda;
    testWidgets(
        'Stationary pointer across both toggle directions in ${brightness.name}',
        (t) async {
      var selected = false;
      final boundary = GlobalKey();
      await mount(
          t,
          brightness,
          boundary,
          StatefulBuilder(
              builder: (context, setState) => SizedBox.square(
                  dimension: 34,
                  child: EditorAction(
                      tip: '测试',
                      selected: selected,
                      onPressed: () => setState(() => selected = !selected),
                      child: const SizedBox.square(dimension: 12)))));
      Future<int> background() => pixel(t, boundary, 10, 17);
      expect(await background(), 0x88);
      final center = t.getCenter(find.byType(EditorAction));
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      for (final nextSelected in [true, false]) {
        await mouse.moveTo(center);
        await t.pump();
        expect(await background(), hover);
        await mouse.down(center);
        await t.pump();
        expect(await background(), press);
        await mouse.up();
        await t.pump();
        expect(selected, nextSelected);
        expect(await background(), hover, reason: 'First frame after release');
        await t.pump(const Duration(milliseconds: 16));
        expect(await background(), hover);
        await t.pumpAndSettle();
        expect(await background(), hover);
        await mouse.moveTo(Offset.zero);
        await t.pump();
        expect(await background(), selected ? active : 0x88);
      }
      await mouse.removePointer();
    });

    testWidgets(
        'Split surface and independent hit targets in ${brightness.name}',
        (t) async {
      final boundary = GlobalKey();
      var selected = false;
      var choices = 0;
      await mount(
          t,
          brightness,
          boundary,
          StatefulBuilder(
              builder: (_, setState) => EditorSplitButton(
                  actionKey: const Key('main'),
                  symbol: EditorSymbol.task,
                  tip: '任务列表',
                  selected: selected,
                  onPressed: () => setState(() => selected = !selected),
                  menuTip: '任务状态',
                  menuEnabled: true,
                  items: (_) => [
                        EditorMenuItem(
                            onPressed: () => choices++,
                            child: const Text('设为未完成'))
                      ])));
      expect(t.getSize(find.byKey(boundary)), const Size(54, 34));
      final origin = t.getTopLeft(find.byKey(boundary));
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      expect(await pixel(t, boundary, 10, 0), 0x88);
      await mouse.moveTo(origin + const Offset(16, 17));
      await t.pump();
      expect(await pixel(t, boundary, 10, 0), hover,
          reason: 'Shared hover outline');
      expect(await pixel(t, boundary, 33, 2), hover,
          reason: 'Square interior seam');
      expect(await pixel(t, boundary, 35, 2), 0x88);
      await mouse.down(origin + const Offset(16, 17));
      await t.pump();
      expect(await pixel(t, boundary, 33, 2), press);
      expect(await pixel(t, boundary, 44, 0), press);
      await mouse.up();
      await t.pump();
      expect(selected, isTrue);
      expect(await pixel(t, boundary, 33, 2), hover);
      await mouse.moveTo(Offset.zero);
      await t.pump();
      expect(await pixel(t, boundary, 44, 0), active);
      final arrow = origin + const Offset(44, 17);
      await mouse.moveTo(arrow);
      await t.pump();
      expect(await pixel(t, boundary, 33, 2), active);
      expect(await pixel(t, boundary, 34, 2), hover);
      expect(await pixel(t, boundary, 10, 0), hover);
      expect(await pixel(t, boundary, 53, 0), 0x88,
          reason: 'Clipped outer corner');
      await mouse.down(arrow);
      await t.pump();
      expect(await pixel(t, boundary, 34, 2), press);
      expect(await pixel(t, boundary, 10, 0), press);
      await mouse.up();
      await t.pumpAndSettle();
      await t.tap(find.text('设为未完成'));
      await t.pumpAndSettle();
      expect(choices, 1);
      expect(selected, isTrue);
      await mouse.removePointer();
    });
  }
}
