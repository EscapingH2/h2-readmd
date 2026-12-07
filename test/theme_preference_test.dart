import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_reader/theme_preference.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<void> changed(MethodChannel channel, String name) =>
      messenger.handlePlatformMessage(channel.name,
          channel.codec.encodeMethodCall(MethodCall('changed', name)), null);

  test('A later broadcast wins over an outstanding startup read', () async {
    const channel = MethodChannel('test/theme-startup');
    final initial = Completer<String>();
    messenger.setMockMethodCallHandler(channel, (_) => initial.future);
    final settings = ThemePreference(channel);
    addTearDown(() {
      settings.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });
    final loading = settings.load();
    await changed(channel, 'dark');
    initial.complete('system');
    await loading;
    expect(settings.value, ThemeMode.dark);
  });

  test('Windows share changes and newly started windows read each saved mode',
      () async {
    String? saved;
    final windows = <MethodChannel, ThemePreference>{};
    var nextId = 0;
    Future<ThemePreference> open() async {
      final channel = MethodChannel('test/theme-${nextId++}');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'get') return saved ?? 'system';
        expect(call.method, 'set');
        final mode = call.arguments as String;
        saved = mode == 'system' ? null : mode;
        for (final peer in windows.keys) {
          await changed(peer, mode);
        }
        return null;
      });
      final settings = windows[channel] = ThemePreference(channel);
      await settings.load();
      return settings;
    }

    void close(ThemePreference settings) {
      final channel = windows.keys.firstWhere((c) => windows[c] == settings);
      windows.remove(channel);
      messenger.setMockMethodCallHandler(channel, null);
      settings.dispose();
    }

    final first = await open();
    expect(first.value, ThemeMode.system);
    final second = await open();
    for (final mode in [ThemeMode.dark, ThemeMode.light, ThemeMode.system]) {
      await first.select(mode);
      expect(second.value, mode);
      final fresh = await open();
      expect(fresh.value, mode);
      close(fresh);
    }
    expect(saved, isNull);
    close(second);
    close(first);
  });
}
