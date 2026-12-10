import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'editor_controls.dart';
import 'editor_ui_theme.dart';
import 'markdown_formatting.dart';

class TablePicker extends StatefulWidget {
  const TablePicker(this.onPick, {super.key});
  final ValueChanged<MarkdownTable> onPick;

  @override
  State<TablePicker> createState() => _TablePickerState();
}

class _TablePickerState extends State<TablePicker> {
  int rows = 0, columns = 0;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return SizedBox(
        width: 140,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
              height: 24,
              child: Center(
                  child: Text(rows == 0 ? '插入表格' : '$rows × $columns',
                      style: Theme.of(context).textTheme.labelLarge))),
          for (var r = 1; r <= 7; r++)
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var c = 1; c <= 7; c++) _square(r, c, s),
            ]),
          const SizedBox(height: 6),
        ]));
  }

  Widget _square(int r, int c, ColorScheme s) {
    final active = r <= rows && c <= columns;
    void select() => setState(() {
          rows = r;
          columns = c;
        });
    return Semantics(
        label: '$r 行 $c 列',
        button: true,
        child: InkWell(
          key: ValueKey('pick-$r-$c'),
          onHover: (hover) {
            if (hover) select();
          },
          onFocusChange: (focus) {
            if (focus) select();
          },
          splashFactory: NoSplash.splashFactory,
          onTap: () {
            MenuController.maybeOf(context)?.close();
            widget.onPick(MarkdownTable.empty(r, c));
          },
          child: Container(
              width: 17,
              height: 17,
              margin: const EdgeInsets.all(.5),
              decoration: BoxDecoration(
                  border: Border.all(
                      color: active
                          ? Color.lerp(s.outlineVariant, s.onSurface, .45)!
                          : s.outlineVariant),
                  color: active ? s.surfaceContainerHighest : s.surface)),
        ));
  }
}

class TableEditorDialog extends StatefulWidget {
  const TableEditorDialog(this.initial, {super.key});
  final MarkdownTable initial;
  @override
  State<TableEditorDialog> createState() => _TableEditorDialogState();
}

class _TableEditorDialogState extends State<TableEditorDialog> {
  late final steps = [widget.initial];
  int current = 0;
  MarkdownTable get table => steps[current];
  bool byRow = false;
  int? anchor;
  Set<int> selected = {};
  int get count => byRow ? table.rows : table.columns;

  void select(bool row, int i) => setState(() {
        final keys = HardwareKeyboard.instance;
        if (byRow != row) {
          selected.clear();
          anchor = null;
        }
        byRow = row;
        if (keys.isShiftPressed && anchor != null) {
          selected = {
            for (var j = math.min(anchor!, i); j <= math.max(anchor!, i); j++) j
          };
        } else {
          if (!keys.isControlPressed) selected.clear();
          if (!selected.add(i)) selected.remove(i);
          anchor = i;
        }
      });

  void move(int delta) {
    if (current + delta < 0 || current + delta >= steps.length) return;
    setState(() {
      current += delta;
      selected.clear();
      anchor = null;
    });
  }

  void apply(MarkdownTable next, {Set<int>? selection}) {
    setState(() {
      steps.removeRange(current + 1, steps.length);
      steps.add(next);
      current++;
      if (selection != null) {
        selected = selection;
        anchor = selection.isEmpty ? null : selection.first;
      }
    });
  }

