import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gpt_markdown/custom_widgets/bidi_rich_text.dart' show BidiText;
import 'package:gpt_markdown/gpt_markdown.dart';

import 'windows_typography.dart';

// Preserve the text-run adapter when the renderer derives styles for nested
// blocks and table cells. All Markdown parsing and layout remain upstream.
class PreviewTextConfig extends GptMarkdownConfig {
  const PreviewTextConfig({
    super.style,
    super.textDirection,
    super.onLinkTap,
    super.textAlign,
    super.textScaler,
    super.latexWorkaround,
    super.inlineLatexBuilder,
    super.blockLatexBuilder,
    // ignore: deprecated_member_use
    super.latexBuilder,
    super.onLatexTap,
    super.followLinkColor,
    super.codeBuilder,
    super.inlineSourceTagBuilder,
    // ignore: deprecated_member_use
    super.sourceTagBuilder,
    super.inlineDirectives,
    super.inlineCodeBuilder,
    // ignore: deprecated_member_use
    super.highlightBuilder,
    super.orderedListBuilder,
    super.unOrderedListBuilder,
    super.blocksRenderDirectly,
    super.inlineLinkBuilder,
    // ignore: deprecated_member_use
    super.linkBuilder,
    super.imageBuilder,
    super.maxLines,
    super.overflow,
    super.components,
    super.inlineComponents,
    super.inlinePatterns,
    super.blockComponents,
    super.tableBuilder,
    super.inlineCodeStyle,
    super.styleSheet,
    super.blockQuoteBuilder,
    super.alertBuilder,
    super.headingBuilder,
    super.checkboxBuilder,
    super.radioOptionBuilder,
    super.hrBuilder,
    super.onCheckboxChanged,
    super.onCodeCopy,
    super.onImageTap,
    super.onSourceTagTap,
    super.autolink,
    super.autolinkSchemes,
    super.scope,
    super.html,
    super.htmlTags,
  });

