import 'dart:async';
import 'package:flutter/material.dart';
import 'markdown_formatting.dart';
import 'editor_ui_theme.dart';
import 'editor_controls.dart';

typedef FormatTarget = ({int revision, TextEditingValue value});

typedef ToolbarStatus = ({
  FormatStatus inline,
  BlockStatus block,
  bool fenced,
  bool sectionEnabled
});
const _disabled = (
  fenced: false,
  sectionEnabled: false,
  inline: (active: 0, enabled: 0, reason: '预览模式为只读'),
  block: (
    heading: null,
    list: null,
    quote: false,
    hasTask: false,
    checked: null,
    reason: '预览模式为只读'
  ),
);

class FormattingSession extends ValueNotifier<ToolbarStatus> {
  FormattingSession(this.editor) : super(_disabled) {
    _previous = editor.value;
    editor.addListener(_changed);
    _refresh();
  }

  final TextEditingController editor;
  final _format = MarkdownFormatting();
  late TextEditingValue _previous;
  Timer? _refreshTimer;
  bool _visibleEditor = true;
  int _revision = 0;

  void setEditable(bool editable) {
    if (_visibleEditor == editable) return;
    _visibleEditor = editable;
    _revision++;
    _refresh();
  }

  FormatTarget get target {
    final v = editor.value;
    // A new empty field has no selection until its first focus.
    final value = v.text.isEmpty && !v.selection.isValid
        ? v.copyWith(selection: const TextSelection.collapsed(offset: 0))
        : v;
    return (revision: _revision, value: value);
  }

  void _changed() {
    final v = editor.value;
    final textChanged = !identical(v.text, _previous.text);
    _previous = v;
    _revision++;
    _format.invalidateTemplate(v);
    if (textChanged && v.composing.isCollapsed && _visibleEditor) {
      // Coalesce rapid input and key repeats; commands always recheck the
      // live snapshot synchronously, even while a refresh is pending.
      _refreshTimer ??= Timer(const Duration(milliseconds: 65), _refresh);
    } else {
      _refresh();
    }
  }

  void _refresh() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    value = _visibleEditor
        ? (
            fenced: _format.inClosedFence(target.value),
            sectionEnabled: target.value.selection.isValid &&
                target.value.composing.isCollapsed,
            inline: _format.status(target.value),
            block: _format.blockStatus(target.value)
          )
        : _disabled;
  }

  TextEditingValue? execute(FormatCommand f, FormatTarget captured) {
    if (!_visibleEditor || captured != target) return null;
    return _format.apply(captured.value, f);
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    editor.removeListener(_changed);
    super.dispose();
  }
}

extension FormatPresentation on InlineFormat {
  String get label => switch (this) {
        InlineFormat.bold => '加粗',
        InlineFormat.italic => '斜体',
        InlineFormat.strike => '删除线',
        InlineFormat.code => '行内代码',
      };
  String get hint => '$label  $marker文字$marker';
}

class FormattingToolbar extends StatefulWidget {
  const FormattingToolbar(
      {super.key,
      required this.session,
      required this.onCommand,
      required this.slot});
  final FormattingSession session;
  final void Function(FormatCommand, FormatTarget) onCommand;
  final double slot;

  @override
  State<FormattingToolbar> createState() => _FormattingToolbarState();
}

