import 'package:flutter/material.dart';

/// 메모용 가벼운 마크다운 표시.
/// 제목(#, ##, ###) · 굵게(**) · 기울임(* 또는 _) · 취소선(~~) · `코드` · [링크](주소)
/// 목록(-, *, 1.) · 체크박스(- [ ], - [x]) · 인용(>) · 구분선(---) · ``` 코드 블록
class MemoMarkdown extends StatelessWidget {
  const MemoMarkdown({super.key, required this.text, required this.style, this.onToggle});
  final String text;
  final TextStyle style;

  /// 체크박스를 눌렀을 때: 원문의 몇 번째 줄인지 알려 준다
  final void Function(int line)? onToggle;

  static final _check = RegExp(r'^(\s*)[-*+] \[( |x|X)\] (.*)$');
  static final _bullet = RegExp(r'^(\s*)[-*+] (.*)$');
  static final _number = RegExp(r'^(\s*)(\d+)[.)] (.*)$');
  static final _heading = RegExp(r'^(#{1,3}) (.*)$');
  static final _rule = RegExp(r'^\s*([-*_])(\s*\1){2,}\s*$');

  /// 원문에서 line번째 줄의 체크박스를 켜고 끈 새 글
  static String toggled(String text, int line) {
    final lines = text.split('\n');
    if (line < 0 || line >= lines.length) return text;
    final m = _check.firstMatch(lines[line]);
    if (m == null) return text;
    final at = lines[line].indexOf('[') + 1;
    lines[line] = lines[line].replaceRange(at, at + 1, m[2] == ' ' ? 'x' : ' ');
    return lines.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final fg = style.color ?? Theme.of(context).colorScheme.onSurface;
    final size = style.fontSize ?? 15;
    final mono = style.copyWith(fontFamily: 'Consolas', fontFamilyFallback: const ['monospace'], fontSize: size * .93);
    final lines = text.split('\n');
    final out = <Widget>[];
    var inCode = false;
    final code = <String>[];

    Widget indent(int spaces, Widget lead, Widget body) => Padding(
      padding: EdgeInsets.only(left: (spaces ~/ 2) * size * 1.1, top: 1, bottom: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: size * 1.5, child: lead),
          Expanded(child: body),
        ],
      ),
    );

    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (l.trimLeft().startsWith('```')) {
        if (inCode) {
          out.add(
            Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(vertical: 3),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(color: fg.withValues(alpha: .08), borderRadius: BorderRadius.circular(6)),
              child: Text(code.join('\n'), style: mono),
            ),
          );
          code.clear();
        }
        inCode = !inCode;
        continue;
      }
      if (inCode) {
        code.add(l);
        continue;
      }
      if (l.trim().isEmpty) {
        out.add(SizedBox(height: size * .55));
        continue;
      }
      if (_rule.hasMatch(l)) {
        out.add(Divider(height: size, thickness: 1, color: fg.withValues(alpha: .25)));
        continue;
      }
      final h = _heading.firstMatch(l);
      if (h != null) {
        final scale = const [1.5, 1.28, 1.12][h[1]!.length - 1];
        out.add(
          Padding(
            padding: EdgeInsets.only(top: size * .2, bottom: size * .15),
            child: Text.rich(
              _inline(h[2]!, style.copyWith(fontSize: size * scale, fontWeight: FontWeight.w700, height: 1.25), fg),
            ),
          ),
        );
        continue;
      }
      final c = _check.firstMatch(l);
      if (c != null) {
        final done = c[2] != ' ';
        out.add(
          indent(
            c[1]!.length,
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle == null ? null : () => onToggle!(i),
              child: Padding(
                padding: EdgeInsets.only(top: size * .2),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Icon(
                    done ? Icons.check_box : Icons.check_box_outline_blank,
                    size: size * 1.15,
                    color: fg.withValues(alpha: done ? .5 : .8),
                    semanticLabel: done ? '끝냄' : '할 일',
                  ),
                ),
              ),
            ),
            Text.rich(
              _inline(
                c[3]!,
                done ? style.copyWith(decoration: TextDecoration.lineThrough, color: fg.withValues(alpha: .5)) : style,
                fg,
              ),
            ),
          ),
        );
        continue;
      }
      final n = _number.firstMatch(l);
      if (n != null) {
        out.add(indent(n[1]!.length, Text('${n[2]}.', style: style), Text.rich(_inline(n[3]!, style, fg))));
        continue;
      }
      final b = _bullet.firstMatch(l);
      if (b != null) {
        out.add(indent(b[1]!.length, Text('•', style: style), Text.rich(_inline(b[2]!, style, fg))));
        continue;
      }
      if (l.trimLeft().startsWith('>')) {
        out.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.only(left: 8),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: fg.withValues(alpha: .35), width: 3)),
            ),
            child: Text.rich(
              _inline(l.trimLeft().substring(1).trimLeft(), style.copyWith(color: fg.withValues(alpha: .75)), fg),
            ),
          ),
        );
        continue;
      }
      out.add(Text.rich(_inline(l, style, fg)));
    }
    if (inCode && code.isNotEmpty) out.add(Text(code.join('\n'), style: mono));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: out);
  }

  static final _token = RegExp(
    r'(\*\*(.+?)\*\*)|(~~(.+?)~~)|(`([^`]+)`)|(\[([^\]]+)\]\(([^)]+)\))|(\*([^*\s][^*]*?)\*)|(\b_([^_\s][^_]*?)_\b)',
  );

  /// 한 줄 안의 굵게·기울임·취소선·코드·링크
  static TextSpan _inline(String s, TextStyle base, Color fg) {
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in _token.allMatches(s)) {
      if (m.start > at) spans.add(TextSpan(text: s.substring(at, m.start)));
      if (m[2] != null) {
        spans.add(_inline(m[2]!, base.copyWith(fontWeight: FontWeight.w700), fg));
      } else if (m[4] != null) {
        spans.add(_inline(m[4]!, base.copyWith(decoration: TextDecoration.lineThrough), fg));
      } else if (m[6] != null) {
        spans.add(
          TextSpan(
            text: m[6],
            style: TextStyle(
              fontFamily: 'Consolas',
              fontFamilyFallback: const ['monospace'],
              backgroundColor: fg.withValues(alpha: .1),
            ),
          ),
        );
      } else if (m[8] != null) {
        spans.add(
          TextSpan(
            text: m[8],
            style: const TextStyle(decoration: TextDecoration.underline),
          ),
        );
      } else if (m[11] != null) {
        spans.add(_inline(m[11]!, base.copyWith(fontStyle: FontStyle.italic), fg));
      } else if (m[13] != null) {
        spans.add(_inline(m[13]!, base.copyWith(fontStyle: FontStyle.italic), fg));
      }
      at = m.end;
    }
    if (at < s.length) spans.add(TextSpan(text: s.substring(at)));
    return TextSpan(style: base, children: spans);
  }
}
