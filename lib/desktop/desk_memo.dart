import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'desk_bridge.dart';
import 'desk_frame.dart';
import 'desk_store.dart';
import 'memo_markdown.dart';

/// 메모지 색: (이름, 밝은 바탕, 어두운 바탕)
const memoColors = <(String, Color, Color)>[
  ('노랑', Color(0xFFFFF4B8), Color(0xFF4A4320)),
  ('초록', Color(0xFFD9F2D0), Color(0xFF24402B)),
  ('분홍', Color(0xFFFFDDE6), Color(0xFF4A2630)),
  ('파랑', Color(0xFFD6E8FF), Color(0xFF1F3550)),
  ('흰색', Color(0xFFFBFBF9), Color(0xFF1E211F)),
];

const _sizes = [('작게', 13.0), ('보통', 15.0), ('크게', 18.0), ('아주 크게', 22.0)];

/// 바탕화면 메모: 스티커 메모처럼 아무 글이나 적어 두는 창. 여러 장을 띄울 수 있다.
/// 적는 대로 이 PC에 저장된다(%APPDATA%\SerialTodo\desk_<이름>.json).
/// 평소에는 마크다운으로 꾸며 보여 주고, 글을 누르면 원문을 고친다.
class DeskMemo extends StatefulWidget {
  const DeskMemo({super.key, this.name = 'memo', this.store});

  /// 어느 메모인지 (저장 파일 이름)
  final String name;

  /// 테스트에서 저장소를 바꿔 끼울 수 있게
  final DeskStore? store;

  @override
  State<DeskMemo> createState() => _DeskMemoState();
}

class _DeskMemoState extends State<DeskMemo> {
  late final DeskStore _store = widget.store ?? DeskStore(widget.name);
  late final TextEditingController _c = TextEditingController(text: _store.get<String>('text') ?? '');
  late final FocusNode _focus = FocusNode(onKeyEvent: _onKey);
  Timer? _save;
  late int _color = (_store.get<int>('color') ?? 0).clamp(0, memoColors.length - 1);
  late double _size = (_store.get<num>('size') ?? 15).toDouble().clamp(11, 28);

  /// 고치는 중인지. 비어 있으면 바로 적을 수 있게 편집으로 시작한다.
  late bool _editing = _c.text.trim().isEmpty;

  @override
  void initState() {
    super.initState();
    // 다른 창을 누르는 등 입력을 떠나면 꾸며 보기로 돌아간다
    _focus.addListener(() {
      if (!_focus.hasFocus && _editing && _c.text.trim().isNotEmpty) _setEditing(false);
    });
  }

  KeyEventResult _onKey(FocusNode n, KeyEvent e) {
    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape && _c.text.trim().isNotEmpty) {
      _setEditing(false);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _setEditing(bool on) {
    if (!mounted || _editing == on) return;
    if (!on) _flush();
    setState(() => _editing = on);
    if (on) {
      DeskNative.activate();
      WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
    }
  }

  void _changed(String _) {
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 400), _flush);
  }

  void _flush() {
    _save?.cancel();
    _save = null;
    _store.set('text', _c.text);
  }

  void _toggleCheck(int line) {
    setState(() => _c.text = MemoMarkdown.toggled(_c.text, line));
    _flush();
  }

  Future<void> _delete() async {
    if (_c.text.trim().isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('이 메모를 없앨까요?'),
          content: const Text('적어 둔 내용도 함께 지워집니다.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('없애기')),
          ],
        ),
      );
      if (ok != true) return;
    }
    _save?.cancel();
    _save = null;
    _store.delete();
    await DeskNative.deleteMemo();
  }

  @override
  void dispose() {
    if (_save != null) _flush();
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = memoColors[_color];
    final bg = dark ? c.$3 : c.$2;
    final fg = dark ? const Color(0xFFF1F1EC) : const Color(0xFF22241F);
    final icon = fg.withValues(alpha: .7);
    final style = TextStyle(fontSize: _size, height: 1.45, color: fg);
    // 첫 줄을 창 제목으로 (마크다운 기호는 뗀다)
    final first = _c.text.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
    final title = first.replaceAll(RegExp(r'^[#>\-*+\s]+|\[[ xX]\]\s*|[*_`~]'), '').trim();

    return DeskFrame(
      title: Text(title.isEmpty ? '메모' : title),
      background: bg,
      showSync: false,
      actions: [
        DeskIconButton(
          icon: _editing ? Icons.check : Icons.edit_outlined,
          tooltip: _editing ? '다 적었어요 (Esc)' : '고치기',
          onTap: () => _setEditing(!_editing),
        ),
        DeskIconButton(icon: Icons.add, tooltip: '새 메모', onTap: DeskNative.newMemo),
        PopupMenuButton<String>(
          tooltip: '색 · 글자 크기 · 없애기',
          icon: Icon(Icons.more_horiz, size: 18, color: icon),
          onSelected: (v) {
            if (v == 'delete') {
              _delete();
            } else if (v.startsWith('c')) {
              setState(() => _color = int.parse(v.substring(1)));
              _store.set('color', _color);
            } else if (v.startsWith('s')) {
              setState(() => _size = double.parse(v.substring(1)));
              _store.set('size', _size);
            }
          },
          itemBuilder: (_) => [
            for (final (i, m) in memoColors.indexed)
              PopupMenuItem(
                value: 'c$i',
                height: 36,
                child: Row(
                  children: [
                    Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: m.$2,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.black26),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(m.$1),
                    if (i == _color) ...[const Spacer(), const Icon(Icons.check, size: 16)],
                  ],
                ),
              ),
            const PopupMenuDivider(),
            for (final (label, s) in _sizes)
              PopupMenuItem(
                value: 's$s',
                height: 36,
                child: Row(
                  children: [
                    Text('글자 $label'),
                    if (_size == s) ...[const Spacer(), const Icon(Icons.check, size: 16)],
                  ],
                ),
              ),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'delete', height: 36, child: Text('이 메모 없애기')),
          ],
        ),
      ],
      child: _editing
          ? Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: TextField(
                controller: _c,
                focusNode: _focus,
                autofocus: true,
                onTap: DeskNative.activate,
                onChanged: _changed,
                expands: true,
                maxLines: null,
                textAlignVertical: TextAlignVertical.top,
                keyboardType: TextInputType.multiline,
                cursorColor: fg,
                style: style,
                decoration: InputDecoration(
                  hintText: '여기에 적어 두세요\n# 제목  **굵게**  - 목록  - [ ] 할 일',
                  hintStyle: TextStyle(color: fg.withValues(alpha: .4)),
                  filled: false,
                  border: InputBorder.none,
                  isCollapsed: true,
                ),
              ),
            )
          // 꾸며 보기: 글을 누르면 고치기, 체크박스는 바로 켜고 끈다
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _setEditing(true),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
                child: SizedBox(
                  width: double.infinity,
                  child: MemoMarkdown(text: _c.text, style: style, onToggle: _toggleCheck),
                ),
              ),
            ),
    );
  }
}
