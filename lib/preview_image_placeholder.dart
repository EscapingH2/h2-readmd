import 'package:flutter/material.dart';

import 'editor_icons.dart';

// Tooltips keep status text out of preview selection and find mapping.
class PreviewImagePlaceholder extends StatelessWidget {
  const PreviewImagePlaceholder.loading({super.key}) : failed = false;
  const PreviewImagePlaceholder.failed({super.key}) : failed = true;

  final bool failed;

  static Widget frame(BuildContext context, Widget child, int? frame,
          bool wasSynchronouslyLoaded) =>
      frame == null ? const PreviewImagePlaceholder.loading() : child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: failed ? '图片无法加载' : '正在加载图片…',
      child: SizedBox.square(
        dimension: 32,
        child: ColoredBox(
          color: colors.surfaceContainerHighest,
          child: Center(
            child: IconTheme.merge(
              data: IconThemeData(color: colors.onSurfaceVariant),
              child: EditorIcon(
                failed ? EditorSymbol.imageOff : EditorSymbol.image,
                size: 20,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
