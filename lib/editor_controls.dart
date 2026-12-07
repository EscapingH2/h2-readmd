import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'editor_ui_theme.dart';
import 'editor_menu.dart';

enum EditorSymbol {
  columns('columns-2'),
  edit('pencil'),
  preview('eye'),
  undo('undo-2'),
  redo('redo-2'),
  textGroup('type'),
  paragraphGroup('align-left'),
  blockGroup('blocks'),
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
class EditorSplitButton extends StatefulWidget {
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
  });

  static const arrowWidth = 20.0;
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
