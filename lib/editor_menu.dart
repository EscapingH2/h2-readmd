import 'dart:ui' show SemanticsRole;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'editor_shortcuts.dart';
import 'editor_ui_theme.dart';
import 'editor_icons.dart';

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
      this.beforeOpen,
      this.selectionOwner,
      this.statesController,
      this.matchAnchorWidth = false,
      this.height = EditorUi.target});

  final String tip;
  final Widget face;
  final bool enabled;
  // Built once per opening so command handlers retain the opening selection.
  final void Function(VoidCallback)? beforeOpen;
  // Keep the selected editor in the focus chain while the panel handles
  // keyboard navigation. TextField stops painting its selection on blur.
  final FocusNode? selectionOwner;
  final EditorMenuItemsBuilder items;
  final double width, height;
  final bool matchAnchorWidth;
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
    final items = widget.items(context);
    if (items.isEmpty) return; // The anchor may have opened a dialog instead.
    setState(() => entries = items);
    final owner = widget.selectionOwner;
    final keepSelection = owner != null && owner.hasFocus;
    previousFocus = keepSelection ? owner : FocusManager.instance.primaryFocus;
    if (!menu.isOpen) show();
    fade.forward();
    final parent = keepSelection ? owner : FocusScope.of(context);
    parent.requestFocus(scope);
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
                        void show() {
                          if (mounted && widget.enabled) controller.open();
                        }
                        final prepare = widget.beforeOpen;
                        if (prepare == null) {
                          show();
                        } else {
                          prepare(show);
                        }
                      }
                    })),
      overlayBuilder: _overlay);

  Widget _overlay(BuildContext context, RawMenuOverlayInfo info) {
    final panel = _MenuSurface(
      child: Shortcuts(shortcuts: const {
        SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
        SingleActivator(LogicalKeyboardKey.arrowDown): NextFocusIntent(),
        SingleActivator(LogicalKeyboardKey.arrowUp): PreviousFocusIntent(),
      }, child: FocusScope(node: scope, child: _MenuList(entries))),
    );
    final owner = widget.selectionOwner;
    final layout = CustomSingleChildLayout(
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
              child: TextFieldTapRegion(
                  child: SizedBox(
                      width: widget.matchAnchorWidth
                          ? info.anchorRect.width
                          : null,
                      child: panel)))),
    );
    if (owner == null || previousFocus != owner) return layout;
    return Focus(parentNode: owner, canRequestFocus: false, child: layout);
  }
}

// Measure the widest complete row, then give every row the same width.
class _MenuList extends StatelessWidget {
  const _MenuList(this.entries);
  final List<Widget> entries;

  @override
  Widget build(BuildContext context) => IntrinsicWidth(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(4),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: entries),
        ),
      );
}

class _MenuSurface extends StatelessWidget {
  const _MenuSurface({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        color: Theme.of(context).colorScheme.surface,
        elevation: 3,
        shape: Theme.of(context).popupMenuTheme.shape,
        clipBehavior: Clip.antiAlias,
        child: Semantics(role: SemanticsRole.menu, child: child),
      );
}

// Use the framework's selection overlay and editing actions. Outside pointer
// events remain available to the editor and to other toolbar controls.
Widget editorTextMenu(BuildContext context, EditableTextState editor) {
  if (Theme.of(context).platform != TargetPlatform.windows) {
    return AdaptiveTextSelectionToolbar.editableText(editableTextState: editor);
  }
  // Reading the anchors can consume the secondary-click position in Flutter.
  // Keep the panel still when the asynchronous clipboard result arrives.
  final anchor = editor.contextMenuAnchors.primaryAnchor;
  return ListenableBuilder(
    listenable:
        Listenable.merge([editor.clipboardStatus, editor.widget.controller]),
    builder: (context, child) => _SelectionMenu(
      anchor: anchor,
      items: editor.contextMenuButtonItems,
      close: editor.hideToolbar,
      composing: !editor.textEditingValue.composing.isCollapsed,
      readOnly: editor.widget.readOnly,
    ),
  );
}

Widget editorPreviewMenu(BuildContext context, SelectableRegionState region) {
  if (Theme.of(context).platform != TargetPlatform.windows) {
    return AdaptiveTextSelectionToolbar.selectableRegion(
        selectableRegionState: region);
  }
  return _SelectionMenu(
      anchor: region.contextMenuAnchors.primaryAnchor,
      items: region.contextMenuButtonItems,
      close: region.hideToolbar,
      readOnly: true);
}

class _SelectionMenu extends StatelessWidget {
  const _SelectionMenu(
      {required this.anchor,
      required this.items,
      required this.close,
      required this.readOnly,
      this.composing = false});
  final Offset anchor;
  final List<ContextMenuButtonItem> items;
  final VoidCallback close;
  final bool readOnly, composing;
  static const labels = {
    ContextMenuButtonKind.cut: (EditorShortcut.cut, '剪切'),
    ContextMenuButtonKind.copy: (EditorShortcut.copy, '复制'),
    ContextMenuButtonKind.paste: (EditorShortcut.paste, '粘贴'),
    ContextMenuButtonKind.selectAll: (EditorShortcut.selectAll, '全选'),
  };

