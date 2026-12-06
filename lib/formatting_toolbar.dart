import 'dart:async';
import 'package:flutter/material.dart';
import 'markdown_formatting.dart';

typedef FormatTarget = ({int revision, TextEditingValue value});

class FormattingSession extends ValueNotifier<FormatStatus> {
  FormattingSession(this.editor)
      : super((active: 0, enabled: 0, reason: null)) {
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
        ? _format.status(target.value)
        : (active: 0, enabled: 0, reason: '预览模式为只读');
  }

  TextEditingValue? execute(InlineFormat f, FormatTarget captured) {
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
  String get glyph => switch (this) {
        InlineFormat.bold => 'B',
        InlineFormat.italic => 'I',
        InlineFormat.strike => 'S',
        InlineFormat.code => '<>',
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
  final void Function(InlineFormat, FormatTarget) onCommand;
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
        final count = (box.maxWidth / slot).floor();
        final visible = count >= 4
            ? 4
            : count >= 3
                ? 2
                : count >= 2
                    ? 1
                    : 0;
        return ValueListenableBuilder<FormatStatus>(
          valueListenable: session,
          builder: (context, state, _) {
            final scheme = Theme.of(context).colorScheme;
            bool enabled(InlineFormat f) => state.enabled & f.bit != 0;
            bool active(InlineFormat f) => state.active & f.bit != 0;
            String tip(InlineFormat f) => [
                  f.hint,
                  if (f == InlineFormat.bold) 'Ctrl+B',
                  if (f == InlineFormat.italic) 'Ctrl+I',
                  if (!enabled(f)) state.reason ?? protectedFormat,
                ].join('  ');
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
                                height: 40,
                                child: IconButton(
                                  iconSize: 20,
                                  padding: EdgeInsets.zero,
                                  tooltip: tip(f),
                                  isSelected: active(f),
                                  icon: ExcludeSemantics(
                                      child: Text(f.glyph,
                                          style: TextStyle(
                                            fontSize: 18,
                                            height: 1,
                                            fontFamily: f == InlineFormat.italic
                                                ? 'Georgia'
                                                : 'Segoe UI',
                                            fontWeight: f == InlineFormat.bold
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                            fontStyle: f == InlineFormat.italic
                                                ? FontStyle.italic
                                                : FontStyle.normal,
                                            decoration: f == InlineFormat.strike
                                                ? TextDecoration.lineThrough
                                                : null,
                                            color: enabled(f)
                                                ? scheme.onSurface
                                                : Theme.of(context)
                                                    .disabledColor,
                                          ))),
                                  style: ButtonStyle(
                                      backgroundColor:
                                          WidgetStateProperty.resolveWith((s) =>
                                              s.contains(WidgetState.selected)
                                                  ? scheme.secondaryContainer
                                                  : null)),
                                  onPressed: enabled(f)
                                      ? () => widget.onCommand(f, _takeTarget())
                                      : null,
                                )),
                          if (visible < InlineFormat.values.length)
                            SizedBox(
                                width: slot,
                                height: 40,
                                child: PopupMenuButton<InlineFormat>(
                                  tooltip: state.reason == null
                                      ? '格式'
                                      : '格式 · ${state.reason}',
                                  icon: Text('格式',
                                      style: TextStyle(
                                          fontSize: 13,
                                          color: state.enabled != 0
                                              ? scheme.onSurface
                                              : Theme.of(context)
                                                  .disabledColor)),
                                  padding: EdgeInsets.zero,
                                  requestFocus: false,
                                  enabled: state.enabled != 0,
                                  itemBuilder: (_) {
                                    _menu = _takeTarget();
                                    return [
                                      for (final f
                                          in InlineFormat.values.skip(visible))
                                        CheckedPopupMenuItem(
                                            value: f,
                                            checked: active(f),
                                            enabled: enabled(f),
                                            child: Text(tip(f)))
                                    ];
                                  },
                                  onSelected: (f) {
                                    final target = _menu;
                                    _menu = null;
                                    if (target != null) {
                                      widget.onCommand(f, target);
                                    }
                                  },
                                )),
                        ])));
          },
        );
      });
}