  Future<void> change(TableOperation op) async {
    final deleting = op == TableOperation.delete;
    if (deleting && table.hasContent(byRow, selected)) {
      final accepted = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                  scrollable: true,
                  insetPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  title: Text(byRow ? '删除行' : '删除列'),
                  content: Text(
                      '所选的 ${selected.length} ${byRow ? '行' : '列'}包含内容，确定删除？'),
                  actions: [
                    TextButton(
                        style: EditorUi.dialogButton(c),
                        onPressed: () => Navigator.pop(c, false),
                        child: const Text('取消')),
                    FilledButton(
                        style: EditorUi.dialogButton(c, primary: true),
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('删除')),
                  ]));
      if (!mounted || accepted != true) return;
    }
    final indices = selected.toList()..sort();
    apply(table.change(byRow, selected, op), selection: {
      if (!deleting)
        for (var i = 0; i < indices.length; i++)
          indices[i] + i + (op == TableOperation.after ? 1 : 0)
    });
  }

  Widget button(String tip, EditorSymbol icon, VoidCallback? action,
          {bool active = false}) =>
      SizedBox.square(
          dimension: EditorUi.target,
          child: EditorAction(
              tip: tip,
              onPressed: action,
              selected: active,
              child: EditorIcon(icon)));

  Widget align(String tip, EditorSymbol icon, ColumnAlignment value) {
    final active = selected.every((i) => table.alignment(i) == value);
    return button(tip, icon, () {
      if (!active) apply(table.align(selected, value));
    }, active: active);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () =>
              move(-1),
          const SingleActivator(LogicalKeyboardKey.keyY, control: true): () =>
              move(1),
          const SingleActivator(LogicalKeyboardKey.keyZ,
              control: true, shift: true): () => move(1),
        },
        child: Focus(
            autofocus: true,
            child: Dialog(
                insetPadding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: SizedBox(
                    // Size once on opening. Keep the controls stationary during edits.
                    width: (80.0 + 36 * widget.initial.columns)
                        .clamp(464.0, 520.0),
                    height:
                        (146.0 + 36 * widget.initial.rows).clamp(242.0, 400.0),
                    child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(children: [
                          Row(children: [
                            Expanded(
                                child: Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text('编辑表格',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                                Text('${table.rows} × ${table.columns}',
                                    style: TextStyle(
                                        color: scheme.onSurfaceVariant)),
                              ],
                            )),
                            // Reserve the same width even when a group is hidden.
                            // A long count must not reflow as selection changes.
                            if (selected.isNotEmpty && !byRow) ...[
                              align('左对齐', EditorSymbol.paragraphGroup,
                                  ColumnAlignment.left),
                              align('居中', EditorSymbol.alignCenter,
                                  ColumnAlignment.center),
                              align('右对齐', EditorSymbol.alignRight,
                                  ColumnAlignment.right),
                              const SizedBox(width: 6),
                            ] else
                              const SizedBox(width: 3 * EditorUi.target + 6),
                            if (selected.isNotEmpty) ...[
                              button(
                                  byRow ? '在上方插入行' : '在左侧插入列',
                                  byRow
                                      ? EditorSymbol.rowAbove
                                      : EditorSymbol.columnLeft,
                                  () => change(TableOperation.before)),
                              button(
                                  byRow ? '在下方插入行' : '在右侧插入列',
                                  byRow
                                      ? EditorSymbol.rowBelow
                                      : EditorSymbol.columnRight,
                                  () => change(TableOperation.after)),
                              button(
                                  byRow ? '删除行' : '删除列',
                                  EditorSymbol.trash,
                                  selected.length == count
                                      ? null
                                      : () => change(TableOperation.delete)),
                              const SizedBox(width: 8),
                            ] else
                              const SizedBox(width: 3 * EditorUi.target + 8),
                            button('撤销', EditorSymbol.undo,
                                current > 0 ? () => move(-1) : null),
                            button(
                                '重做',
                                EditorSymbol.redo,
                                current + 1 < steps.length
                                    ? () => move(1)
                                    : null),
                          ]),
                          const SizedBox(height: 6),
                          Expanded(
                              child: _StructureGrid(
                                  table, byRow, selected, select)),
                          const SizedBox(height: 6),
                          Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                TextButton(
                                    style: EditorUi.dialogButton(context),
                                    onPressed: () => Navigator.pop(context),
                                    child: const Text('取消')),
                                const SizedBox(width: 8),
                                FilledButton(
                                    style: EditorUi.dialogButton(context,
                                        primary: true),
                                    onPressed: () =>
                                        Navigator.pop(context, table),
                                    child: const Text('确定')),
                              ])
                        ]))))));
  }
}