  @override
  Widget build(BuildContext context) {
    final callbacks = {for (final item in items) item.kind: item.onPressed};
    return CustomSingleChildLayout(
      delegate: _PanelPosition(anchor & Size.zero),
      child: TapRegion(
        onTapOutside: (_) => close(),
        child: TextFieldTapRegion(
            child: _MenuSurface(
                child: _MenuList([
          for (final entry in labels.entries)
            if (!readOnly ||
                entry.key == ContextMenuButtonKind.copy ||
                entry.key == ContextMenuButtonKind.selectAll)
              EditorMenuItem(
                  compactLeading: true,
                  onPressed:
                      composing && entry.key != ContextMenuButtonKind.copy
                          ? null
                          : callbacks[entry.key],
                  label: entry.value.$2, shortcut: entry.value.$1.label),
        ]))),
      ),
    );
  }
}

class EditorMenuItem extends StatelessWidget {
  const EditorMenuItem(
      {super.key,
      required this.label,
      this.shortcut,
      required this.onPressed,
      this.selected = false,
      this.compactLeading = false});
  final bool selected, compactLeading;
  final String label;
  final String? shortcut;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
      style: EditorUi.button(context, selected: selected).copyWith(
          visualDensity: VisualDensity.standard,
          alignment: Alignment.centerLeft,
          minimumSize: const WidgetStatePropertyAll(Size(0, EditorUi.menuItem)),
          maximumSize: const WidgetStatePropertyAll(
              Size(double.infinity, EditorUi.menuItem)),
          padding: const WidgetStatePropertyAll(
              EdgeInsets.only(left: 4, right: 14))),
      onPressed: onPressed == null
          ? null
          : () {
              MenuController.maybeOf(context)?.close();
              onPressed!();
            },
      child: EditorChoiceFace(label,
          shortcut: shortcut,
          selected: selected,
          compactLeading: compactLeading,
          enabled: onPressed != null));
}

class EditorChoiceFace extends StatelessWidget {
  const EditorChoiceFace(this.label,
      {super.key,
      this.shortcut,
      this.selected = false,
      this.enabled = true,
      this.compactLeading = false});
  final String label;
  final String? shortcut;
  final bool selected, enabled, compactLeading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = enabled ? scheme.onSurface : Theme.of(context).disabledColor;
    return Semantics(
        selected: selected,
        child: SizedBox(
            height: EditorUi.target,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                  // In a text-only menu, 4 padding + 6 slot + 4 gap matches
                  // the 14 logical pixels of trailing padding.
                  width: compactLeading && !selected ? 6 : 14,
                  child: selected
                      ? IconTheme(
                          data: IconThemeData(color: color),
                          child: const EditorIcon(EditorSymbol.check, size: 14))
                      : null),
              const SizedBox(width: 4),
              Expanded(
                  child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: color, fontSize: 13)))),
              if (shortcut != null) ...[
                const SizedBox(width: 16),
                Text(shortcut!,
                    style: TextStyle(
                        color: enabled ? scheme.onSurfaceVariant : color,
                        fontSize: 13)),
              ],
            ])));
  }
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
