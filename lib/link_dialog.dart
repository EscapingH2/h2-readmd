import 'package:flutter/material.dart';
import 'editor_controls.dart';
import 'editor_menu.dart';
import 'editor_ui_theme.dart';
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
  late final label = TextEditingController(text: widget.target.label);
  late final address = TextEditingController(text: widget.target.address);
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
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: SizedBox(
          width: 440,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(editing ? '编辑$kind' : '插入$kind',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Flexible(
                      child: SingleChildScrollView(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                        field(label, widget.image ? '替代文字' : '显示文字',
                            label.text.isEmpty),
                        const SizedBox(height: 6),
                        Row(children: [
                          Expanded(
                              child: field(
                                  address,
                                  widget.image ? '图片地址' : '链接地址',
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
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              onChanged: widget.document == null
                                  ? null
                                  : changeRelative),
                          Flexible(
                              child: Text(
                                  widget.document == null
                                      ? '优先使用相对路径（保存文档后可用）'
                                      : '优先使用相对路径',
                                  style: TextStyle(
                                      color: widget.document == null
                                          ? scheme.onSurfaceVariant
                                          : scheme.onSurface))),
                        ]),
                        if (error != null)
                          Text(error!, style: TextStyle(color: scheme.error)),
                      ]))),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(
                        style: EditorUi.dialogButton(context),
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消')),
                    const SizedBox(width: 8),
                    TextButton(
                        style: EditorUi.dialogButton(context, primary: true),
                        onPressed: picking ? null : submit,
                        child: Text(editing ? '确定' : '插入')),
                  ]),
                ]),
          )),
    );
  }
}
