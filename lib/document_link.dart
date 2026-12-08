import 'dart:io';
import 'package:flutter/services.dart';

String _windowsPath(Uri uri) {
  try {
    return uri.toFilePath(windows: true);
  } on UnsupportedError {
    throw const FormatException('无效的本地文件路径。');
  }
}

/// Resolve a clicked link without interpreting the target as a command line.
Uri resolveDocumentLink(String target, String? documentPath) {
  final value = target.trim();
  final drive = RegExp(r'^[A-Za-z]:[\\/]');
  final uri = Uri.parse(value);
  if (uri.isScheme('http') || uri.isScheme('https')) return uri;
  if (!Platform.isWindows) throw const FormatException('不支持此链接类型。');
  late String path;
  if (drive.hasMatch(value)) {
    path = value;
  } else if (uri.isScheme('file') &&
      (uri.host.isEmpty || uri.host == 'localhost') &&
      !uri.hasQuery &&
      !uri.hasFragment) {
    path = _windowsPath(uri.replace(host: ''));
  } else if (!uri.hasScheme &&
      !uri.hasAuthority &&
      value.isNotEmpty &&
      !uri.hasQuery &&
      !uri.hasFragment &&
      !value.startsWith('/') &&
      !value.startsWith('\\')) {
    if (documentPath == null) throw const FormatException('请先保存文档，再打开相对路径链接。');
    path = _windowsPath(Uri.file(documentPath, windows: true).resolveUri(uri));
  } else {
    throw const FormatException('不支持此链接类型或路径。');
  }
  if (!drive.hasMatch(path) ||
      path.substring(2).contains(':') ||
      RegExp(r'[\x00-\x1f]').hasMatch(path)) {
    throw const FormatException('无效的本地文件路径。');
  }
  return Uri.file(path, windows: true);
}

Future<void> openDocumentLink(String target, String? documentPath,
    Future<bool> Function(Uri) launch) async {
  final uri = resolveDocumentLink(target, documentPath);
  if (uri.isScheme('file')) {
    await const MethodChannel('h2readmd/document_links')
        .invokeMethod<void>('open', uri.toFilePath(windows: true));
    return;
  }
  if (!await launch(uri)) throw const FormatException('无法打开链接，请检查默认关联程序。');
}
