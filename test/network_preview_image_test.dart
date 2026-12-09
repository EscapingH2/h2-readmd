import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:markdown_reader/editor_icons.dart';
import 'package:markdown_reader/editor_ui_theme.dart';
import 'package:markdown_reader/network_preview_image.dart';
import 'package:markdown_reader/preview_image_placeholder.dart';
import 'package:markdown_reader/preview_image.dart';

void main() {
  test('Windows image requests follow manual proxy and bypass settings', () {
    const server = 'http://127.0.0.1:12450';
    const separate = 'http=proxy.local:8000;https=proxy.local:8001';
    final wiki = Uri.parse(
        'https://upload.wikimedia.org/wikipedia/commons/a/a9/Example.jpg');
    expect(imageProxy(wiki, server, ''), 'PROXY 127.0.0.1:12450');
    expect(imageProxy(wiki, separate, ''), 'PROXY proxy.local:8001');
    expect(imageProxy(wiki.replace(scheme: 'http'), separate, ''),
        'PROXY proxy.local:8000');
    expect(imageProxy(wiki, '', ''), 'DIRECT');
    expect(imageProxy(wiki, server, '*.wikimedia.org'), 'DIRECT');
    for (final url in [
      'http://127.0.0.1',
      'http://[::1]',
      'http://localhost',
      'http://printer',
      'https://host.local:8443',
      'http://192.168.1.2'
    ]) {
      expect(
          imageProxy(
              Uri.parse(url), server, '<local>;host.local:8443;192.168.*'),
          'DIRECT',
          reason: url);
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'Static image placeholders match toolbar geometry in $brightness',
        (t) async {
      final theme = editorTheme(brightness, 'Segoe UI', const []);
      await t.pumpWidget(MaterialApp(
        theme: theme,
        home: const Scaffold(
            body: Row(children: [
          EditorIcon(EditorSymbol.image),
          PreviewImagePlaceholder.loading(),
          PreviewImagePlaceholder.failed(),
        ])),
      ));
      await t.pumpAndSettle();
      expect(t.getSize(find.byType(SvgPicture).first), const Size.square(18));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      for (final (tip, symbol) in [
        ('正在加载图片…', EditorSymbol.image),
        ('图片无法加载', EditorSymbol.imageOff),
      ]) {
        final box = find.byTooltip(tip);
        final icon =
            find.descendant(of: box, matching: find.byType(EditorIcon));
        final svg =
            find.descendant(of: icon, matching: find.byType(SvgPicture));
        expect(t.getSize(box), const Size.square(32));
        expect(t.getSize(svg), const Size.square(20));
        expect(t.getCenter(svg), t.getCenter(box));
        expect(t.widget<EditorIcon>(icon).symbol, symbol);
        expect(IconTheme.of(t.element(icon)).color,
            theme.colorScheme.onSurfaceVariant);
        final surface =
            find.descendant(of: box, matching: find.byType(ColoredBox));
        expect(t.widget<ColoredBox>(surface).color,
            theme.colorScheme.surfaceContainerHighest);
      }
    });
  }

  testWidgets('HTTP errors and missing local images share a compact tooltip',
      (t) async {
    const channel = MethodChannel('h2readmd/document_links');
    final messenger = t.binding.defaultBinaryMessenger;
    var requests = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'imageProxy');
      requests++;
      return <String, String>{};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    // Flutter's widget test HttpClient returns HTTP 400 without a live server.
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => Column(children: [
        previewImage(context, 'missing.jpg', null, null, null),
        previewImage(
            context, 'https://example.org/missing.jpg', 500, 400, null),
      ]),
    ))));
    await t.pumpAndSettle();
    expect(requests, 1);
    final errors = find.byTooltip('图片无法加载');
    expect(errors, findsNWidgets(2));
    for (final index in [0, 1]) {
      expect(t.getSize(errors.at(index)), const Size.square(32));
    }
    expect(t.takeException(), isNull);
  });
}
