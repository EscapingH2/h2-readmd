import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gpt_markdown/custom_widgets/custom_error_image.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import 'document_link.dart';

const localImageExtensions = ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'];

Widget previewImage(BuildContext context, String url, double? width,
    double? height, String? document) {
  // Keep diagnostic text out of selection and source-to-glyph matching.
  const failed = Tooltip(
    message: '图片无法加载，请检查路径或文件格式',
    child: SizedBox.square(dimension: 32, child: CustomImageError()),
  );
  try {
    if (RegExp(r'^(https?:|data:image/)', caseSensitive: false).hasMatch(url)) {
      // Keep the renderer's network, SVG and embedded image support. Use a
      // fresh config without our builder to avoid calling it recursively.
      final span = imageSpan(
          context,
          GptMarkdownConfig(
              styleSheet: const GptMarkdownStyleSheet(
                  image: ImageStyle(fit: BoxFit.contain))),
          url: url,
          width: width,
          height: height);
      return (span as WidgetSpan).child;
    }
    final uri = resolveDocumentLink(url, document);
    if (!uri.isScheme('file')) return failed;
    return Image.file(File.fromUri(uri),
        width: width,
        height: height,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => failed);
  } on FormatException {
    return failed;
  } on UnsupportedError {
    return failed;
  }
}
