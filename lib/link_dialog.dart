import 'package:flutter/material.dart';
import 'windows_typography.dart';
import 'editor_controls.dart';
import 'editor_dialog.dart';
import 'editor_menu.dart';
import 'link_destination.dart';
import 'markdown_formatting.dart';

class LinkDialog extends StatefulWidget {
  const LinkDialog(
      {super.key,
      required this.target,
      this.image = false,
      required this.document,
      required this.pickFile});
  final LinkTarget target;
  final bool image;
  final String? document;
  final Future<String?> Function() pickFile;

  @override
  State<LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<LinkDialog> {
  late final label = WindowsEditingController(text: widget.target.label);
  late final address = WindowsEditingController(text: widget.target.address);
  late bool relative = widget.document != null;
  late bool keepLabel = widget.target.label.isNotEmpty;
  bool picking = false;
  String? error;

  @override
  void dispose() {
    label.dispose();
    address.dispose();
    super.dispose();
  }

  Future<void> browse() async {
    setState(() => picking = true);
    try {
      final path = await widget.pickFile();
      if (!mounted || path == null) return;
      address.text = localLinkDestination(path, widget.document, relative);
      if (!keepLabel) {
        label.text = linkFileName(path, withoutExtension: widget.image);
      }
      error = null;
    } catch (_) {
      if (mounted) error = '无法使用所选文件，请检查文件路径。';
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  void changeRelative(bool? checked) {
    setState(() {
      relative = checked ?? false;
      if (address.text.isEmpty) return;
      try {
        address.text =
            linkDestination(address.text, widget.document, relative).address;
        error = null;
      } on FormatException {
        // Allow a partially entered address until submission.
      }
    });
  }

  void submit() {
    if (picking ||
        !label.value.composing.isCollapsed ||
        !address.value.composing.isCollapsed) {
      return;
    }
    try {
      final dest = linkDestination(address.text, widget.document, relative);
      final text =
          !widget.image && label.text.trim().isEmpty ? dest.name : label.text;
      Navigator.pop(
          context, markdownLink(text, dest.address, image: widget.image));
    } on FormatException {
      setState(() => error =
          widget.document == null ? '请输入有效的网址或绝对文件路径。' : '请检查链接地址或文件路径。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.target.address != null;
    final kind = widget.image ? '图片' : '超链接';
    final scheme = Theme.of(context).colorScheme;
    Widget field(TextEditingController controller, String hint, bool focus) =>
        TextField(
          controller: controller,
          autofocus: focus,
          contextMenuBuilder: editorTextMenu,
          onChanged: (_) {
            if (controller == label) keepLabel = true;
            if (error != null) setState(() => error = null);
          },
          onSubmitted: (_) => submit(),
          decoration: editorInputDecoration(context, hint),
        );
    return EditorDialog(
      title: editing ? '编辑$kind' : '插入$kind',
      height: EditorDialog.formHeight,
      confirmLabel: editing ? '确定' : '插入',
      onConfirm: picking ? null : submit,
      body: SingleChildScrollView(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        field(label, widget.image ? '替代文字' : '显示文字', label.text.isEmpty),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
              child: field(address, widget.image ? '图片地址' : '链接地址',
                  label.text.isNotEmpty)),
          const SizedBox(width: 4),
          EditorAction(
              tip: widget.image ? '选择本地图片' : '选择本地文件',
              onPressed: picking ? null : browse,
              child: const EditorIcon(EditorSymbol.folder)),
        ]),
        Row(children: [
          Checkbox(
              value: relative,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: widget.document == null ? null : changeRelative),
          Flexible(
              child: Text(
                  widget.document == null ? '优先使用相对路径（保存文档后可用）' : '优先使用相对路径',
                  style: TextStyle(
                      color: widget.document == null
                          ? scheme.onSurfaceVariant
                          : scheme.onSurface))),
        ]),
        if (error != null) Text(error!, style: TextStyle(color: scheme.error)),
      ])),
    );
  }
}
