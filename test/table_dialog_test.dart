import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_reader/markdown_formatting.dart';
import 'package:markdown_reader/table_editor.dart';

void main() {
  for (final ratio in [1.0, 1.5, 2.25]) {
    testWidgets(
        'Table top controls stay aligned and borders remain inside at $ratio',
        (t) async {
      t.view.devicePixelRatio = ratio;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      for (final size in [const Size(440, 258), const Size(960, 600)]) {
        t.view.physicalSize = size * ratio;
        await t.pumpWidget(MaterialApp(
            home: Scaffold(
                body: TableEditorDialog(MarkdownTable.empty(16, 18),
                    key: ValueKey(size)))));
        await t.pumpAndSettle();
        Finder header(String key) => find.byKey(ValueKey(key));
        Rect button(String tip) => t.getRect(find.byTooltip(tip));
        final undo = button('撤销');
        final grid = t.getRect(header('column-0'));
        expect(find.textContaining('Shift'), findsNothing);
        expect(find.byTooltip('删除行'), findsNothing);
        expect(find.byTooltip('左对齐'), findsNothing);
        await t.tap(header('row-0'));
        await t.pumpAndSettle();
        final positions = ['在上方插入行', '在下方插入行', '删除行'].map(button).toList();
        await t.tap(header('column-0'));
        await t.pumpAndSettle();
        expect(['在左侧插入列', '在右侧插入列', '删除列'].map(button), positions);
        expect(button('撤销'), undo);
        expect(t.getRect(header('column-0')), grid);
        final controls = [
          '左对齐',
          '居中',
          '右对齐',
          '在左侧插入列',
          '在右侧插入列',
          '删除列',
          '撤销',
          '重做'
        ].map(button).toList();
        for (var i = 0; i < controls.length; i++) {
          expect(controls[i].center.dy, undo.center.dy);
          expect(controls[i].width, 34);
          if (i > 0) {
            expect(
                controls[i].left, greaterThanOrEqualTo(controls[i - 1].right));
          }
        }
        final canvas = find.byWidgetPredicate(
            (w) => w is CustomPaint && w.size == const Size(648, 576));
        void checkOutline() {
          expect(
              canvas,
              paints
                ..rect()
                ..rect(
                    rect: const Rect.fromLTRB(.5, .5, 647.5, 575.5),
                    style: PaintingStyle.stroke,
                    strokeWidth: 1));
        }

        checkOutline();
        for (final view in t.widgetList<SingleChildScrollView>(
            find.byType(SingleChildScrollView))) {
          view.controller!.jumpTo(view.controller!.position.maxScrollExtent);
        }
        await t.pumpAndSettle();
        checkOutline();
        expect(header('row-15').hitTestable(), findsOneWidget);
        expect(header('column-17').hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
      }
    });
  }
}
