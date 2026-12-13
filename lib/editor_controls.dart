import 'package:flutter/material.dart';
import 'editor_icons.dart';
export 'editor_icons.dart';
export 'editor_menu.dart' show EditorChoiceFace;
import 'editor_ui_theme.dart';
import 'editor_menu.dart';

class EditorAction extends StatelessWidget {
  const EditorAction(
      {super.key,
      required this.child,
      required this.tip,
      required this.onPressed,
      this.selected = false,
      this.buttonKey});
  final Widget child;
  final String tip;
  final VoidCallback? onPressed;
  final bool selected;
  final Key? buttonKey;
  @override
  Widget build(BuildContext context) => IconButton(
      key: buttonKey,
      tooltip: tip,
      style: EditorUi.button(context),
      isSelected: selected,
      onPressed: onPressed,
      icon: child);
}

/// A single clipped surface with separate command and menu hit targets.
class EditorSplitButton extends StatefulWidget {
  const EditorSplitButton({
    super.key,
    this.beforeOpen,
    required this.actionKey,
    required this.symbol,
    required this.tip,
    required this.selected,
    required this.onPressed,
    required this.menuTip,
    required this.menuEnabled,
    required this.items,
  });

  static const arrowWidth = 20.0;
  final void Function(VoidCallback)? beforeOpen;
  final Key actionKey;
  final EditorSymbol symbol;
  final String tip, menuTip;
  final bool selected, menuEnabled;
  final VoidCallback? onPressed;
  final EditorMenuItemsBuilder items;

  @override
  State<EditorSplitButton> createState() => _EditorSplitButtonState();
}

class _EditorSplitButtonState extends State<EditorSplitButton> {
  final mainStates = WidgetStatesController();
  final arrowStates = WidgetStatesController();

  @override
  void dispose() {
    mainStates.dispose();
    arrowStates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    ButtonStyle segment({bool selected = false}) =>
        EditorUi.button(context, selected: selected).copyWith(
          minimumSize: const WidgetStatePropertyAll(Size.zero),
          shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
          side: const WidgetStatePropertyAll(BorderSide.none),
          // Identify which half has keyboard focus within the shared outline.
          foregroundBuilder: (context, states, child) => states
                  .contains(WidgetState.focused)
              ? DecoratedBox(
                  decoration: BoxDecoration(
                      border:
                          Border(bottom: BorderSide(color: scheme.primary))),
                  child: child)
              : child!,
        );
    return ClipRRect(
        borderRadius: EditorUi.radius,
        child: CustomPaint(
            foregroundPainter: _SplitOutline(
                mainStates, arrowStates, widget.selected, scheme.brightness),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox.square(
                  dimension: EditorUi.target,
                  child: Tooltip(
                      message: widget.tip,
                      child: Semantics(
                          key: widget.actionKey,
                          selected: widget.selected,
                          enabled: widget.onPressed != null,
                          child: TextButton(
                              statesController: mainStates,
                              style: segment(selected: widget.selected),
                              onPressed: widget.onPressed,
                              child: EditorIcon(widget.symbol))))),
              EditorMenu(
                  beforeOpen: widget.beforeOpen,
                  statesController: arrowStates,
                  tip: widget.menuTip,
                  face: const EditorIcon(EditorSymbol.down, size: 14),
                  width: EditorSplitButton.arrowWidth,
                  enabled: widget.menuEnabled,
                  style: segment(),
                  items: widget.items),
            ])));
  }
}

/// Repaint the shared edge from the same live states as the two segment fills.
class _SplitOutline extends CustomPainter {
  _SplitOutline(this.main, this.arrow, this.selected, this.brightness)
      : super(repaint: Listenable.merge([main, arrow]));
  final WidgetStatesController main, arrow;
  final bool selected;
  final Brightness brightness;

  @override
  void paint(Canvas canvas, Size size) {
    final mainEnabled = !main.value.contains(WidgetState.disabled);
    final states = {
      if (mainEnabled) ...main.value,
      if (!arrow.value.contains(WidgetState.disabled)) ...arrow.value,
    };
    final color = EditorUi.buttonBackground(brightness, states,
        selected: selected && mainEnabled);
    if (color == Colors.transparent) return;
    final bounds = EditorUi.radius.toRRect(Offset.zero & size).deflate(.5);
    canvas.drawRRect(
        bounds,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = color);
  }

