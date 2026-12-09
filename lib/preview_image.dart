import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import 'document_link.dart';
import 'network_preview_image.dart';
import 'preview_image_placeholder.dart';

const localImageExtensions = ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'];

Widget previewImage(BuildContext context, String url, double? width,
    double? height, String? document) {
  const failed = PreviewImagePlaceholder.failed();
  try {
    if (RegExp(r'^https?:', caseSensitive: false).hasMatch(url)) {
      final uri = Uri.parse(url);
      if (uri.host.isEmpty) return failed;
      return NetworkPreviewImage(uri, width, height, failed);
    }
    if (url.toLowerCase().startsWith('data:image/')) {
      // Preserve the renderer's embedded image handling without recursion.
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
        frameBuilder: PreviewImagePlaceholder.frame,
        errorBuilder: (_, __, ___) => failed);
  } on FormatException {
    return failed;
  } on UnsupportedError {
    return failed;
  }
}
