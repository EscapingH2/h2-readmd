import 'package:path/path.dart' as p;
import 'document_link.dart';

final _win = p.Context(style: p.Style.windows);

String _markdownUri(String value) =>
    value.replaceAll('(', '%28').replaceAll(')', '%29');

// Only restore non-ASCII UTF-8 runs produced by the URI encoder. In
// particular, a literal "%20" in a filename must stay "%2520".
String _readableLocalUri(String encoded) => _markdownUri(encoded).replaceAllMapped(
    RegExp(r'(?:%[89A-F][0-9A-F])+'), (match) {
  final unicode = Uri.decodeComponent(match[0]!);
  return unicode.replaceAllMapped(
      RegExp(r'[\s\u0080-\u009f\u200b-\u200f\u202a-\u202e\u2060-\u206f\ufeff]'),
      (unsafe) => Uri.encodeComponent(unsafe[0]!));
});

String localLinkDestination(String path, String? document, bool relative) {
  if (!RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path) ||
      path.substring(2).contains(RegExp(r'[<>:"|?*]'))) {
    throw const FormatException('请输入有效的本地文件路径。');
  }
  final absolute = Uri.file(path, windows: true);
  // Apply the same local path and authority restrictions as the preview.
  resolveDocumentLink(absolute.toString(), document);
  if (relative && document != null) {
    final name = _win.relative(path, from: _win.dirname(document));
    if (!_win.isAbsolute(name)) {
      return _readableLocalUri(_win.split(name).map(Uri.encodeComponent).join('/'));
    }
  }
  return _readableLocalUri(absolute.toString());
}

({String address, String name}) linkDestination(
    String input, String? document, bool relative) {
  final raw = input.trim();
  if (raw.isEmpty || RegExp(r'[\x00-\x1f]').hasMatch(raw)) {
    throw const FormatException('请输入有效的链接地址。');
  }
  if (RegExp(r'^https?:', caseSensitive: false).hasMatch(raw)) {
    final uri = Uri.parse(raw);
    if (uri.host.isEmpty || uri.host.contains('%20')) {
      throw const FormatException('网页地址缺少主机名。');
    }
    return (address: _markdownUri(uri.toString()), name: raw);
  }
  late String path;
  if (_win.isAbsolute(raw)) {
    path = raw;
  } else if (RegExp(r'^[a-zA-Z][\w+.-]*:').hasMatch(raw)) {
    path = resolveDocumentLink(raw, document).toFilePath(windows: true);
  } else {
    if (document == null) throw const FormatException('未保存的文档请使用绝对文件路径。');
    // Relative Markdown destinations may already contain percent escapes.
    final parts = raw.split(RegExp(r'[\\/]')).map((part) {
      final decoded = part.replaceAllMapped(RegExp(r'(?:%[0-9a-fA-F]{2})+'),
          (match) => Uri.decodeComponent(match[0]!));
      if (decoded.contains('/') || decoded.contains('\\')) {
        throw const FormatException('路径段包含无效的分隔符。');
      }
      return decoded;
    });
    path = _win.normalize(_win.joinAll([_win.dirname(document), ...parts]));
  }
  return (
    address: localLinkDestination(path, document, relative),
    name: _win.basename(path)
  );
}

String linkFileName(String path, {bool withoutExtension = false}) =>
    withoutExtension ? _win.basenameWithoutExtension(path) : _win.basename(path);

String markdownLink(String label, String address, {bool image = false}) {
  if ((!image && label.trim().isEmpty) || label.contains(RegExp(r'[\r\n]'))) {
    throw const FormatException('显示文字须为单行。');
  }
  // Backslash-escaped bracket pairs can be parsed as display math.
  final escaped = label.replaceAllMapped(
      RegExp(r'[\\\[\]*_\x60~<>$&|]'),
      (m) => switch (m[0]) {
            '[' => '&#91;',
            ']' => '&#93;',
            _ => '\\${m[0]}',
          });
  return '${image ? '!' : ''}[$escaped]($address)';
}