class _FormattingToolbarState extends State<FormattingToolbar> {
  FormatTarget? _pressed, _menu;
  FormattingSession get session => widget.session;
  double get slot => widget.slot;
  FormatTarget _takeTarget() {
    final target = _pressed ?? session.target;
    _pressed = null;
    return target;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const headingWidth = 78.0;
        const groupGap = 6.0;
        final groupWidth = EditorUi.target + EditorSplitButton.arrowWidth;
        final full = box.maxWidth >=
            headingWidth + slot * 8 + groupWidth * 2 + groupGap * 2;
        final showHeading =
            full || box.maxWidth >= headingWidth + groupGap + slot * 3;
        final count =
            ((box.maxWidth - (showHeading ? headingWidth + groupGap : 0)) /
                    slot)
                .floor();
        final visible = full || count >= 5
            ? 4
            : count >= 3
                ? 2
                : count >= 2
                    ? 1
                    : 0;
        return ValueListenableBuilder<ToolbarStatus>(
          valueListenable: session,
          builder: (context, toolbar, _) {
            final state = toolbar.inline, block = toolbar.block;
            final scheme = Theme.of(context).colorScheme;
            bool enabled(InlineFormat f) => state.enabled & f.bit != 0;
            bool active(InlineFormat f) => state.active & f.bit != 0;
            String tip(InlineFormat f) => [
                  f.hint,
                  if (f == InlineFormat.bold) 'Ctrl+B',
                  if (f == InlineFormat.italic) 'Ctrl+I',
                  if (!enabled(f)) state.reason ?? protectedFormat,
                ].join('  ');
            const labels = [
              '正文',
              '标题1',
              '标题2',
              '标题3',
              '标题4',
              '标题5',
              '标题6',
              '无序列表',
              '有序列表',
              '任务列表',
              '增加一级引用',
              '设为未完成',
              '设为已完成',
              '切换完成状态',
              '减少一级引用',
              '取消全部引用',
              '代码块',
              '分隔线'
            ];
            bool blockActive(BlockFormat f) => f == BlockFormat.codeBlock
                ? toolbar.fenced
                : f.heading
                    ? block.heading == f.index
                    : f == BlockFormat.quote
                        ? block.quote
                        : f == BlockFormat.checked
                            ? block.checked == true
                            : f == BlockFormat.unchecked
                                ? block.checked == false
                                : block.list == f;
            bool canBlock(BlockFormat f) => f.section
                ? toolbar.sectionEnabled
                : block.reason == null &&
                    (f != BlockFormat.toggle || block.hasTask);
            final outline = EditorUi.outline(context);
            bool canRun(FormatCommand f) =>
                f is InlineFormat ? enabled(f) : canBlock(f as BlockFormat);

            PopupMenuItemBuilder<FormatCommand> itemsFor(
                    List<FormatCommand> commands) =>
                (context) {
                  _menu = _takeTarget();
                  return [
                    for (final f in commands)
                      editorChoice(
                          f,
                          EditorChoiceFace(
                              f is InlineFormat
                                  ? tip(f)
                                  : labels[(f as BlockFormat).index],
                              selected: f is InlineFormat
                                  ? active(f)
                                  : blockActive(f as BlockFormat),
                              enabled: canRun(f)),
                          enabled: canRun(f))
                  ];
                };

            void choose(FormatCommand f) {
              final target = _menu;
              _menu = null;
              if (target != null) widget.onCommand(f, target);
            }

            String menuTip(String tip, bool available) => available
                ? tip
                : '$tip · ${block.reason ?? state.reason ?? protectedFormat}';

            Widget menu(String tooltip, Widget face, double width,
                List<FormatCommand> commands,
                {double height = EditorUi.target}) {
              final available = commands.any(canRun);
              return EditorMenu<FormatCommand>(
                  width: width,
                  height: height,
                  tip: menuTip(tooltip, available),
                  enabled: available,
                  face: DefaultTextStyle.merge(
                      style: TextStyle(
                          fontSize: 13,
                          color: available
                              ? scheme.onSurface
                              : Theme.of(context).disabledColor),
                      child: face),
                  items: itemsFor(commands),
                  onSelected: choose);
            }

            final headings = BlockFormat.values.take(7);
            const taskStates = [
              BlockFormat.unchecked,
              BlockFormat.checked,
              BlockFormat.toggle
            ];
            const quoteActions = [
              BlockFormat.decreaseQuote,
              BlockFormat.clearQuote
            ];
            Widget blockButton(BlockFormat f, EditorSymbol symbol) => SizedBox(
                width: slot,
                child: Center(
                    child: SizedBox.square(
                        dimension: EditorUi.target,
                        child: EditorAction(
                            buttonKey: ValueKey(f),
                            tip: canBlock(f)
                                ? labels[f.index]
                                : '${labels[f.index]} · ${block.reason ?? protectedFormat}',
                            selected: blockActive(f),
                            onPressed: canBlock(f)
                                ? () => widget.onCommand(f, _takeTarget())
                                : null,
                            child: EditorIcon(symbol)))));
            Widget splitButton(BlockFormat f, EditorSymbol symbol,
                    String tooltip, List<BlockFormat> actions) =>
                EditorSplitButton<FormatCommand>(
                  actionKey: ValueKey(f),
                  symbol: symbol,
                  tip: menuTip(labels[f.index], canBlock(f)),
                  selected: blockActive(f),
                  onPressed: canBlock(f)
                      ? () => widget.onCommand(f, _takeTarget())
                      : null,
                  menuTip: menuTip(tooltip, actions.any(canRun)),
                  menuEnabled: actions.any(canRun),
                  items: itemsFor(actions),
                  onSelected: choose,
                );
            return TextFieldTapRegion(
                child: Listener(
                    onPointerDown: (_) => _pressed = session.target,
                    onPointerCancel: (_) => _pressed = null,
                    onPointerUp: (_) =>
                        scheduleMicrotask(() => _pressed = null),
                    child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final f in InlineFormat.values.take(visible))
                            SizedBox(
                                width: slot,
                                child: Center(
                                    child: SizedBox.square(
                                        dimension: EditorUi.target,
                                        child: EditorAction(
                                            buttonKey: ValueKey(f),
                                            tip: tip(f),
                                            selected: active(f),
                                            onPressed: enabled(f)
                                                ? () => widget.onCommand(
                                                    f, _takeTarget())
                                                : null,
                                            child: EditorIcon(switch (f) {
                                              InlineFormat.bold =>
                                                EditorSymbol.bold,
                                              InlineFormat.italic =>
                                                EditorSymbol.italic,
                                              InlineFormat.strike =>
                                                EditorSymbol.strike,
                                              InlineFormat.code =>
                                                EditorSymbol.code,
                                            }))))),
                          if (showHeading) ...[
                            const SizedBox(width: groupGap),
                            Material(
                              color: scheme.surface,
                              shape: outline,
                              clipBehavior: Clip.antiAlias,
                              child: menu(
                                  '段落样式',
                                  EditorDropdownFace(block.heading == null
                                      ? ''
                                      : labels[block.heading!]),
                                  headingWidth,
                                  headings.toList(),
                                  height: EditorUi.target),
                            ),
                          ],
                          if (full) ...[
                            blockButton(
                                BlockFormat.bullet, EditorSymbol.bullet),
                            blockButton(
                                BlockFormat.ordered, EditorSymbol.ordered),
                            splitButton(BlockFormat.task, EditorSymbol.task,
                                '任务状态', taskStates),
                            splitButton(BlockFormat.quote, EditorSymbol.quote,
                                '引用选项', quoteActions),
                            const SizedBox(width: groupGap),
                            blockButton(
                                BlockFormat.codeBlock, EditorSymbol.block),
                            blockButton(BlockFormat.rule, EditorSymbol.rule),
                          ] else
                            menu('格式', const Center(child: Text('格式')), slot, [
                              ...InlineFormat.values.skip(visible),
                              if (!showHeading) ...headings,
                              BlockFormat.bullet,
                              BlockFormat.ordered,
                              BlockFormat.task,
                              ...taskStates,
                              BlockFormat.quote,
                              ...quoteActions,
                              BlockFormat.codeBlock,
                              BlockFormat.rule,
                            ]),
                        ])));
          },
        );
      });
}
