import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:filegate/filegate.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';
import 'package:material_ui/material_ui.dart' as markdown_ui;

import 'editor_shortcuts.dart';
import 'editor_ui_theme.dart';
import 'theme_preference.dart';
import 'editor_controls.dart';
import 'editor_menu.dart';
import 'startup_arguments.dart';
import 'document_find.dart';
import 'document_history.dart';
import 'find_preview.dart';
import 'task_list.dart';
import 'preview_ordered_item.dart';
import 'preview_inline_code.dart';
import 'preview_image.dart';
import 'document_link.dart';
import 'link_dialog.dart';
import 'table_editor.dart';
import 'windows_typography.dart';
import 'formatting_toolbar.dart';
import 'markdown_formatting.dart';

const _previewInset = 20.0;

const _windowsBodyStyle = TextStyle(
  fontFamily: windowsFont,
  fontFamilyFallback: windowsFallback,
  fontSize: 16,
  height: 1.6,
  fontWeight: FontWeight.w400,
  letterSpacing: 0,
);

const _storage = MethodChannel('h2readmd/storage');

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  String? initialPath;
  String initialText = '';
  String? initialVersion;
  String? startupError;
  if (Platform.isWindows) {
    await windowManager.ensureInitialized();
    await windowManager.setPreventClose(true);
    if (arguments.isNotEmpty) {
      try {
        final path = parseStartupFilePath(arguments)!;
        final file = File(path).absolute;
        final opened = (await _storage.invokeMapMethod<String, dynamic>('read', {'path': file.path}))!;
        initialText = utf8.decode(opened['bytes'] as Uint8List);
        initialVersion = opened['version'] as String;
        initialPath = file.path;
      } catch (error) {
        startupError = '无法打开文档：$error';
      }
    }
  }
  final theme = ThemePreference(Platform.isWindows
      ? const MethodChannel('h2readmd/theme') : null);
  try {
    await theme.load();
  } on PlatformException catch (error) {
    debugPrint('读取主题设置失败：$error');
  }
  runApp(MarkdownApp(
    preference: theme,
    initialPath: initialPath,
    initialText: initialText,
    initialVersion: initialVersion,
    startupError: startupError,
  ));
}

class MarkdownApp extends StatefulWidget {
  const MarkdownApp({super.key, this.preference, this.initialPath, this.initialVersion, this.initialText = '', this.startupError});
  final ThemePreference? preference;
  final String? initialVersion;
  final String? initialPath;
  final String initialText;
  final String? startupError;

  @override
  State<MarkdownApp> createState() => _MarkdownAppState();
}

class _MarkdownAppState extends State<MarkdownApp> {
  late final preference = widget.preference ?? ThemePreference();
  final messenger = GlobalKey<ScaffoldMessengerState>();

  Future<void> _selectTheme(ThemeMode mode) async {
    try {
      await preference.select(mode);
    } on PlatformException catch (error) {
      final message = error.code == 'notify'
          ? '主题已保存，其他窗口可能需要重新打开才能同步。'
          : '无法保存主题设置。';
      messenger.currentState?.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  void dispose() {
    if (widget.preference == null) preference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
      valueListenable: preference,
      builder: (context, mode, _) => MaterialApp(
        scaffoldMessengerKey: messenger,
        builder: Platform.isWindows ? (context, navigator) => Shortcuts(
          shortcuts: {
            EditorShortcut.redo.activator: const RedoTextIntent(SelectionChangedCause.keyboard),
          },
          child: navigator!,
        ) : null,
        title: 'H2 Readmd',
        debugShowCheckedModeBanner: false,
        themeMode: mode,
        theme: Platform.isWindows ? editorTheme(Brightness.light,windowsFont,windowsFallback) : ThemeData(
          useMaterial3: true,
          colorSchemeSeed: Colors.blueGrey,
          fontFamily: Platform.isWindows ? 'Microsoft YaHei' : null,
        ),
        darkTheme: Platform.isWindows ? editorTheme(Brightness.dark,windowsFont,windowsFallback) : ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          colorSchemeSeed: Colors.blueGrey,
          fontFamily: Platform.isWindows ? 'Microsoft YaHei' : null,
        ),
        home: Builder(builder: (editorContext) => EditorPage(
          initialPath: widget.initialPath,
          initialVersion: widget.initialVersion,
          initialText: widget.initialText,
          startupError: widget.startupError,
          preference: preference, onThemeSelected: _selectTheme,
        )),
      ));
}

enum ViewMode { both, editor, preview }

class EditorPage extends StatefulWidget {
  const EditorPage({super.key, required this.preference, required this.onThemeSelected, this.initialPath, this.initialVersion, this.initialText = '', this.startupError});
  final String? initialVersion;
  final ThemePreference preference;
  final ValueChanged<ThemeMode> onThemeSelected;
  final String? initialPath;
  final String initialText;
  final String? startupError;

  @override
  State<EditorPage> createState() => _EditorPageState();
}

// EditableText enables scrollbars in its own ScrollBehavior copy. Override
// the builder so it cannot add a second scrollbar inside the text padding.
class _EditorScrollBehavior extends MaterialScrollBehavior {
  const _EditorScrollBehavior();

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) => child;
}

class _EditorPageState extends State<EditorPage> with WindowListener {
  static const _files = Filegate();
  final _controller = FindEditingController();
  late TextEditingValue _lastDocumentValue;
  final _query = WindowsEditingController();
  final _replacement = WindowsEditingController();
  final _queryFocus = FocusNode();
  final _replacementFocus = FocusNode();
  final _previewFocus = FocusNode();
  final _queryKey = GlobalKey();
  final _replacementKey = GlobalKey();
  final _previewKey = GlobalKey();
  late final DocumentHistory _documentUndo;
  late final FormattingSession _formatting;

  int? _imeSession;
  Completer<FormatTarget?>? _endingIme;

  // Only the IME replacement may change during a pending command.
  bool _matchesImeResult(TextEditingValue before, TextEditingValue after) {
    if (!after.composing.isCollapsed || !after.selection.isValid) return false;
    if (before.text == after.text && before.selection == after.selection) return true;
    final range = before.composing.isCollapsed ? before.selection : before.composing;
    if (!range.isValid || !after.selection.isCollapsed) return false;
    final end = after.text.length - (before.text.length - range.end);
    return end >= range.start && after.selection.extentOffset == end &&
        after.text.startsWith(range.textBefore(before.text)) &&
        after.text.endsWith(range.textAfter(before.text));
  }