  @override
  bool shouldRepaint(_SplitOutline old) =>
      selected != old.selected ||
      brightness != old.brightness ||
      main != old.main ||
      arrow != old.arrow;
}

class EditorDropdownFace extends StatelessWidget {
  const EditorDropdownFace(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(left: 9, right: 7),
      child: Row(children: [
        Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.left,
                style: const TextStyle(fontSize: 13))),
        const EditorIcon(EditorSymbol.down, size: 14)
      ]));
}

PopupMenuItem<T> editorChoice<T>(T value, Widget face, {bool enabled = true}) =>
    PopupMenuItem<T>(
      value: value,
      enabled: enabled,
      height: EditorUi.menuItem,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: face,
    );

InputDecoration editorInputDecoration(BuildContext context, String hint) {
  final colors = Theme.of(context).colorScheme;
  final border = OutlineInputBorder(
      borderRadius: EditorUi.radius,
      borderSide: BorderSide(color: colors.outlineVariant));
  final focusedBorder = border.copyWith(
      borderSide: BorderSide(
          width: 1.5,
          color: Color.alphaBlend(colors.onSurfaceVariant.withValues(alpha: .5),
              colors.outlineVariant)));
  return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: colors.surface,
      border: border,
      enabledBorder: border,
      focusedBorder: focusedBorder,
      hintText: hint,
      contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8));
}

/// Static mark shared by read-only Markdown tasks and dialog toggles.
class EditorCheckbox extends StatefulWidget {
  const EditorCheckbox(
      {super.key,
      required this.value,
      this.onChanged,
      this.readOnly = false,
      this.label})
      : assert(!readOnly || onChanged == null);
  static const side = 18.0;
  final bool value;
  final bool readOnly;
  final String? label;
  final ValueChanged<bool>? onChanged;

  @override
  State<EditorCheckbox> createState() => _EditorCheckboxState();
}

class _EditorCheckboxState extends State<EditorCheckbox> {
  bool hovered = false;
  bool pressed = false;
  bool focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final enabled = widget.onChanged != null;
    final activeHover = enabled && (hovered || pressed);
    final ink = !enabled && !widget.readOnly
        ? theme.disabledColor
        : widget.value
            ? (activeHover ? colors.onSurfaceVariant : colors.onSurface)
            : (activeHover ? colors.onSurface : colors.onSurfaceVariant);
    final mark = Container(
      width: EditorCheckbox.side,
      height: EditorCheckbox.side,
      decoration: BoxDecoration(
          color: widget.value ? ink : Colors.transparent,
          border: Border.all(color: ink, width: 1.5),
          borderRadius: BorderRadius.circular(3),
          boxShadow: enabled && focused
              ? [
                  BoxShadow(color: colors.primary, spreadRadius: 3),
                  BoxShadow(color: colors.surface, spreadRadius: 2),
                ]
              : null),
      child: IconTheme(
          data: IconThemeData(color: colors.surface),
          child: Opacity(
              opacity: widget.value ? 1 : 0,
              child: const EditorIcon(EditorSymbol.check, size: 15))),
    );
    void toggle() => widget.onChanged?.call(!widget.value);
    return Semantics(
      container: true,
      label: widget.label,
      checked: widget.value,
      enabled: enabled,
      onTap: enabled ? toggle : null,
      child: widget.readOnly
          ? mark
          : FocusableActionDetector(
              enabled: enabled,
              mouseCursor:
                  enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
              onShowHoverHighlight: (v) => setState(() => hovered = v),
              onShowFocusHighlight: (v) => setState(() => focused = v),
              actions: {
                ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
                  toggle();
                  return null;
                })
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: enabled ? toggle : null,
                onTapDown: enabled ? (_) => setState(() => pressed = true) : null,
                onTapCancel: enabled ? () => setState(() => pressed = false) : null,
                onTapUp: enabled ? (_) => setState(() => pressed = false) : null,
                child: ExcludeSemantics(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 40),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      mark,
                      if (widget.label case final label?) ...[
                        const SizedBox(width: 8),
                        Flexible(child: Text(label, style: TextStyle(
                            color: enabled ? colors.onSurface : colors.onSurfaceVariant))),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
    );
  }
}
