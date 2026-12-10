import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_reader/markdown_formatting.dart';
import 'package:markdown_reader/link_dialog.dart';
import 'package:markdown_reader/table_editor.dart';

void main() {
  testWidgets('Dialog geometry stays fixed across window sizes and edit modes',
      (t) async {
    addTearDown(() => t.binding.setSurfaceSize(null));
    for (final size in [const Size(440, 258), const Size(1680, 920)]) {
      await t.binding.setSurfaceSize(size);
      for (final (title, height, dialog) in [
        for (final n in [2, 20])
          ('编辑表格', 242.0, TableEditorDialog(MarkdownTable.empty(n, n))),
        for (final image in [false, true])
          for (final editing in [false, true])
            (
              '${editing ? '编辑' : '插入'}${image ? '图片' : '超链接'}',
              188.0,
              LinkDialog(target: (
                range: TextRange.empty,
                label: '',
                address: editing ? 'a.png' : null
              ), image: image, document: null, pickFile: () async => null)
            ),
      ]) {
        await t.pumpWidget(MaterialApp(
            home:
                Scaffold(body: KeyedSubtree(key: UniqueKey(), child: dialog))));
        await t.pumpAndSettle();
        final surface = find
            .descendant(
                of: find.byType(Dialog),
                matching: find.byWidgetPredicate(
                    (w) => w is Material && w.type == MaterialType.card))
            .first;
        final rect = t.getRect(surface);
        expect(rect.size, Size(424, height));
        expect(rect.center, Offset(size.width / 2, size.height / 2));
        expect(t.getTopLeft(find.text(title)) - rect.topLeft,
            const Offset(16, 10));
        Rect button(String label) =>
            t.getRect(find.widgetWithText(TextButton, label));
        final ok = button(title.startsWith('插入') ? '插入' : '确定');
        expect(rect.bottomRight - ok.bottomRight, const Offset(16, 10));
        expect(ok.left - button('取消').right, 8);
        expect(t.takeException(), isNull);
      }
    }
  });
  testWidgets(
      'Table dimensions stay on the second line when adding a tenth column',
      (t) async {
    await t.binding.setSurfaceSize(const Size(440, 258));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: TableEditorDialog(MarkdownTable.empty(5, 9)))));
    final title = t.getRect(find.text('编辑表格'));
    final count = t.getTopLeft(find.text('5 × 9'));
    final grid = find.byKey(const ValueKey('column-0'));
    final gridPosition = t.getTopLeft(grid);
    expect(count.dx, title.left);
    expect(count.dy, greaterThanOrEqualTo(title.bottom));
    await t.tap(grid);
    await t.pumpAndSettle();
    final insert = find.byTooltip('在右侧插入列');
    final buttonPosition = t.getTopLeft(insert);
    await t.tap(insert);
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('5 × 10')), count);
    expect(t.getTopLeft(grid), gridPosition);
    expect(t.getTopLeft(insert), buttonPosition);
  });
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