  // Keep ordinary commands synchronous. During composition the native view
  // must report the end *and* Flutter must have accepted a final editing value.
  Future<void> _withFinalInput(FormatTarget captured, ValueChanged<FormatTarget> run) async {
    if (_endingIme != null || _handlingExit || _exitCommitted ||
        !_formatting.editable || captured != _formatting.target) {
      return;
    }
    final id = _imeSession;
    if (id == null && captured.value.composing.isCollapsed) {
      run(captured);
      return;
    }
    FormatTarget? finalTarget;
    if (id != null && _editorFocus.hasFocus) {
      final end = _endingIme = Completer<FormatTarget?>();
      try {
        final restored = await _desktopInput.invokeMethod<bool>('finishComposition', id);
        if (restored == true) {
          finalTarget = await end.future.timeout(const Duration(seconds: 1), onTimeout: () => null);
        }
      } on PlatformException {
        // An unavailable input context must never authorize a stale command.
      } on MissingPluginException {
        // No native confirmation.
      } finally {
        _endingIme = null;
      }
    }
    if (!mounted || _handlingExit || _exitCommitted ||
        ModalRoute.of(context)?.isCurrent != true || !_formatting.editable) {
      return;
    }
    if (finalTarget == null || _imeSession != null || !_editorFocus.hasFocus ||
        finalTarget != _formatting.target || !_matchesImeResult(captured.value, finalTarget.value)) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先结束输入法组词，再执行操作。')));
      return;
    }
    run(finalTarget);
  }

  Future<String?> _pickLinkFile(bool image) async {
    final picked = await _files.pickFiles(allowedExtensions: image ? localImageExtensions : const []);
    return picked == null || picked.isEmpty ? null : picked.first.fileSystemPath;
  }

  Future<void> _table(FormatTarget captured, TableTarget target, MarkdownTable? created) async {
    if (_handlingExit || _exitCommitted || _view == ViewMode.preview ||
        _queryFocus.hasFocus || _replacementFocus.hasFocus ||
        !captured.value.composing.isCollapsed) {
      return;
    }
    final result = created ?? await showDialog<MarkdownTable>(
        context: context, builder: (_) => TableEditorDialog(target.table!));
    if (!mounted || _handlingExit || _exitCommitted || _view == ViewMode.preview) return;
    if (captured != _formatting.target) {
      if (result != null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('正文或选区已改变，请重新操作。')));
      }
      return;
    }
    _editorFocus.requestFocus();
    if (result != null && result != target.table) {
      _documentUndo.replace(target.replace(captured.value, result));
    }
  }

  void _insertLink(FormatTarget target, {bool image = false}) {
    final status = _formatting.liveStatus;
    if (!(image ? status.image : status.link)) return;
    _withFinalInput(target, (current) => _showLinkDialog(current, image));
  }

  Future<void> _showLinkDialog(FormatTarget captured, bool image) async {
    if (_handlingExit || _exitCommitted || _view == ViewMode.preview ||
        _queryFocus.hasFocus || _replacementFocus.hasFocus ||
        !captured.value.composing.isCollapsed) {
      return;
    }
    try {
      final status = _formatting.liveStatus;
      if (!(image ? status.image : status.link)) return;
      final target = _formatting.linkTarget(captured, image: image);
      final document = _path;
      final link = await showDialog<String>(
        context: context,
        builder: (_) => LinkDialog(
          target: target, document: document, image: image,
          pickFile: () => _pickLinkFile(image),
        ),
      );
      if (!mounted || _handlingExit || _exitCommitted || _view == ViewMode.preview) return;
      if (captured != _formatting.target || document != _path) {
        if (link != null) throw const FormatUnavailable('正文、选区或路径已改变，请重新插入。');
        return;
      }
      _editorFocus.requestFocus();
      if (link == null || target.range.textInside(captured.value.text) == link) return;
      _documentUndo.replace(TextEditingValue(
        text: captured.value.text.replaceRange(target.range.start, target.range.end, link),
        selection: TextSelection.collapsed(offset: target.range.start + link.length),
      ));
    } on FormatUnavailable catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.reason)));
    }
  }

  void _format(FormatCommand command, FormatTarget target) {
    // A disabled shortcut must not dismiss the IME. The final selection is
    // independently rechecked by the session after native completion.
    if (!_formatting.liveStatus.allows(command)) return;
    _withFinalInput(target, (current) => _applyFormat(command, current));
  }

  void _applyFormat(FormatCommand command, FormatTarget target) {
    if (_handlingExit || _exitCommitted || _view == ViewMode.preview) return;
    try {
      final next = _formatting.execute(command, target);
      if (next == null) return;
      _documentUndo.replace(next);
      _editorFocus.requestFocus();
      if (command == BlockFormat.codeBlock && SectionFormatting.partialLines(target.value)) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('代码块已按选区涉及的完整行处理。')));
      }
    } on FormatUnavailable catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.reason)));
    }
  }
  bool _panelOpen = false;
  bool _replaceMode = false;
  bool _returnToPreview = false;
  String _previewSelection = '';
  PreviewFindMap? _previewMap;
  int _revealGeneration = 0;
  DocumentFind get _find => _controller.find;
  bool get _fieldFocused => _editorFocus.hasFocus || _queryFocus.hasFocus || _replacementFocus.hasFocus;
  GlobalKey get _activeFieldKey => _queryFocus.hasFocus ? _queryKey :
      _replacementFocus.hasFocus ? _replacementKey : _editorKey;

  void _openFind(bool replace) {
    if (!_panelOpen) {
      _returnToPreview = _view == ViewMode.preview || _previewFocus.hasFocus;
      final selection = _controller.selection;
      final seed = _returnToPreview ? _previewSelection :
          selection.isValid ? selection.textInside(_controller.text) : '';
      if (seed.isNotEmpty) _query.text = seed;
    }
    setState(() {
      _panelOpen = true;
      _replaceMode = replace;
    });
    _refreshFind();
    _query.selection = TextSelection(baseOffset: 0, extentOffset: _query.text.length);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _panelOpen) _queryFocus.requestFocus();
    });
  }

  void _closeFind() {
    _revealGeneration++;
    setState(() {
      _panelOpen = false;
      _find.update(_controller.text, '', _find.matchCase);
      _previewMap = null;
    });
    if (_view == ViewMode.preview || (_returnToPreview && _view == ViewMode.both)) {
      _previewFocus.requestFocus();
    } else {
      _editorFocus.requestFocus();
    }
  }

  void _refreshFind({int? anchor, bool reveal = true}) {
    if (!_panelOpen) return;
    if (_find.source != _controller.text) _previewMap = null;
    setState(() => _find.update(_controller.text, _query.text, _find.matchCase, anchor: anchor));
    if (reveal) {
      _revealFind();
    } else {
      _revealGeneration++;
    }
  }

  PreviewFindPainter _previewPainter() => PreviewFindPainter(_previewKey,
      _previewScrollController, _find, _previewMap ??= PreviewFindMap(_controller.text),
      Theme.of(context).colorScheme);

  void _revealFind() {
    final generation = ++_revealGeneration;
    final hit = _find.current;
    if (hit == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _revealGeneration) return;
      final render = _editableState()?.renderEditable;
      if (render != null && _editorScrollController.hasClients) {
        final viewport = _editorScrollController.position.context.notificationContext?.findRenderObject();
        if (viewport is RenderBox) {
          final caret = render.getLocalRectForCaret(TextPosition(offset: hit.start));
          final y = render.localToGlobal(caret.topLeft).dy - viewport.localToGlobal(Offset.zero).dy;
          final pos = _editorScrollController.position;
          _editorScrollController.jumpTo((pos.pixels + y - pos.viewportDimension * .4)
              .clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble());
        }
      }
      final previewContext = _previewKey.currentContext;
      if (previewContext == null ||
          previewContext.findAncestorWidgetOfExactType<Offstage>()?.offstage == true) {
        return;
      }
      final painter = (previewContext.widget as CustomPaint).foregroundPainter;
      if (painter is! PreviewFindPainter) return;
      void preview(Duration _) {
        if (!mounted || generation != _revealGeneration || _view == ViewMode.editor) return;
        if (!painter.reveal()) {
          WidgetsBinding.instance.addPostFrameCallback(preview);
          WidgetsBinding.instance.ensureVisualUpdate();
        }
      }
      preview(Duration.zero);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _setView(ViewMode mode, {bool resetSplit = false}) {
    if (Platform.isWindows) _formatting.setEditable(mode != ViewMode.preview);
    setState(() {
      _view = mode;
      if (resetSplit) _editorFraction = .5;
    });
    if (_panelOpen) _revealFind();
  }

  void _moveFind(int delta) {
    setState(() => _find.move(delta));
    _revealFind();
  }

  void _replaceFind(bool all) {
    final hit = _find.current;
    if (hit == null) return;
    final insert = _replacement.text;
    final next = _find.replace(insert, all: all);
    final end = (hit.start + insert.length).clamp(0, next.length);
    _documentUndo.replace(TextEditingValue(text: next, selection: TextSelection.collapsed(offset: end)));
    _refreshFind(anchor: all ? 0 : end);
    (_view == ViewMode.preview ? _previewFocus : _editorFocus).requestFocus();
  }

  final _editorKey = GlobalKey();
  final _editorFocus = FocusNode();
  bool _imeGeometryQueued = false;
  static const _desktopInput = MethodChannel('h2readmd/desktop_input');

  static final _inputTraceEnabled =
      Platform.isWindows && Platform.environment['H2READMD_INPUT_TRACE'] == '1';

  void _inputTrace(String Function() message) {
    if (!_inputTraceEnabled) return;
    unawaited(_desktopInput.invokeMethod<void>('trace', message())
        .catchError((Object error) { debugPrint('Input trace unavailable: $error'); }));
  }

  EditableTextState? _editableState([GlobalKey? fieldKey]) {
    EditableTextState? result;
    void visit(Element element) {
      if (element is StatefulElement && element.state is EditableTextState) {
        result = element.state as EditableTextState;
      } else {
        element.visitChildren(visit);
      }
    }
    (fieldKey ?? _editorKey).currentContext?.visitChildElements(visit);
    return result;
  }

  @override
  void onWindowFocus() => _trackImeGeometry();


  void _trackImeGeometry() {
    _inputTrace(() => 'Dart geometry requested focus=${_editorFocus.hasFocus} queued=$_imeGeometryQueued selection=${_controller.selection.baseOffset},${_controller.selection.extentOffset} composing=${_controller.value.composing.start},${_controller.value.composing.end}');
    if (Platform.isWindows && !_fieldFocused) {
      unawaited(_desktopInput.invokeMethod<void>('caretInactive')
          .catchError((Object error) { debugPrint('IME caret reset failed: $error'); }));
    }
    if (!Platform.isWindows || !_fieldFocused || _imeGeometryQueued) return;
    _imeGeometryQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        _imeGeometryQueued = false;
        if (!mounted || !_fieldFocused || _exitCommitted) return;
        final state = _editableState(_activeFieldKey);
        final selection = state?.widget.controller.selection;
        if (state == null || selection == null || !selection.isValid) return;
        final render = state.renderEditable;
        final rect = render.getLocalRectForCaret(
          TextPosition(offset: selection.extentOffset));
        final point = render.localToGlobal(rect.bottomLeft);
        final scale = View.of(state.context).devicePixelRatio;
        _inputTrace(() => 'Dart caret x=${point.dx} y=${point.dy} scale=$scale');
        unawaited(_desktopInput.invokeMethod<void>('caret',
            <double>[point.dx * scale, point.dy * scale])
            .catchError((Object error) { debugPrint('IME native caret failed: $error'); }));
        // Enqueue both messages in order without waiting for platform replies.
        // Selection/scroll/focus changes schedule fresh geometry, not a loop
        // dependent on a future frame happening after an asynchronous reply.
        for (final message in <String, Map<String, dynamic>>{
          'TextInput.setEditableSizeAndTransform': {
            'width': render.size.width, 'height': render.size.height,
            'transform': render.getTransformTo(null).storage.toList(),
          },
          'TextInput.setMarkedTextRect': {
            'x': rect.left, 'y': rect.top, 'width': rect.width, 'height': rect.height,
          },
        }.entries) {
          unawaited(SystemChannels.textInput.invokeMethod<void>(message.key, message.value)
              .catchError((Object error) { debugPrint('IME geometry update failed: $error'); }));
        }
      });
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  final _editorScrollController = ScrollController();
  final _previewScrollController = ScrollController();
  double? _editorLayoutWidth;
  double? _previewLayoutWidth;
  Widget? _lastDesktopPreview;
  String? _path;
  String? _diskVersion;
  bool _unconfirmedSave = false;
  String _name = 'Untitled.md';
  String _savedText = '';
  ViewMode _view = ViewMode.both;
  double _editorFraction = .5;
  bool _busy = false;
  bool _handlingExit = false;
  bool _exitCommitted = false;
  bool _launchingWindow = false;
  String? _lastNativeTitle;
  bool _syncingTitle = false;

  bool get _dirty => _unconfirmedSave || _controller.text != _savedText;
  String get _documentLabel => '${_dirty ? '*' : ''}$_name';

  @override
  void initState() {
    super.initState();
    _path = widget.initialPath;
    _diskVersion = widget.initialVersion;
    if (_path != null) _name = File(_path!).uri.pathSegments.last;
    _savedText = widget.initialText;
    _controller.text = widget.initialText;
    _lastDocumentValue = _controller.value;
    if (Platform.isWindows) {
      _documentUndo = DocumentHistory(_controller);
      _formatting = FormattingSession(_controller);
    }
    _controller.addListener(_changed);
    _editorFocus.addListener(_trackImeGeometry);
    _queryFocus.addListener(_trackImeGeometry);
    _replacementFocus.addListener(_trackImeGeometry);
    _query.addListener(_trackImeGeometry);
    _replacement.addListener(_trackImeGeometry);
    _editorScrollController.addListener(_trackImeGeometry);
    if (Platform.isWindows) {
      _desktopInput.setMethodCallHandler((call) async {
        _inputTrace(() => 'Dart native request=${call.method} focus=${_editorFocus.hasFocus} view=$_view');
        if (call.method == 'imeStarted') {
          final pending = _endingIme;
          if (pending != null && !pending.isCompleted) pending.complete(null);
          _imeSession = call.arguments as int;
        } else if (call.method == 'imeEnded' || call.method == 'imeAborted') {
          if (_imeSession == call.arguments) {
            _imeSession = null;
            final pending = _endingIme;
            if (pending != null && !pending.isCompleted) {
              pending.complete(call.method == 'imeEnded' ? _formatting.target : null);
            }
          }
        } else if (call.method == 'paste' && mounted && !_handlingExit && !_exitCommitted) {
          // The native Ctrl+V bridge also serves fields on dialog routes.
          final focus = FocusManager.instance.primaryFocus;
          final input = focus?.context?.findAncestorStateOfType<EditableTextState>();
          if (input == null || input.widget.focusNode != focus || input.widget.readOnly) return;
          await input.pasteText(SelectionChangedCause.keyboard);
          _inputTrace(() => 'Dart paste completed');
        }
      });
    }
    if (Platform.isWindows) windowManager.addListener(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (widget.startupError != null) _error(widget.startupError!);
      if (Platform.isWindows) {
        try {
          await _syncWindowTitle();
          await windowManager.show();
          await windowManager.focus();
        } catch (error) {
          _error(error);
        }
      }
    });
  }

  void _changed() {
    final previous = _lastDocumentValue;
    final current = _controller.value;
    _lastDocumentValue = current;
    _trackImeGeometry();
    // EditableText listens to selection changes itself. Keep the normal
    // update path during composition and when the composing range changes.
    if (current.text == previous.text &&
        current.composing == previous.composing &&
        current.composing.isCollapsed) {
      return;
    }
    if (_panelOpen && current.text != _find.source) {
      _refreshFind(reveal: false);
    } else {
      setState(() {});
    }
    _syncWindowTitle();
  }

  Future<void> _syncWindowTitle() async {
    if (!Platform.isWindows || !mounted || _exitCommitted || _syncingTitle) return;
    _syncingTitle = true;
    try {
      // Serialize native updates and pick up changes made during an await.
      // Ordinary typing while already dirty does not send redundant calls.
      while (mounted && !_exitCommitted) {
        final title = _path == null && !_dirty
            ? 'H2 Readmd'
            : '$_documentLabel - H2 Readmd';
        if (title == _lastNativeTitle) break;
        await windowManager.setTitle(title);
        _lastNativeTitle = title;
      }
    } catch (error) {
      // A title failure must not turn a successful save into a failed save.
      debugPrint('Unable to update window title: $error');
    } finally {
      _syncingTitle = false;
    }
  }

  ShortcutRegistryEntry? _windowShortcuts;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!Platform.isWindows || _windowShortcuts != null) return;
    // A dismissed menu can leave the route itself focused, above the page.
    final commands = <EditorShortcut, VoidCallback>{
      EditorShortcut.newFile: _newFile,
      EditorShortcut.open: _open,
      EditorShortcut.save: _save,
      EditorShortcut.saveAs: () => _save(saveAs: true),
      EditorShortcut.close: _closeWindowsWindow,
      EditorShortcut.find: () => _openFind(false),
      EditorShortcut.replace: () => _openFind(true),
    };
    _windowShortcuts = ShortcutRegistry.of(context).addAll({
      for (final entry in commands.entries)
        entry.key.activator: VoidCallbackIntent(() => _runWindowCommand(entry.value)),
    });
  }

  void _runWindowCommand(VoidCallback action) {
    if (_handlingExit || _exitCommitted || ModalRoute.of(context)?.isCurrent != true) return;
    final input = _queryFocus.hasFocus ? _query : _replacementFocus.hasFocus ? _replacement : _controller;
    if (_fieldFocused && !input.value.composing.isCollapsed) return;
    final focusContext = FocusManager.instance.primaryFocus?.context;
    final menu = focusContext == null ? null : MenuController.maybeOf(focusContext);
    if (menu != null && menu.isOpen) menu.close();
    action();
  }

  @override
  void dispose() {
    _windowShortcuts?.dispose();
    if (Platform.isWindows) windowManager.removeListener(this);
    _controller.removeListener(_changed);
    if (Platform.isWindows) {
      _formatting.dispose();
      _documentUndo.dispose();
    }
    _controller.dispose();
    _query.dispose();
    _replacement.dispose();
    _queryFocus.dispose();
    _replacementFocus.dispose();
    _previewFocus.dispose();
    _editorFocus.removeListener(_trackImeGeometry);
    _editorFocus.dispose();
    _editorScrollController.removeListener(_trackImeGeometry);
    _editorScrollController.dispose();
    if (Platform.isWindows) _desktopInput.setMethodCallHandler(null);
    _previewScrollController.dispose();
    super.dispose();
  }

  @override
  void onWindowClose() {
    _traceClose('Dart onWindowClose');
    _closeWindowsWindow();
  }

  void _traceClose(String stage) {
    if (Platform.isWindows && Platform.environment['MDREADER_CLOSE_TRACE'] == '1') {
      // ignore: avoid_print
      print('[close pid=$pid ms=${DateTime.now().millisecondsSinceEpoch}] $stage');
    }
  }

  Future<void> _closeWindowsWindow() async {
    if (!Platform.isWindows || _handlingExit || _exitCommitted) return;
    _handlingExit = true;
    try {
      final canLeave = await _canLeave();
      _traceClose('unsaved check finished: allow=$canLeave');
      if (!canLeave) return;
      _exitCommitted = true;
      _traceClose('setPreventClose(false) begin');
      await windowManager.setPreventClose(false);
      _traceClose('normal close request begin');
      await windowManager.close();
      _traceClose('normal close request returned');
    } catch (error) {
      _exitCommitted = false;
      // Restore the safeguard if requesting the native close failed.
      try {
        await windowManager.setPreventClose(true);
      } catch (restoreError) {
        _traceClose('failed to restore close interception: $restoreError');
      }
      _error(error);
    } finally {
      _handlingExit = false;
    }
  }

  void _error(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('操作失败：$error')),
    );
  }

  Future<bool> _canLeave() async {
    if (_busy) return false;
    if (!_dirty) return true;
    final answer = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        title: const Text('有未保存的修改'),
        content: const Text('保存当前文档后继续？'),
        actions: [
          TextButton(style: EditorUi.dialogButton(context), onPressed: () => Navigator.pop(context, 'cancel'), child: const Text('取消')),
          TextButton(style: EditorUi.dialogButton(context), onPressed: () => Navigator.pop(context, 'discard'), child: const Text('不保存')),
          FilledButton(style: EditorUi.dialogButton(context, primary: true), onPressed: () => Navigator.pop(context, 'save'), child: const Text('保存')),
        ],
      ),
    );
    if (answer == 'discard') return true;
    if (answer == 'save') {
      final saved = await _save();
      return saved && !_dirty;
    }
    return false;
  }

  Future<void> _newFile() async {
    if (Platform.isWindows) {
      if (_launchingWindow) return;
      _launchingWindow = true;
      try {
        await _startDocumentWindow();
      } catch (error) {
        _error(error);
      } finally {
        _launchingWindow = false;
      }
      return;
    }
    if (!await _canLeave()) return;
    _controller.clear();
    setState(() {
      _savedText = '';
      _path = null;
      _name = 'Untitled.md';
    });
  }

  Future<void> _open() async {
    if (Platform.isWindows) {
      if (_launchingWindow) return;
      _launchingWindow = true;
      try {
        final picked = await _files.pickFiles(allowedExtensions: ['md', 'markdown']);
        if (picked == null || picked.isEmpty) return;
        final path = picked.first.fileSystemPath;
        if (path == null) throw StateError('所选文件没有可用的本地路径');
        await _startDocumentWindow(path: File(path).absolute.path);
      } catch (error) {
        _error(error);
      } finally {
        _launchingWindow = false;
      }
      return;
    }
    if (!await _canLeave()) return;
    try {
      final picked = await _files.pickFiles(allowedExtensions: ['md', 'markdown']);
      if (picked == null || picked.isEmpty) return;
      final entry = picked.first;
      final bytes = await _files.readAllBytes(entry.path);
      final content = utf8.decode(bytes);
      if (!mounted) return;
      setState(() {
        _path = entry.path;
        _name = entry.name;
        _savedText = content;
        _controller.text = content;
      });
    } catch (error) {
      _error(error);
    }
  }

  Future<void> _startDocumentWindow({String? path}) async {
    if (!Platform.isWindows) return;
    // Pass arguments directly to CreateProcess; never interpolate a shell command.
    // resolvedExecutable follows the running Debug/Profile/Release installation.
    final executable = Platform.resolvedExecutable;
    await Process.start(
      executable,
      path == null ? const <String>[] : ['--open-file', path],
      workingDirectory: File(executable).parent.path,
      mode: ProcessStartMode.detached,
      runInShell: false,
    );
  }

  Future<bool> _save({bool saveAs = false}) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      final content = _controller.text;
      final bytes = Uint8List.fromList(utf8.encode(content));
      String? warning;
      if (Platform.isWindows) {
        final saved = await _storage.invokeMapMethod<String, dynamic>(
          _path == null || saveAs ? 'saveAs' : 'save',
          {'bytes': bytes, 'name': _name, 'path': _path ?? '', 'version': _diskVersion ?? ''},
        );
        if (saved == null || !mounted) return false;
        final path = saved['path'] as String;
        final version = saved['version'] as String;
        warning = saved['warning'] as String?;
        _path = path;
        _name = File(path).uri.pathSegments.last;
        _diskVersion = version;
        _unconfirmedSave = false;
      } else if (_path == null || saveAs) {
        final saved = await _files.saveFile(
          bytes,
          suggestedName: _name,
          allowedExtensions: ['md', 'markdown'],
          mimeType: 'text/markdown',
        );
        if (saved == null) return false;
        _path = saved.path;
        _name = saved.name;
      } else {
        await _files.writeFile(_path!, bytes);
      }
      if (!mounted) return true;
      setState(() => _savedText = content);
      _syncWindowTitle();
      if (warning != null && warning.isNotEmpty) {
        await _saveNotice('保存完成，需要检查备份目录', warning);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存')));
      }
      return true;
    } on PlatformException catch (error) {
      if (mounted && (error.code == 'recovery' || error.code == 'document_conflict')) {
        setState(() => _unconfirmedSave = true);
        _syncWindowTitle();
      }
      if (error.code == 'recovery' && mounted) {
        await _saveNotice('请核对磁盘文件', error.message ?? '无法核实保存结果，请另存为新文件。');
      } else {
        _error(error.message ?? error.code);
      }
      return false;
    } catch (error) {
      _error(error);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveNotice(String title, String message) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      title: Text(title),
      content: SelectableText(message, contextMenuBuilder: editorTextMenu),
      actions: [FilledButton(style: EditorUi.dialogButton(context, primary: true), onPressed: () => Navigator.pop(context), child: const Text('知道了'))],
    ),
  );

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    final selection = _controller.selection;
    final start = selection.isValid ? selection.start : _controller.text.length;
    final end = selection.isValid ? selection.end : start;
    final updated = _controller.text.replaceRange(start, end, text);
    _controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + text.length),
    );
  }

  Future<void> _openLink(String url, String title) async {
    try {
      await openDocumentLink(url, _path,
        (uri) => launchUrl(uri, mode: LaunchMode.externalApplication));
    } on PlatformException catch (error) {
      _error(error.message ?? error.code);
    } on FormatException catch (error) {
      _error(error.message);
    } catch (error) {
      _error(error);
    }
  }

  static const _dividerWidth = 10.0;
  static const _dividerThickness = 1.0;
  static const _scrollbarInset = 8.0;

  // Measure from the visible divider edge, which lies inside the drag handle.
  // Moving the thumb alone leaves viewport dimensions and offsets untouched.
  Widget _paneScrollbar(Widget child, {double outsideViewport = 0}) =>
      ScrollbarTheme(data: ScrollbarTheme.of(context).copyWith(
          crossAxisMargin: _scrollbarInset - outsideViewport), child: child);

  Widget _editor({bool split = false}) {
    final editor = Container(
        color: Theme.of(context).colorScheme.surface,
        child: TextField(
          contextMenuBuilder: editorTextMenu,
          key: _editorKey,
          focusNode: _editorFocus,
          controller: _controller,
          maxLines: null,
          // Windows uses the panel's outer viewport; the field grows with text.
          expands: !Platform.isWindows,
          scrollPhysics: Platform.isWindows ? const NeverScrollableScrollPhysics() : null,
          textAlignVertical: TextAlignVertical.top,
          keyboardType: TextInputType.multiline,
          style: Platform.isWindows
              ? _windowsBodyStyle.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                )
              : const TextStyle(fontFamily: 'monospace', fontSize: 15, height: 1.5),
          decoration: InputDecoration(
            isCollapsed: true,
            // InputDecorator includes even a hidden hint in its baseline.
            // Keep Flutter's native hint styling only while the field is empty.
            hintText: !Platform.isWindows || _controller.text.isEmpty
                ? '在这里粘贴或输入 Markdown…'
                : null,
            border: InputBorder.none,
            // InputDecorator pads outside EditableText's scroll viewport.
            // Keep Windows' vertical viewport flush with the preview pane;
            // unlike SliverPadding, this padding does not scroll away.
            contentPadding: Platform.isWindows
                ? const EdgeInsets.symmetric(horizontal: 20)
                : const EdgeInsets.all(20),
          ),
        ),
      );

    if (!Platform.isWindows) return editor;
    final documentEditor = Actions(actions: {
      UndoTextIntent: CallbackAction<UndoTextIntent>(onInvoke: (_) {
        if (_controller.value.composing.isCollapsed) _documentUndo.undo();
        return null;
      }),
      RedoTextIntent: CallbackAction<RedoTextIntent>(onInvoke: (_) {
        if (_controller.value.composing.isCollapsed) _documentUndo.redo();
        return null;
      }),
    }, child: Focus(canRequestFocus: false, onKeyEvent: (_, event) {
      final keys = HardwareKeyboard.instance;
      if (!_editorFocus.hasFocus || _view == ViewMode.preview || !keys.isControlPressed ||
          keys.isAltPressed || keys.isShiftPressed || keys.isMetaPressed) {
        return KeyEventResult.ignored;
      }
      if (event.logicalKey == EditorShortcut.link.key) {
        if (event is KeyDownEvent) _insertLink(_formatting.target);
        return KeyEventResult.handled;
      }
      final command = switch (event.logicalKey) {
        LogicalKeyboardKey.keyB => InlineFormat.bold,
        LogicalKeyboardKey.keyI => InlineFormat.italic,
        _ => null,
      };
      if (command == null) return KeyEventResult.ignored;
      if (event is KeyDownEvent) _format(command, _formatting.target);
      return KeyEventResult.handled;
    }, child: editor));
    return _paneScrollbar(Scrollbar(
      controller: _editorScrollController,
      scrollbarOrientation: ScrollbarOrientation.right,
      child: ScrollConfiguration(
        behavior: const _EditorScrollBehavior(),
        child: LayoutBuilder(builder: (context, constraints) {
          return SingleChildScrollView(
            controller: _editorScrollController,
            primary: false,
            // This padding participates in maxScrollExtent and scrolls away.
            // It does not inset the viewport or move the scrollbar inward.
            padding: const EdgeInsets.only(bottom: 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 20).clamp(0.0, double.infinity).toDouble(),
              ),
              child: documentEditor,
            ),
          );
        }),
      ),
    ), outsideViewport: split ? (_dividerWidth - _dividerThickness) / 2 : 0);
  }

  Widget _markdownTheme(Widget child) {
    if (!Platform.isWindows) return child;
    final s = Theme.of(context).colorScheme;
    return markdown_ui.Theme(
      data: markdown_ui.ThemeData(
        useMaterial3: true, fontFamily: windowsFont, fontFamilyFallback: windowsFallback,
        // CodeField merges this style before applying its Consolas family.
        // Keep the CJK fallback explicit for fenced code's Text.rich as well.
        textTheme: markdown_ui.TextTheme(
          bodyMedium: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontFamilyFallback: windowsFallback,
          ),
        ),
        colorScheme: markdown_ui.ColorScheme.fromSeed(
          seedColor: const Color(0xFF777777), brightness: s.brightness,
        ).copyWith(
          primary: s.primary, onPrimary: s.onPrimary,
          secondary: s.secondary, onSecondary: s.onSecondary,
          primaryContainer: s.primaryContainer, onPrimaryContainer: s.onPrimaryContainer,
          secondaryContainer: s.secondaryContainer, onSecondaryContainer: s.onSecondaryContainer,
          surface: s.surface, onSurface: s.onSurface, onSurfaceVariant: s.onSurfaceVariant,
          surfaceContainer: s.surfaceContainer,
          surfaceContainerLow: s.surfaceContainerLow,
          surfaceContainerHigh: s.surfaceContainerHigh,
          surfaceContainerHighest: s.surfaceContainer,
          outline: s.outline, outlineVariant: s.outlineVariant,
          surfaceTint: Colors.transparent,
        ),
      ),
      child: child,
    );
  }

  Widget _preview({bool visible = true}) {
    final pane = Container(
        color: Theme.of(context).colorScheme.surface,
        child: _markdownTheme(SelectionArea(
          contextMenuBuilder: editorPreviewMenu,
          focusNode: _previewFocus,
          onSelectionChanged: (content) => _previewSelection = content?.plainText ?? '',
          child: CustomPaint(
            key: _previewKey,
            foregroundPainter: visible && _panelOpen && _find.hits.isNotEmpty ? _previewPainter() : null,
            child: CustomScrollView(
            controller: _previewScrollController,
            primary: false,
            slivers: [
              SliverPadding(
                // Match the Windows editor's zero top inset. This changes
                // scrollable content spacing, not the viewport or block gaps.
                padding: Platform.isWindows
                    ? const EdgeInsets.fromLTRB(_previewInset, 0, _previewInset, 20)
                    : const EdgeInsets.all(20),
                sliver: SliverGptMarkdown(
                  _controller.text,
                  useDollarSignsForLatex: true,
                  config: PreviewMarkdownConfig(
                    document: _path,
                    availableWidth: Platform.isWindows ? (_previewLayoutWidth ?? double.infinity) - 2 * _previewInset : null,
                    style: Platform.isWindows
                        ? _windowsBodyStyle.copyWith(
                            color: Theme.of(context).colorScheme.onSurface,
                          )
                        : null,
                    styleSheet: Platform.isWindows
                        ? GptMarkdownStyleSheet(
                            heading: HeadingStyle(
                              textStyle: TextStyle(
                                fontFamily: windowsFont,
                                fontFamilyFallback: windowsFallback,
                                fontWeight: FontWeight.w700,
                                height: 1.4,
                                letterSpacing: 0,
                              ),
                            ),
                            codeBlock: CodeBlockStyle(
                              fontFamily: 'Consolas',
                              fontSize: 15,
                              backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
                              borderColor: Theme.of(context).colorScheme.outlineVariant,
                              borderWidth: 1,
                              borderRadius: const Radius.circular(8),
                              textColor: Theme.of(context).colorScheme.onSurface,
                            ),
                            inlineCode: InlineCodeStyle(
                              fontFamily: 'Consolas',
                              fontFamilyFallback: windowsFallback,
                              backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
                              color: Theme.of(context).colorScheme.onSurface,
                              borderWidth: 0,
                              borderColor: Colors.transparent,
                              borderRadius: const Radius.circular(4),
                              // Horizontal insets are part of the measured code span.
                              padding: const EdgeInsets.symmetric(vertical: 1),
                            ),
                            table: TableStyle(
                              borderColor: Theme.of(context).colorScheme.outlineVariant,
                              borderWidth: 1,
                              headerBackground: Theme.of(context).colorScheme.surfaceContainer,
                              rowStripeColor: Theme.of(context).colorScheme.surface,
                            ),
                          )
                        : null,
                    onLinkTap: _openLink,
                    orderedListBuilder: Platform.isWindows
                        ? (_, number, child, config) => PreviewOrderedItem(number, child, config)
                        : null,
                    checkboxBuilder: buildTaskCheckbox,
                    unOrderedListBuilder: buildTaskAwareListItem,
                  ),
                ),
              ),
            ],
          ),
        ))),
      );

    return Platform.isWindows ? _paneScrollbar(pane) : pane;
  }

  Widget _viewControl(ViewMode mode, String tip, EditorSymbol icon) =>
      SizedBox.square(
        dimension: EditorUi.target,
        child: EditorAction(
          tip: tip, selected: _view == mode, onPressed: () => _setView(mode),
          child: EditorIcon(icon),
        ),
      );

  Widget _themeChoice(ThemeMode mode, {bool menuItem = false}) {
    final label = switch (mode) {
      ThemeMode.system => '跟随系统', ThemeMode.light => '浅色', ThemeMode.dark => '深色',
    };
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: widget.preference,
      builder: (context, current, _) {
        return menuItem ? EditorMenuItem(selected: current == mode,
          onPressed: () => widget.onThemeSelected(mode), label: label) : EditorChoiceFace(label, selected: current == mode);
      },
    );
  }

  Widget _toolbarMore() => EditorMenu(
    tip: '更多', face: const EditorIcon(EditorSymbol.more), enabled: true, width: EditorUi.target,
    items: (_) => [
      EditorMenuItem(onPressed: _newFile, label: '新建', shortcut: EditorShortcut.newFile.label),
      EditorMenuItem(onPressed: _open, label: '打开', shortcut: EditorShortcut.open.label),
      EditorMenuItem(onPressed: _busy ? null : () => _save(saveAs: true), label: '另存为', shortcut: EditorShortcut.saveAs.label),
      EditorMenuItem(onPressed: () => _openFind(false), label: '查找', shortcut: EditorShortcut.find.label),
      EditorMenuItem(onPressed: () => _openFind(true), label: '替换', shortcut: EditorShortcut.replace.label),
      const Divider(height: 8),
      for (final mode in ThemeMode.values)
        _themeChoice(mode, menuItem: true),
      EditorMenuItem(onPressed: () => _setView(ViewMode.both, resetSplit: true), label: '恢复默认布局'),
    ],
  );

  PreferredSizeWidget _windowsToolbar() => PreferredSize(
    preferredSize: const Size.fromHeight(EditorUi.toolbar),
    child: Material(
      color: Theme.of(context).appBarTheme.backgroundColor,
      child: Container(
        height: EditorUi.toolbar,
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant))),
        child: LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth;
          const slot = EditorUi.target;
          Widget action(String tip, EditorSymbol icon, VoidCallback? callback) =>
              SizedBox.square(dimension: slot, child: EditorAction(
                tip: tip, onPressed: callback, child: EditorIcon(icon),
              ));
          final canEdit = _view != ViewMode.preview;
          void historyAction(VoidCallback change) {
            _withFinalInput(_formatting.target, (_) {
              change();
              _editorFocus.requestFocus();
            });
          }
          final controls = Row(children: [
            action(EditorShortcut.save.tip('保存'), EditorSymbol.save, _busy ? null : () => _save()),
            TextFieldTapRegion(child: Row(children: [
              action(EditorShortcut.undo.tip('撤销'), EditorSymbol.undo, canEdit && _documentUndo.canUndo ? () => historyAction(_documentUndo.undo) : null),
              action(EditorShortcut.redo.tip('重做'), EditorSymbol.redo, canEdit && _documentUndo.canRedo ? () => historyAction(_documentUndo.redo) : null),
            ])),
            _toolbarMore(),
            const SizedBox(width: EditorUi.regionGap),
            Expanded(child: FormattingToolbar(session: _formatting, editorFocus: _editorFocus,
                beforeMenu: (target, open) => _withFinalInput(target, (_) => open()),
                onLink: _insertLink, onTable: _table, onCommand: _format)),
            const SizedBox(width: EditorUi.regionGap),
            _viewControl(ViewMode.both, '分栏', EditorSymbol.columns),
            _viewControl(ViewMode.editor, '编辑', EditorSymbol.edit),
            _viewControl(ViewMode.preview, '预览', EditorSymbol.preview),
          ]);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: EditorUi.toolbarInset),
            child: width < EditorUi.minimumToolbarWidth
                ? SingleChildScrollView(scrollDirection: Axis.horizontal,
                    child: SizedBox(width: EditorUi.minimumToolbarWidth - 2 * EditorUi.toolbarInset,
                      height: EditorUi.target, child: controls))
                : controls,
          );
        }),
      ),
    ),
  );

  Widget _desktopBody(BoxConstraints constraints) {
    final width = constraints.maxWidth;
    final split = _view == ViewMode.both && width > _dividerWidth;
    final available = (width - _dividerWidth).clamp(0.0, double.infinity).toDouble();
    final minimum = available < 440 ? available * .2 : 220.0;
    final leftWidth = (available * _editorFraction).clamp(minimum, available - minimum).toDouble();
    final showEditor = _view != ViewMode.preview;
    final showPreview = _view != ViewMode.editor && (width > _dividerWidth || _view == ViewMode.preview);
    if (showEditor) _editorLayoutWidth = split ? leftWidth : width;
    if (showPreview) _previewLayoutWidth = split ? available - leftWidth : width;
    // Keep the mounted viewport, but don't feed edits or new Markdown
    // configurations into its sliver while it is offstage.
    if (showPreview || _lastDesktopPreview == null) {
      _lastDesktopPreview = _preview(visible: showPreview);
    }
    // Stable sibling slots retain both subtrees and their ScrollPositions.
    // Hidden panes keep their last width so hiding does not reflow their text.
    return Stack(children: [
      Positioned(left: 0, top: 0, bottom: 0,
        width: _editorLayoutWidth ?? width,
        child: Offstage(offstage: !showEditor,
          child: ExcludeFocus(excluding: !showEditor, child: _editor(split: split)))),
      Positioned(right: 0, top: 0, bottom: 0,
        width: _previewLayoutWidth ?? width,
        child: Offstage(offstage: !showPreview,
          child: ExcludeFocus(excluding: !showPreview, child: _lastDesktopPreview!))),
      Positioned(left: leftWidth, top: 0, bottom: 0, width: _dividerWidth,
        child: Offstage(offstage: !split,
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: (details) => setState(() {
                _editorFraction = ((leftWidth + details.delta.dx) / available)
                    .clamp(minimum / available, 1 - minimum / available);
              }),
              child: const VerticalDivider(width: _dividerWidth, thickness: _dividerThickness),
            ),
          ),
        ),
      ),
      if (_panelOpen) Positioned(top: 8, right: 8,
        width: (width - 16).clamp(0, 410).toDouble(),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: (constraints.maxHeight - 16).clamp(0.0, double.infinity)),
          child: SingleChildScrollView(child: _findPanel()),
        )),
    ]);
  }

  Widget _findPanel() {
    final colors = Theme.of(context).colorScheme;
    final enabled = _find.current != null;
    final buttonStyle = EditorUi.button(context).copyWith(
      padding:const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal:8)));
    Widget field(bool replace) => TextField(
      contextMenuBuilder: editorTextMenu,
      key: replace ? _replacementKey : _queryKey,
      controller: replace ? _replacement : _query,
      focusNode: replace ? _replacementFocus : _queryFocus,
      onChanged: replace ? null : (_) => _refreshFind(anchor: 0),
      decoration: editorInputDecoration(context, replace ? '替换为' : '查找内容'),
    );
    Widget button(String tip, Widget icon, VoidCallback? action, {bool? selected})  =>
        EditorAction(tip:tip,selected:selected ?? false,onPressed:action,child:icon);
    final actions = Wrap(alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center, children: [
      Padding(padding: const EdgeInsets.only(right: 4),
        child: Text('${_find.index + 1}/${_find.hits.length}',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant))),
      button('区分大小写', const Text('Aa', style: TextStyle(fontSize: 14)),
        () { _find.matchCase = !_find.matchCase; _refreshFind(); }, selected: _find.matchCase),
      button('上一个', const EditorIcon(EditorSymbol.up,size:20), enabled ? () => _moveFind(-1) : null),
      button('下一个', const EditorIcon(EditorSymbol.down,size:20), enabled ? () => _moveFind(1) : null),
      button('关闭查找', const EditorIcon(EditorSymbol.close), _closeFind),
    ]);
    final replaceActions = Wrap(alignment: WrapAlignment.end, children: [
      TextButton(style: buttonStyle, onPressed: enabled ? () => _replaceFind(false) : null, child: const Text('替换')),
      TextButton(style: buttonStyle, onPressed: enabled ? () => _replaceFind(true) : null, child: const Text('全部替换')),
    ]);
    return Material(elevation: 3, color: colors.surfaceContainerLow,
      shape: Theme.of(context).popupMenuTheme.shape,
      child: Padding(padding: const EdgeInsets.all(6), child: LayoutBuilder(builder: (_, box) {
        final rows = [(field(false), actions), if (_replaceMode) (field(true), replaceActions)];
        final content = box.maxWidth < 320
            ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4, children: [for (final row in rows) ...[
                  row.$1, Align(alignment: Alignment.centerRight, child: row.$2),
                ]])
            : Table(
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                columnWidths: const {1: IntrinsicColumnWidth()},
                children: [for (final row in rows) TableRow(children: [
                  Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: row.$1),
                  ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth - 150),
                    child: Padding(padding: const EdgeInsets.only(left: 12), child: row.$2)),
                ])],
              );
        return Focus(onKeyEvent: (_, event) {
          if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
          final value = (_replacementFocus.hasFocus ? _replacement : _query).value;
          if (value.composing.isValid && !value.composing.isCollapsed) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.escape) {
            _closeFind();
          } else if (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter) {
            _moveFind(HardwareKeyboard.instance.isShiftPressed ? -1 : 1);
          } else { return KeyEventResult.ignored; }
          return KeyEventResult.handled;
        }, child: content);
      })));
  }

  @override
  Widget build(BuildContext context) {
    final mobile = !Platform.isWindows && (MediaQuery.sizeOf(context).width < 700 || Platform.isAndroid);
    final visible = mobile && _view == ViewMode.both ? ViewMode.editor : _view;
    final page = PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || _handlingExit) return;
        _handlingExit = true;
        try {
          if (await _canLeave() && mounted && Platform.isAndroid) {
            await SystemNavigator.pop();
          }
        } finally {
          _handlingExit = false;
        }
      },
      child: Scaffold(
        appBar: Platform.isWindows ? _windowsToolbar() : AppBar(
          title: Text(_documentLabel, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(tooltip: '新建', onPressed: _newFile, icon: const Icon(Icons.note_add_outlined)),
            IconButton(tooltip: '打开', onPressed: _open, icon: const Icon(Icons.folder_open_outlined)),
            IconButton(tooltip: '粘贴', onPressed: _paste, icon: const Icon(Icons.content_paste)),
            IconButton(tooltip: '保存', onPressed: _busy ? null : () => _save(), icon: const Icon(Icons.save_outlined)),
            PopupMenuButton<String>(
              tooltip: '更多',
              onSelected: (value) {
                if (value == 'saveAs') _save(saveAs: true);
                for (final mode in ThemeMode.values) {
        if (value == 'theme-${mode.name}') widget.onThemeSelected(mode);
      }
                if (value == 'reset') _setView(ViewMode.both, resetSplit: true);
              },
              itemBuilder: (context) => [
                editorChoice('saveAs', const EditorChoiceFace('另存为')),
                const PopupMenuDivider(),
                for (final mode in ThemeMode.values)
                  editorChoice('theme-${mode.name}', _themeChoice(mode)),
                editorChoice('reset', const EditorChoiceFace('恢复默认布局')),
              ],
            ),
          ],
        ),
        body: Column(children: [
          if (!Platform.isWindows)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: SegmentedButton<ViewMode>(
              segments: mobile
                  ? const [
                      ButtonSegment(value: ViewMode.editor, label: Text('编辑')),
                      ButtonSegment(value: ViewMode.preview, label: Text('预览')),
                    ]
                  : const [
                      ButtonSegment(value: ViewMode.both, label: Text('分栏')),
                      ButtonSegment(value: ViewMode.editor, label: Text('编辑')),
                      ButtonSegment(value: ViewMode.preview, label: Text('预览')),
                    ],
              selected: {visible},
              onSelectionChanged: (value) => _setView(value.first),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => mobile
                  ? (visible == ViewMode.preview ? _preview() : _editor())
                  : _desktopBody(constraints),
            ),
          ),
        ]),
      ),
    );
    if (!Platform.isWindows) return page;
    return CallbackShortcuts(
      bindings: {
        if (_panelOpen) const SingleActivator(LogicalKeyboardKey.escape): () {
          final composing = (_replacementFocus.hasFocus ? _replacement : _query).value.composing;
          if (!_fieldFocused || !composing.isValid || composing.isCollapsed) _closeFind();
        },
      },
      child: Focus(autofocus: true, child: page),
    );
  }
}
