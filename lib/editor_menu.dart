import 'dart:ui' show SemanticsRole;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'editor_ui_theme.dart';

/// Desktop dropdown. Only its panel participates in overlay hit testing.
class EditorMenu extends StatefulWidget {
  const EditorMenu(
      {super.key,
      required this.tip,
      required this.face,
      required this.enabled,
      required this.items,
      required this.width,
      this.style,
      this.statesController,
      this.height = EditorUi.target});

  final String tip;
  final Widget face;
  final bool enabled;
  // Built once per opening so command handlers retain the opening selection.
  final EditorMenuItemsBuilder items;
  final double width, height;
  final ButtonStyle? style;
  final WidgetStatesController? statesController;
  @override
  State<EditorMenu> createState() => _EditorMenuState();
}

typedef EditorMenuItemsBuilder = List<Widget> Function(BuildContext context);

class _EditorMenuState extends State<EditorMenu>
    with SingleTickerProviderStateMixin {
  final menu = MenuController();
  final scope = FocusScopeNode(debugLabel: 'Toolbar menu');
  late final fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 90),
      reverseDuration: const Duration(milliseconds: 60));
  FocusNode? previousFocus;
  List<Widget> entries = const [];

  void open(Offset? position, VoidCallback show) {
    setState(() => entries = widget.items(context));
    previousFocus = FocusManager.instance.primaryFocus;
    if (!menu.isOpen) show();
    fade.forward();
    FocusScope.of(context).requestFocus(scope);
  }

  void close(VoidCallback hide) {
    if (fade.status == AnimationStatus.reverse) return;
    if (scope.hasFocus &&
        previousFocus?.context?.mounted == true &&
        previousFocus!.canRequestFocus) {
      previousFocus!.requestFocus();
    }
    if (fade.isDismissed) {
      hide();
    } else {
      fade.reverse().then((_) {
        if (mounted) hide();
      });
    }
  }

  @override
  void dispose() {
    fade.dispose();
    scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawMenuAnchor(
      controller: menu,
      consumeOutsideTaps: false,
      onOpenRequested: open,
      onCloseRequested: close,
      onClose: () {
        entries = const [];
        previousFocus = null;
      },
      builder: (context, controller, _) => SizedBox(
          width: widget.width,
          height: widget.height,
          child: IconButton(
              tooltip: widget.tip,
              icon: widget.face,
              statesController: widget.statesController,
              style: widget.style ?? EditorUi.button(context),
              onPressed: !widget.enabled
                  ? null
                  : () {
                      if (controller.isOpen &&
                          fade.status != AnimationStatus.reverse) {
                        controller.close();
                      } else {
                        controller.open();
                      }
                    })),
      overlayBuilder: _overlay);

  Widget _overlay(BuildContext context, RawMenuOverlayInfo info) {
    final theme = Theme.of(context);
    final panel = Material(
      color: theme.colorScheme.surface,
      elevation: 3,
      shape: theme.popupMenuTheme.shape,
      clipBehavior: Clip.antiAlias,
      child: Semantics(
          role: SemanticsRole.menu,
          child: Shortcuts(
              shortcuts: const {
                SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
                SingleActivator(LogicalKeyboardKey.arrowDown):
                    NextFocusIntent(),
                SingleActivator(LogicalKeyboardKey.arrowUp):
                    PreviousFocusIntent(),
              },
              child: FocusScope(
                  node: scope,
                  child: IntrinsicWidth(
                    child: SingleChildScrollView(
                        padding: const EdgeInsets.all(4),
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: entries)),
                  )))),
    );
    return CustomSingleChildLayout(
      delegate: _PanelPosition(info.anchorRect),
      child: AnimatedBuilder(
          animation: fade,
          builder: (_, child) {
            final closing =
                fade.status == AnimationStatus.reverse || fade.isDismissed;
            return IgnorePointer(
                ignoring: closing,
                child: ExcludeFocus(
                    excluding: closing,
                    child: FadeTransition(opacity: fade, child: child)));
          },
          child: TapRegion(
              groupId: info.tapRegionGroupId,
              consumeOutsideTaps: false,
              onTapOutside: (_) => menu.close(),
              child: TextFieldTapRegion(child: panel))),
    );
  }
}

class EditorMenuItem extends StatelessWidget {
  const EditorMenuItem(
      {super.key, required this.child, required this.onPressed});
  final Widget child;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
      style: EditorUi.button(context).copyWith(
          alignment: Alignment.centerLeft,
          minimumSize:
              const WidgetStatePropertyAll(Size(104, EditorUi.menuItem)),
          maximumSize: const WidgetStatePropertyAll(
              Size(double.infinity, EditorUi.menuItem)),
          padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 4))),
      onPressed: onPressed == null
          ? null
          : () {
              MenuController.maybeOf(context)!.close();
              onPressed!();
            },
      child: child);
}

class _PanelPosition extends SingleChildLayoutDelegate {
  const _PanelPosition(this.anchor);
  final Rect anchor;
  static const gap = 3.0, margin = 4.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final above = anchor.top - gap - margin;
    final below = constraints.maxHeight - margin - anchor.bottom - gap;
    return BoxConstraints(
        maxWidth: math.max(0, constraints.maxWidth - 2 * margin),
        maxHeight: math.max(0, math.max(above, below)));
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final x = anchor.left
        .clamp(margin, math.max(margin, size.width - childSize.width - margin));
    final below = anchor.bottom + gap;
    final y = below + childSize.height <= size.height - margin
        ? below
        : math.max(margin, anchor.top - gap - childSize.height);
    return Offset(x.toDouble(), y);
  }

  @override
  bool shouldRelayout(_PanelPosition oldDelegate) =>
      anchor != oldDelegate.anchor;
}
