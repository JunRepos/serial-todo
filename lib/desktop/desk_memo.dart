import 'dart:async';

import 'package:flutter/material.dart';

import 'desk_bridge.dart';
import 'desk_frame.dart';
import 'desk_store.dart';

/// 메모지 색: (이름, 밝은 바탕, 어두운 바탕)
const memoColors = <(String, Color, Color)>[
  ('노랑', Color(0xFFFFF4B8), Color(0xFF4A4320)),
  ('초록', Color(0xFFD9F2D0), Color(0xFF24402B)),
  ('분홍', Color(0xFFFFDDE6), Color(0xFF4A2630)),
  ('파랑', Color(0xFFD6E8FF), Color(0xFF1F3550)),
  ('흰색', Color(0xFFFBFBF9), Color(0xFF1E211F)),
];

/// 바탕화면 메모: 스티커 메모처럼 아무 글이나 적어 두는 창.
/// 적는 대로 이 PC에 저장된다(%APPDATA%\SerialTodo\desk_memo.json).
class DeskMemo extends StatefulWidget {
  const DeskMemo({super.key, this.store});

  /// 테스트에서 저장소를 바꿔 끼울 수 있게
  final DeskStore? store;

  @override
  State<DeskMemo> createState() => _DeskMemoState();
}

class _DeskMemoState extends State<DeskMemo> {
  late final DeskStore _store = widget.store ?? DeskStore('memo');
  late final TextEditingController _c = TextEditingController(text: _store.get<String>('text') ?? '');
  final _focus = FocusNode();
  Timer? _save;
  late int _color = (_store.get<int>('color') ?? 0).clamp(0, memoColors.length - 1);
  late double _size = (_store.get<num>('size') ?? 15).toDouble().clamp(11, 28);

  void _changed(String _) {
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 400), _flush);
  }

  void _flush() {
    _save?.cancel();
    _save = null;
    _store.set('text', _c.text);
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
    return DeskFrame(
      title: const Text('메모'),
      background: bg,
      showSync: false,
      actions: [
        PopupMenuButton<int>(
          tooltip: '메모지 색',
          icon: Icon(Icons.palette_outlined, size: 18, color: fg.withValues(alpha: .7)),
          onSelected: (i) => setState(() {
            _color = i;
            _store.set('color', i);
          }),
          itemBuilder: (_) => [
            for (final (i, m) in memoColors.indexed)
              PopupMenuItem(
                value: i,
                child: Row(
                  children: [
                    Container(
                      width: 18,
                      height: 18,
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
          ],
        ),
        PopupMenuButton<double>(
          tooltip: '글자 크기',
          icon: Icon(Icons.format_size, size: 18, color: fg.withValues(alpha: .7)),
          onSelected: (s) => setState(() {
            _size = s;
            _store.set('size', s);
          }),
          itemBuilder: (_) => [
            for (final (label, s) in const [('작게', 13.0), ('보통', 15.0), ('크게', 18.0), ('아주 크게', 22.0)])
              CheckedPopupMenuItem(value: s, checked: _size == s, child: Text(label)),
          ],
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: TextField(
          controller: _c,
          focusNode: _focus,
          onTap: DeskNative.activate,
          onChanged: _changed,
          expands: true,
          maxLines: null,
          textAlignVertical: TextAlignVertical.top,
          keyboardType: TextInputType.multiline,
          cursorColor: fg,
          style: TextStyle(fontSize: _size, height: 1.45, color: fg),
          decoration: InputDecoration(
            hintText: '여기에 적어 두세요',
            hintStyle: TextStyle(color: fg.withValues(alpha: .4)),
            filled: false,
            border: InputBorder.none,
            isCollapsed: true,
          ),
        ),
      ),
    );
  }
}
