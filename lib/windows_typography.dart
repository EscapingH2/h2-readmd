import 'dart:io';
import 'package:flutter/material.dart';

const windowsFont = 'Segoe UI';
const windowsFallback = [
  'H2Readmd Source Han Sans',
  'Segoe UI Emoji',
  'Microsoft YaHei',
  'Segoe UI Symbol'
];
const _emojiStyle = TextStyle(
    fontFamily: 'Segoe UI Emoji',
    fontWeight: FontWeight.normal,
    fontStyle: FontStyle.normal);
const _textVariant = TextStyle(fontFamily: 'Segoe UI Symbol');
// These Unicode binary properties are supported by the Windows Dart runtime.
// The analyzer's RegExp validator does not recognize their names.
final _candidate =
    // ignore: valid_regexps
    RegExp(r'\p{Emoji_Presentation}|[\uFE0E\uFE0F\u20E3]', unicode: true);
// ignore: valid_regexps
final _emojiBase = RegExp(r'\p{Emoji}', unicode: true);
typedef _GlyphRun = ({TextRange range, TextStyle style});

// Expand candidate positions to whole extended graphemes. All coordinates
// stay in the UTF-16 units used by Flutter's selection and search APIs.
List<_GlyphRun> _glyphRanges(String text) {
  final ranges = <_GlyphRun>[];
  var end = 0;
  for (final match in _candidate.allMatches(text)) {
    if (match.start < end) continue;
    final cluster = CharacterRange.at(text, match.start, match.end);
    end = text.length - cluster.stringAfterLength;
    if (!_emojiBase.hasMatch(cluster.current)) continue;
    ranges.add((
      range: TextRange(start: cluster.stringBeforeLength, end: end),
      style: cluster.current.contains('\uFE0E') ? _textVariant : _emojiStyle
    ));
  }
  return ranges;
}

List<TextSpan>? windowsTextRuns(String text) {
  final ranges = _glyphRanges(text);
  if (ranges.isEmpty) return null;
  final runs = <TextSpan>[];
  var offset = 0;
  for (final item in ranges) {
    if (offset < item.range.start) {
      runs.add(TextSpan(text: text.substring(offset, item.range.start)));
    }
    runs.add(TextSpan(text: item.range.textInside(text), style: item.style));
    offset = item.range.end;
  }
  if (offset < text.length) runs.add(TextSpan(text: text.substring(offset)));
  return runs;
}

TextSpan windowsTextSpan(String text) {
  final runs = windowsTextRuns(text);
  return runs == null ? TextSpan(text: text) : TextSpan(children: runs);
}

class WindowsEditingController extends TextEditingController {
  WindowsEditingController({super.text});
  String? _cachedSource;
  List<_GlyphRun> _glyphs = [];

  TextSpan styleEditingSpan(TextSpan original) {
    if (!Platform.isWindows) return original;
    if (!identical(_cachedSource, text)) {
      _cachedSource = text;
      _glyphs = _glyphRanges(text);
    }
    if (_glyphs.isEmpty) return original;
    final leaves = <({int end, TextStyle? style})>[];
    var offset = 0;
    original.visitChildren((span) {
      if (span is TextSpan && span.text != null && span.text!.isNotEmpty) {
        offset += span.text!.length;
        leaves.add((end: offset, style: span.style));
      }
      return true;
    });
    final parts = <TextSpan>[];
    var leaf = 0;
    var glyph = 0;
    offset = 0;
    while (offset < text.length) {
      while (leaves[leaf].end <= offset) {
        leaf++;
      }
      final next = glyph < _glyphs.length ? _glyphs[glyph] : null;
      var style = leaves[leaf].style;
      var end = leaves[leaf].end;
      if (next != null && next.range.start == offset) {
        // A partial find/IME decoration applies visually to the whole glyph.
        while (end < next.range.end) {
          leaf++;
          style = style?.merge(leaves[leaf].style) ?? leaves[leaf].style;
          end = leaves[leaf].end;
        }
        end = next.range.end;
        style = style?.merge(next.style) ?? next.style;
        glyph++;
      } else if (next != null && next.range.start < end) {
        end = next.range.start;
      }
      parts.add(TextSpan(text: text.substring(offset, end), style: style));
      offset = end;
    }
    return TextSpan(style: original.style, children: parts);
  }

  @override
  TextSpan buildTextSpan(
          {required BuildContext context,
          TextStyle? style,
          required bool withComposing}) =>
      styleEditingSpan(super.buildTextSpan(
          context: context, style: style, withComposing: withComposing));
}
