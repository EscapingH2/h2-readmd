import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One instance per editor process. The Windows runner owns the shared setting.
class ThemePreference extends ValueNotifier<ThemeMode> {
  ThemePreference([this._channel]) : super(ThemeMode.system);
  final MethodChannel? _channel;
  int _revision = 0;

  void _accept(String? name) {
    value = ThemeMode.values.firstWhere((mode) => mode.name == name,
        orElse: () => ThemeMode.system);
  }

  Future<void> load() async {
    final channel = _channel;
    if (channel == null) return;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') {
        _revision++;
        _accept(call.arguments as String?);
      }
    });
    final revision = _revision;
    final name = await channel.invokeMethod<String>('get');
    if (revision == _revision) _accept(name);
  }

  Future<void> select(ThemeMode mode) async {
    final channel = _channel;
    if (channel == null) {
      value = mode;
      return;
    }
    // Every successful write broadcasts the authoritative value, including
    // to the originating window. Never apply a stale optimistic selection.
    await channel.invokeMethod<void>('set', mode.name);
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }
}