  @override
  Widget getRich(InlineSpan span,
      {bool isRoot = false, bool ambientScaling = false}) {
    if (!Platform.isWindows) {
      return super.getRich(span, isRoot: isRoot, ambientScaling: ambientScaling);
    }
    // gpt_markdown appends nested blocks to list labels after a hard break.
    // Keep them at their intrinsic height, outside the label's fixed strut.
    // A leading block (notably a task checkbox) belongs to its own builder.
    if (span case TextSpan(text: null, style: null, children: final parts?)
        when !isRoot && maxLines == null && scope == MarkdownScope.content) {
      final block = parts.indexWhere((part) =>
          part is RevealableSpan && part.children?.firstOrNull is BlockWidgetSpan);
      final separator = block > 1 ? parts[block - 1] : null;
      if (separator case TextSpan(text: '\n', children: null)) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            getRich(TextSpan(children: parts.sublist(0, block - 1)),
                ambientScaling: ambientScaling),
            super.getRich(TextSpan(children: parts.sublist(block)),
                ambientScaling: ambientScaling),
          ],
        );
      }
    }
    final styled = _styleSpan(span);
    final body = style;
    // Match EditableText's forced strut only for same-size text runs. Blocks,
    // chips and raised/lowered spans need their own intrinsic line metrics.
    if (scope != MarkdownScope.content || body == null ||
        !styled.visitChildren((run) =>
            run is TextSpan &&
            (run.style?.fontSize == null || run.style?.fontSize == body.fontSize) &&
            run.style?.textBaseline == null)) {
      return super.getRich(styled, isRoot: isRoot, ambientScaling: ambientScaling);
    }

    // Get the renderer's paragraph before its nested scaling wrapper, then
    // restore that wrapper after applying the same metrics to links and text.
    final paragraph = super.getRich(styled, isRoot: isRoot, ambientScaling: true);
    final strut = StrutStyle.fromTextStyle(body, forceStrutHeight: true);
    final child = switch (paragraph) {
      Text t => Text.rich(styled,
          strutStyle: strut, textDirection: t.textDirection,
          textScaler: t.textScaler, textAlign: t.textAlign,
          maxLines: t.maxLines, overflow: t.overflow),
      BidiText t => BidiText(styled,
          bidiEnabled: t.bidiEnabled, inlineCodeRuns: t.inlineCodeRuns,
          inlineTapRuns: t.inlineTapRuns, strutStyle: strut,
          textDirection: t.textDirection, textScaler: t.textScaler,
          textAlign: t.textAlign, maxLines: t.maxLines, overflow: t.overflow),
      _ => paragraph,
    };
    return MarkdownTextScaling.wrap(child, enabled: isRoot || ambientScaling);
  }

  // gpt_markdown supplies a fully styled label whose underline replaces
  // the enclosing decoration. Combine them before it builds the text runs,
  // keeping the original link span, hit target and hover colors.
  TextStyle? _linkLabelStyle(TextStyle? label) {
    final outer = style?.decoration;
    if (label == null ||
        outer == null ||
        !outer.contains(TextDecoration.lineThrough)) {
      return label ?? style;
    }
    return label.copyWith(decoration: TextDecoration.combine([
      label.decoration ?? TextDecoration.underline,
      TextDecoration.lineThrough,
    ]));
  }

  @override
  PreviewTextConfig copyWith({
    style,
    textDirection,
    onLinkTap,
    textAlign,
    textScaler,
    latexWorkaround,
    inlineLatexBuilder,
    blockLatexBuilder,
    latexBuilder,
    onLatexTap,
    inlineSourceTagBuilder,
    sourceTagBuilder,
    inlineDirectives,
    followLinkColor,
    codeBuilder,
    maxLines,
    overflow,
    inlineCodeBuilder,
    highlightBuilder,
    blocksRenderDirectly,
    inlineLinkBuilder,
    linkBuilder,
    imageBuilder,
    orderedListBuilder,
    unOrderedListBuilder,
    components,
    inlineComponents,
    inlinePatterns,
    blockComponents,
    tableBuilder,
    inlineCodeStyle,
    styleSheet,
    blockQuoteBuilder,
    alertBuilder,
    headingBuilder,
    checkboxBuilder,
    radioOptionBuilder,
    hrBuilder,
    onCheckboxChanged,
    onCodeCopy,
    onImageTap,
    onSourceTagTap,
    autolink,
    autolinkSchemes,
    html,
    htmlTags,
    scope,
  }) =>
      PreviewTextConfig(
        style: scope == MarkdownScope.linkLabel
            ? _linkLabelStyle(style)
            : style ?? this.style,
        textDirection: textDirection ?? this.textDirection,
        onLinkTap: onLinkTap ?? this.onLinkTap,
        textAlign: textAlign ?? this.textAlign,
        textScaler: textScaler ?? this.textScaler,
        latexWorkaround: latexWorkaround ?? this.latexWorkaround,
        inlineLatexBuilder: inlineLatexBuilder ?? this.inlineLatexBuilder,
        blockLatexBuilder: blockLatexBuilder ?? this.blockLatexBuilder,
        // ignore: deprecated_member_use
        latexBuilder: latexBuilder ?? this.latexBuilder,
        onLatexTap: onLatexTap ?? this.onLatexTap,
        inlineSourceTagBuilder:
            inlineSourceTagBuilder ?? this.inlineSourceTagBuilder,
        // ignore: deprecated_member_use
        sourceTagBuilder: sourceTagBuilder ?? this.sourceTagBuilder,
        inlineDirectives: inlineDirectives ?? this.inlineDirectives,
        followLinkColor: followLinkColor ?? this.followLinkColor,
        codeBuilder: codeBuilder ?? this.codeBuilder,
        maxLines: maxLines ?? this.maxLines,
        overflow: overflow ?? this.overflow,
        inlineCodeBuilder: inlineCodeBuilder ?? this.inlineCodeBuilder,
        // ignore: deprecated_member_use
        highlightBuilder: highlightBuilder ?? this.highlightBuilder,
        blocksRenderDirectly: blocksRenderDirectly ?? this.blocksRenderDirectly,
        inlineLinkBuilder: inlineLinkBuilder ?? this.inlineLinkBuilder,
        // ignore: deprecated_member_use
        linkBuilder: linkBuilder ?? this.linkBuilder,
        imageBuilder: imageBuilder ?? this.imageBuilder,
        orderedListBuilder: orderedListBuilder ?? this.orderedListBuilder,
        unOrderedListBuilder: unOrderedListBuilder ?? this.unOrderedListBuilder,
        // ignore: deprecated_member_use
        components: components ?? this.components,
        // ignore: deprecated_member_use
        inlineComponents: inlineComponents ?? this.inlineComponents,
        inlinePatterns: inlinePatterns ?? this.inlinePatterns,
        blockComponents: blockComponents ?? this.blockComponents,
        tableBuilder: tableBuilder ?? this.tableBuilder,
        inlineCodeStyle: inlineCodeStyle ?? this.inlineCodeStyle,
        styleSheet: styleSheet ?? this.styleSheet,
        blockQuoteBuilder: blockQuoteBuilder ?? this.blockQuoteBuilder,
        alertBuilder: alertBuilder ?? this.alertBuilder,
        headingBuilder: headingBuilder ?? this.headingBuilder,
        checkboxBuilder: checkboxBuilder ?? this.checkboxBuilder,
        radioOptionBuilder: radioOptionBuilder ?? this.radioOptionBuilder,
        hrBuilder: hrBuilder ?? this.hrBuilder,
        onCheckboxChanged: onCheckboxChanged ?? this.onCheckboxChanged,
        onCodeCopy: onCodeCopy ?? this.onCodeCopy,
        onImageTap: onImageTap ?? this.onImageTap,
        onSourceTagTap: onSourceTagTap ?? this.onSourceTagTap,
        autolink: autolink ?? this.autolink,
        autolinkSchemes: autolinkSchemes ?? this.autolinkSchemes,
        html: html ?? this.html,
        htmlTags: htmlTags ?? this.htmlTags,
        scope: scope ?? this.scope,
      );
}

