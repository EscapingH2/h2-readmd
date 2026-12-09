import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

enum EditorShortcut {
  newFile(LogicalKeyboardKey.keyN),
  open(LogicalKeyboardKey.keyO),
  save(LogicalKeyboardKey.keyS),
  saveAs(LogicalKeyboardKey.keyS, shift: true),
  close(LogicalKeyboardKey.keyW),
  undo(LogicalKeyboardKey.keyZ),
  redo(LogicalKeyboardKey.keyY),
  cut(LogicalKeyboardKey.keyX),
  copy(LogicalKeyboardKey.keyC),
  paste(LogicalKeyboardKey.keyV),
  selectAll(LogicalKeyboardKey.keyA),
  find(LogicalKeyboardKey.keyF),
  replace(LogicalKeyboardKey.keyH),
  link(LogicalKeyboardKey.keyK),
  bold(LogicalKeyboardKey.keyB),
  italic(LogicalKeyboardKey.keyI);

  const EditorShortcut(this.key, {this.shift = false});
  final LogicalKeyboardKey key;
  final bool shift;

  SingleActivator get activator =>
      SingleActivator(key, control: true, shift: shift, includeRepeats: false);
  String get label => 'Ctrl+${shift ? "Shift+" : ""}${key.keyLabel}';
  String tip(String name) => '$name ($label)';
}
