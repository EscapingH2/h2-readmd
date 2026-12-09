import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/custom_widgets/svg_image.dart';

/// Translate the current user's manual Windows proxy settings for dart:io.
/// Resolve per URI so redirects also respect local and configured exceptions.
String imageProxy(Uri uri, String servers, String bypass) {
  final host = uri.host.toLowerCase();
  if (host == 'localhost' ||
      InternetAddress.tryParse(host)?.isLoopback == true) {
    return 'DIRECT';
  }
  for (var rule in bypass.toLowerCase().split(';')) {
    rule = rule.trim();
    if (rule.isEmpty) continue;
    if (rule == '<local>' && !host.contains('.') && !host.contains(':')) {
      return 'DIRECT';
    }
    if (rule.contains('://')) {
      if (!rule.startsWith('${uri.scheme}://')) continue;
      rule = rule.substring(rule.indexOf('://') + 3);
    }
    final pattern = rule.split('*').map(RegExp.escape).join('.*');
    final match = RegExp('^$pattern\$');
    if (match.hasMatch(host) || match.hasMatch('$host:${uri.port}')) {
      return 'DIRECT';
    }
  }
  for (final spec in servers.split(RegExp(r'[;\s]+'))) {
    if (spec.isEmpty) continue;
    final parts = spec.split('=');
    if (parts.length > 1 && parts.first.toLowerCase() != uri.scheme) continue;
    final address = parts.last;
    final proxy =
        Uri.tryParse(address.contains('://') ? address : 'http://$address');
    if (proxy != null &&
        proxy.scheme == 'http' &&
        proxy.host.isNotEmpty &&
        proxy.userInfo.isEmpty &&
        proxy.path.isEmpty) {
      return 'PROXY ${proxy.host}:${proxy.port}';
    }
  }
  return 'DIRECT';
}

Future<Uint8List> _download(Uri uri) async {
  const channel = MethodChannel('h2readmd/document_links');
  final settings = await channel.invokeMapMethod<String, String>('imageProxy');
  final servers = settings?['servers'] ?? '';
  final bypass = settings?['bypass'] ?? '';
  final client = HttpClient()
    ..userAgent = 'H2Readmd (https://github.com/EscapingH2/h2-readmd)'
    ..connectionTimeout = const Duration(seconds: 12);
  if (servers.isNotEmpty) {
    client.findProxy = (target) => imageProxy(target, servers, bypass);
  }
  try {
    final request = await client.getUrl(uri);
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    return await consolidateHttpClientResponseBytes(response)
        .timeout(const Duration(seconds: 45));
  } finally {
    client.close(force: true);
  }
}

class NetworkPreviewImage extends StatefulWidget {
  const NetworkPreviewImage(this.uri, this.width, this.height, this.failed,
      {super.key});
  final Uri uri;
  final double? width;
  final double? height;
  final Widget failed;

  @override
  State<NetworkPreviewImage> createState() => _NetworkPreviewImageState();
}

class _NetworkPreviewImageState extends State<NetworkPreviewImage> {
  late Future<Uint8List> _bytes = _download(widget.uri);

  @override
  void didUpdateWidget(NetworkPreviewImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.uri != oldWidget.uri) _bytes = _download(widget.uri);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
        future: _bytes,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                    strokeWidth: 2, semanticsLabel: '正在加载图片'));
          }
          final bytes = snapshot.data;
          if (bytes == null || bytes.isEmpty) return widget.failed;
          if (looksLikeSvg(bytes)) {
            return memorySvg(bytes,
                width: widget.width,
                height: widget.height,
                fit: BoxFit.contain,
                error: (_) => widget.failed);
          }
          return Image.memory(bytes,
              width: widget.width,
              height: widget.height,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => widget.failed);
        },
      );
}