class _StructureGrid extends StatefulWidget {
  const _StructureGrid(this.table, this.byRow, this.selected, this.select);
  final MarkdownTable table;
  final bool byRow;
  final Set<int> selected;
  final void Function(bool, int) select;
  @override
  State<_StructureGrid> createState() => _StructureGridState();
}

class _StructureGridState extends State<_StructureGrid> {
  static const side = 36.0;
  final x = ScrollController(), y = ScrollController();
  @override
  void dispose() {
    x.dispose();
    y.dispose();
    super.dispose();
  }

  // Fixed headers track the scrolled body. Build only the visible numbers.
  Widget headers(bool row) {
    final controller = row ? y : x;
    final count = row ? widget.table.rows : widget.table.columns;
    return LayoutBuilder(
        builder: (context, box) => AnimatedBuilder(
            animation: controller,
            builder: (context, child) {
              final offset = controller.hasClients ? controller.offset : 0.0;
              final first = math.max(0, (offset / side).floor());
              final limit = math.min(
                  count,
                  ((offset + (row ? box.maxHeight : box.maxWidth)) / side)
                      .ceil());
              return Stack(children: [
                for (var i = first; i < limit; i++)
                  Positioned(
                      left: row ? 0 : i * side - offset,
                      top: row ? i * side - offset : 0,
                      width: side,
                      height: side,
                      child: TextButton(
                        key: ValueKey('${row ? 'row' : 'column'}-$i'),
                        style: EditorUi.button(context,
                            selected: widget.byRow == row &&
                                widget.selected.contains(i)),
                        onPressed: () => widget.select(row, i),
                        child: Text('${i + 1}'),
                      ))
              ]);
            }));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    final table = widget.table;
    return Stack(children: [
      Positioned(
          top: 0, left: side, right: 0, height: side, child: headers(false)),
      Positioned(
          top: side, left: 0, bottom: 0, width: side, child: headers(true)),
      Positioned.fill(
          left: side,
          top: side,
          child: ScrollConfiguration(
              behavior:
                  ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: Scrollbar(
                  controller: x,
                  thumbVisibility: true,
                  notificationPredicate: (n) =>
                      n.metrics.axis == Axis.horizontal,
                  child: Scrollbar(
                      controller: y,
                      thumbVisibility: true,
                      notificationPredicate: (n) =>
                          n.metrics.axis == Axis.vertical,
                      child: SingleChildScrollView(
                          controller: y,
                          child: SingleChildScrollView(
                            controller: x,
                            scrollDirection: Axis.horizontal,
                            child: CustomPaint(
                                size: Size(
                                    table.columns * side, table.rows * side),
                                painter: _Cells(side, theme, widget.byRow,
                                    {...widget.selected})),
                          ))))))
    ]);
  }
}

class _Cells extends CustomPainter {
  _Cells(this.side, this.colors, this.rows, this.selected);
  final double side;
  final ColorScheme colors;
  final bool rows;
  final Set<int> selected;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = colors.surfaceContainerHighest;
    for (final i in selected) {
      canvas.drawRect(
          rows
              ? Rect.fromLTWH(0, i * side, size.width, side)
              : Rect.fromLTWH(i * side, 0, side, size.height),
          paint);
    }
    paint
      ..color = colors.outlineVariant
      ..strokeWidth = 1;
    // A stroke straddles its path. Keep the entire outline inside
    // the scrollable canvas, including at either scroll limit.
    paint.style = PaintingStyle.stroke;
    final bounds = (Offset.zero & size).deflate(paint.strokeWidth / 2);
    canvas.drawRect(bounds, paint);
    for (double x = side; x < size.width; x += side) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = side; y < size.height; y += side) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_Cells old) => true;
}
