import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'editor_ui_theme.dart';

enum EditorSymbol {
  bold('bold'),
  italic('italic'),
  strike('strikethrough'),
  code('code'),
  bullet('list'),
  ordered('list-ordered'),
  task('list-checks'),
  quote('quote'),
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

class EditorSplitButton extends StatelessWidget {
  const EditorSplitButton(
      {super.key, required this.action, required this.menu});
  final Widget action, menu;
  @override
  Widget build(BuildContext context) => Material(
      color: Colors.transparent,
      shape: EditorUi.outline(context),
      clipBehavior: Clip.antiAlias,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        action,
        VerticalDivider(
            width: 1,
            thickness: 1,
            indent: 7,
            endIndent: 7,
            color: Theme.of(context).colorScheme.outlineVariant),
        menu
      ]));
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
      this.height = EditorUi.target});
  final String tip;
  final Widget face;
  final bool enabled;
  final PopupMenuItemBuilder<T> items;
  final ValueChanged<T> onSelected;
  final double width, height;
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
          style: EditorUi.button(context),
          icon: face,
          itemBuilder: items,
          onSelected: onSelected));
}

PopupMenuItem<T> editorChoice<T>(BuildContext context, T value, String label,
    {required bool selected, bool enabled = true}) {
  final scheme = Theme.of(context).colorScheme;
  final color = enabled ? scheme.onSurface : Theme.of(context).disabledColor;
  return PopupMenuItem<T>(
      value: value,
      enabled: enabled,
      height: EditorUi.menuItem,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Semantics(
          selected: selected,
          child: Container(
              height: EditorUi.target,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                  borderRadius: EditorUi.radius,
                  color: selected
                      ? scheme.secondaryContainer
                      : Colors.transparent),
              child: Row(children: [
                SizedBox(
                    width: 18,
                    child: selected
                        ? IconTheme(
                            data: IconThemeData(color: color),
                            child:
                                const EditorIcon(EditorSymbol.check, size: 16))
                        : null),
                const SizedBox(width: 6),
                Flexible(
                    child: Text(label,
                        style: TextStyle(color: color, fontSize: 13)))
              ]))));
}
