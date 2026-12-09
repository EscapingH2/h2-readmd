import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'editor_ui_theme.dart';

enum EditorSymbol {
  columns('columns-2'),
  edit('pencil'),
  preview('eye'),
  undo('undo-2'),
  redo('redo-2'),
  textGroup('type'),
  paragraphGroup('align-left'),
  blockGroup('blocks'),
  insertGroup('square-plus-corner'),
  link('link'),
  image('image'),
  imageOff('image-off'),
  table('table-2'),
  rowAbove('rows-2-plus-top'),
  rowBelow('rows-2-plus-bottom'),
  columnLeft('columns-2-plus-left'),
  columnRight('columns-2-plus-right'),
  trash('trash-2'),
  alignCenter('align-center'),
  alignRight('align-right'),
  folder('folder-open'),
  save('save'),
  more('ellipsis-vertical'),
  bold('bold'),
  italic('italic'),
  strike('strikethrough'),
  code('code'),
  bullet('list'),
  ordered('list-ordered'),
  task('list-checks'),
  quote('text-quote'),
  block('braces'),
  rule('minus'),
  up('chevron-up'),
  down('chevron-down'),
  close('x'),
  check('check');

  const EditorSymbol(this.asset);
  final String asset;
}

class EditorIcon extends StatelessWidget {
  const EditorIcon(this.symbol, {super.key, this.size = EditorUi.icon});
  final EditorSymbol symbol;
  final double size;
  @override
  Widget build(BuildContext context) =>
      SvgPicture.asset('assets/lucide/${symbol.asset}.svg',
          width: size,
          height: size,
          excludeFromSemantics: true,
          colorFilter: ColorFilter.mode(
              IconTheme.of(context).color ??
                  Theme.of(context).colorScheme.onSurface,
              BlendMode.srcIn));
}