InlineSpan _styleSpan(InlineSpan span) {
  // Widget and inline-code spans manage their own content and metadata.
  if (span is! TextSpan ||
      (span.runtimeType != TextSpan && span is! LinkTextSpan)) {
    return span;
  }
  final text = span.text;
  final runs = text == null ? null : windowsTextRuns(text);
  // Keep opaque semantics labels and gesture-owning spans intact. Renderer
  // links use LinkTextSpan's paragraph tap target, independent of text leaves.
  if (span.semanticsLabel != null || span.recognizer != null ||
      span.onEnter != null || span.onExit != null) {
    return span;
  }
  final old = span.children;
  List<InlineSpan>? children;
  if (old != null) {
    for (var i = 0; i < old.length; i++) {
      final child = _styleSpan(old[i]);
      if (!identical(child, old[i])) (children ??= List.of(old))[i] = child;
    }
  }
  if (runs == null && children == null) return span;
  final parts = <InlineSpan>[
    if (runs != null) ...runs else if (text != null) TextSpan(text: text),
    ...?(children ?? old),
  ];
  if (span is LinkTextSpan) {
    return LinkTextSpan.wrapping(
        children: parts,
        style: span.style,
        url: span.url,
        linkStyle: span.linkStyle,
        onTap: span.onTap,
        hoverStyle: span.hoverStyle,
        mouseCursor: span.mouseCursor);
  }
  return TextSpan(
      style: span.style,
      children: parts,
      locale: span.locale,
      spellOut: span.spellOut);
}
