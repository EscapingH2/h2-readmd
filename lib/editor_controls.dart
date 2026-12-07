import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'editor_ui_theme.dart';

enum EditorSymbol {
  columns('columns-2'),
  edit('pencil'),
  preview('eye'),
  newFile('file-plus'),
  open('folder-open'),
  save('save'),
  more('ellipsis-vertical'),
  bold('bold'),
  italic('italic'),
  strike('strikethrough'),
  code('code'),
  bullet('list'),
  ordered('list-ordered'),
  task('list-checks'),
  quote('text-quote'),
  block('braces'),
  rule('minus'),
  up('chevron-up'),
  down('chevron-down'),
  close('x'),
  check('check');

  const EditorSymbol(this.asset);
  final String asset;
}

class EditorIcon extends StatelessWidget {
  const EditorIcon(this.symbol, {super.key, this.size = EditorUi.icon});
  final EditorSymbol symbol;
  final double size;
  @override
  Widget build(BuildContext context) =>
      SvgPicture.asset('assets/lucide/${symbol.asset}.svg',
          width: size,
          height: size,
          excludeFromSemantics: true,
          colorFilter: ColorFilter.mode(
              IconTheme.of(context).color ??
                  Theme.of(context).colorScheme.onSurface,
              BlendMode.srcIn));
}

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
class EditorSplitButton<T> extends StatefulWidget {
  const EditorSplitButton({
    super.key,
    required this.actionKey,
    required this.symbol,
    required this.tip,
    required this.selected,
    required this.onPressed,
    required this.menuTip,
    required this.menuEnabled,
    required this.items,
    required this.onSelected,
  });

  static const arrowWidth = 20.0;
  final Key actionKey;
  final EditorSymbol symbol;
  final String tip, menuTip;
  final bool selected, menuEnabled;
  final VoidCallback? onPressed;
  final PopupMenuItemBuilder<T> items;
  final ValueChanged<T> onSelected;

  @override
  State<EditorSplitButton<T>> createState() => _EditorSplitButtonState<T>();
}

class _EditorSplitButtonState<T> extends State<EditorSplitButton<T>> {
  bool hovered = false, focused = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = widget.onPressed != null || widget.menuEnabled;
    final edge = !enabled
        ? Colors.transparent
        : focused
            ? scheme.primary
            : hovered
                ? scheme.outline
                : Colors.transparent;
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
    return Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (value) => setState(() => focused = value),
        child: MouseRegion(
            onEnter: (_) => setState(() => hovered = true),
            onExit: (_) => setState(() => hovered = false),
            child: ClipRRect(
                borderRadius: EditorUi.radius,
                child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                        borderRadius: EditorUi.radius,
                        border: Border.all(color: edge)),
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
                                      style: segment(selected: widget.selected),
                                      onPressed: widget.onPressed,
                                      child: EditorIcon(widget.symbol))))),
                      EditorMenu<T>(
                          tip: widget.menuTip,
                          face: const EditorIcon(EditorSymbol.down, size: 14),
                          width: EditorSplitButton.arrowWidth,
                          enabled: widget.menuEnabled,
                          style: segment(),
                          items: widget.items,
                          onSelected: widget.onSelected),
                    ])))));
  }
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

class EditorMenu<T> extends StatelessWidget {
  const EditorMenu(
      {super.key,
      required this.tip,
      required this.face,
      required this.enabled,
      required this.items,
      required this.onSelected,
      required this.width,
      this.style,
      this.height = EditorUi.target});
  final String tip;
  final Widget face;
  final bool enabled;
  final PopupMenuItemBuilder<T> items;
  final ValueChanged<T> onSelected;
  final double width, height;
  final ButtonStyle? style;
  @override
  Widget build(BuildContext context) => SizedBox(
      width: width,
      height: height,
      child: PopupMenuButton<T>(
          tooltip: tip,
          enabled: enabled,
          requestFocus: false,
          position: PopupMenuPosition.under,
          offset: const Offset(0, 3),
          padding: EdgeInsets.zero,
          style: style ?? EditorUi.button(context),
          icon: face,
          itemBuilder: items,
          onSelected: onSelected));
}

PopupMenuItem<T> editorChoice<T>(T value, Widget face, {bool enabled = true}) =>
    PopupMenuItem<T>(
      value: value,
      enabled: enabled,
      height: EditorUi.menuItem,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: face,
    );

class EditorChoiceFace extends StatelessWidget {
  const EditorChoiceFace(this.label,
      {super.key, required this.selected, this.enabled = true});
  final String label;
  final bool selected, enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = enabled ? scheme.onSurface : Theme.of(context).disabledColor;
    return Semantics(
        selected: selected,
        child: Container(
            height: EditorUi.target,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
                borderRadius: EditorUi.radius,
                color:
                    selected ? scheme.secondaryContainer : Colors.transparent),
            child: Row(children: [
              SizedBox(
                  width: 18,
                  child: selected
                      ? IconTheme(
                          data: IconThemeData(color: color),
                          child: const EditorIcon(EditorSymbol.check, size: 16))
                      : null),
              const SizedBox(width: 6),
              Flexible(
                  child:
                      Text(label, style: TextStyle(color: color, fontSize: 13)))
            ])));
  }
}
