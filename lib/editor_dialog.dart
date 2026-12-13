import 'package:flutter/material.dart';

import 'editor_ui_theme.dart';

/// Shared geometry for document insert and structure dialogs.
class EditorDialog extends StatelessWidget {
  const EditorDialog(
      {super.key,
      required this.title,
      required this.height,
      required this.body,
      required this.confirmLabel,
      required this.onConfirm,
      this.header,
      this.bodyGap = 8});

  static const width = 424.0;
  static const formHeight = 188.0;
  static const tableHeight = 242.0;
  final String title, confirmLabel;
  final double height, bodyGap;
  final Widget body;
  final Widget Function(Widget title)? header;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final heading = Text(title, style: Theme.of(context).textTheme.titleMedium);
    // Fixed dialog sizes are based on desktop input and button density.
    // Keep the form's entire hit area inside the scroll viewport.
    final dialog = Dialog(
      alignment: Alignment.center,
      insetPadding: const EdgeInsets.all(8),
      child: SizedBox(
          width: width,
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header?.call(heading) ?? heading,
                  SizedBox(height: bodyGap),
                  Expanded(child: body),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(
                        style: EditorUi.dialogButton(context),
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消')),
                    const SizedBox(width: 8),
                    TextButton(
                        style: EditorUi.dialogButton(context, primary: true),
                        onPressed: onConfirm,
                        child: Text(confirmLabel)),
                  ]),
                ]),
          )),
    );
    final theme = Theme.of(context);
    if (theme.visualDensity == VisualDensity.compact) return dialog;
    return Theme(
      data: theme.copyWith(visualDensity: VisualDensity.compact),
      child: dialog,
    );
  }
}
