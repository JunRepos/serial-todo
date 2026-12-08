import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../logic/graph.dart';
import '../models/item.dart';
import '../ui/app_scope.dart';
import '../ui/auth_page.dart';
import '../ui/cal_chips.dart';
import '../ui/common.dart';
import '../ui/event_sheet.dart';
import '../ui/item_sheet.dart';
import '../ui/theme.dart';
import 'desk_frame.dart';
import 'desk_main.dart';
import 'updater.dart';

/// 바탕화면 캘린더: 월간 달력 칸마다 그날 일정과 마감인 할 일을 색 막대로 보여 준다.
class DeskCalendar extends StatefulWidget {
  const DeskCalendar({super.key});

  @override
  State<DeskCalendar> createState() => _DeskCalendarState();
}

class _DeskCalendarState extends State<DeskCalendar> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  /// 사용자가 달을 넘기지 않았으면 달이 바뀔 때 저절로 이번 달을 따라간다
  bool _following = true;
  double _wheel = 0;
  DateTime _wheelAt = DateTime(2000);

  bool _loadedPrefs = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedPrefs) return;
    _loadedPrefs = true;
    final prefs = context.getInheritedWidgetOfExactType<AppScope>()?.prefs;
    showCalTasks.value = prefs?.getBool(kShowCalTasks) ?? true;
    showCalTasks.addListener(_onToggle);
  }

  void _onToggle() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    showCalTasks.removeListener(_onToggle);
    super.dispose();
  }

  void _shift(int n) => setState(() {
    _following = false;
    _month = DateTime(_month.year, _month.month + n);
  });

  @override
  Widget build(BuildContext context) {
    final data = DeskScope.of(context);
    if (!data.signedIn) {
      return const DeskFrame(title: Text('할일이많아'), child: AuthPage());
    }
    final now = DateTime.now();
    if (_following) _month = DateTime(now.year, now.month);
    final isThisMonth = _month.year == now.year && _month.month == now.month;
    final roomy = MediaQuery.sizeOf(context).width >= 400;
    return DeskFrame(
      title: Text(DateFormat('yyyy년 M월', 'ko').format(_month)),
      // 어느 버전을 쓰고 있는지 한눈에
      subtitle: appBuild > 0 ? const Text('버전 1.0.$appBuild') : null,
      actions: [
        if (!isThisMonth)
          TextButton(
            onPressed: () => setState(() => _following = true),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            child: const Text('오늘'),
          ),
        // 창이 좁으면 덜 쓰는 버튼(할 일 표시·로그아웃)은 접는다
        if (roomy)
          ValueListenableBuilder<bool>(
            valueListenable: showCalTasks,
            builder: (context, on, _) => DeskIconButton(
              icon: on ? Icons.task_alt : Icons.remove_done,
              tooltip: on ? '날짜별 할 일 숨기기 (일정만 보기)' : '날짜별 할 일 보이기',
              onTap: () {
                showCalTasks.value = !on;
                context.getInheritedWidgetOfExactType<AppScope>()?.prefs.setBool(kShowCalTasks, !on);
              },
            ),
          ),
        DeskIconButton(icon: Icons.chevron_left, tooltip: '지난달', onTap: () => _shift(-1)),
        DeskIconButton(icon: Icons.chevron_right, tooltip: '다음달', onTap: () => _shift(1)),
        if (roomy)
          DeskIconButton(
            icon: Icons.logout,
            tooltip: '로그아웃',
            onTap: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('로그아웃할까요?'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('로그아웃')),
                  ],
                ),
              );
              if (ok == true) await Supabase.instance.client.auth.signOut();
            },
          ),
      ],
      // 마우스 휠로 달 넘기기
      child: Listener(
        onPointerSignal: (e) {
          if (e is! PointerScrollEvent) return;
          // 터치패드는 한 번 쓸 때 이벤트가 수십 개 온다: 모아서 한 달씩, 너무 빠르지 않게
          _wheel += e.scrollDelta.dy;
          final t = DateTime.now();
          if (_wheel.abs() >= 80 && t.difference(_wheelAt).inMilliseconds > 250) {
            _shift(_wheel > 0 ? 1 : -1);
            _wheel = 0;
            _wheelAt = t;
          }
        },
        child: Column(
          children: [
            const UpdateBanner(),
            Expanded(
              child: _MonthGrid(month: _month, graph: data.graph, onDay: (d) => showDayDialog(context, d)),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.month, required this.graph, required this.onDay});
  final DateTime month;
  final Graph graph;
  final void Function(DateTime) onDay;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final byDue = graph.byDate;
    final first = DateTime(month.year, month.month);
    final start = first.subtract(Duration(days: first.weekday % 7)); // 일요일 시작
    final todayKey = dateKey(DateTime.now());

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
      child: Column(
        children: [
          Row(
            children: [
              for (final (i, w) in ['일', '월', '화', '수', '목', '금', '토'].indexed)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      w,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: i == 0 ? Tone.danger(context) : Tone.muted(context),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Expanded(
            child: Column(
              children: [
                for (var r = 0; r < 6; r++)
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var c = 0; c < 7; c++)
                          Expanded(
                            child: Builder(
                              builder: (context) {
                                final d = DateTime(start.year, start.month, start.day + r * 7 + c);
                                final key = dateKey(d);
                                return _DayCell(
                                  day: d,
                                  inMonth: d.month == month.month,
                                  today: key == todayKey,
                                  items: calCellItems(byDue[key]),
                                  graph: graph,
                                  onTap: () => onDay(d),
                                  scheme: scheme,
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.inMonth,
    required this.today,
    required this.items,
    required this.graph,
    required this.onTap,
    required this.scheme,
  });

  final DateTime day;
  final bool inMonth, today;
  final List<Item> items;
  final Graph graph;
  final VoidCallback onTap;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final muted = Tone.muted(context);
    final sunday = day.weekday == DateTime.sunday;
    final numColor = !inMonth
        ? muted.withValues(alpha: 0.45)
        : today
        ? scheme.onPrimary
        : sunday
        ? Tone.danger(context)
        : scheme.onSurface;
    final overdue = dday(dateKey(day))! < 0;

    return Padding(
      padding: const EdgeInsets.all(1.5),
      child: Material(
        color: today ? scheme.primaryContainer.withValues(alpha: 0.55) : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 3, 3, 2),
            // 칸이 아주 작아도 넘침 오류 없이 잘려 보이도록 Stack으로 쌓는다
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: today
                        ? BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(8))
                        : null,
                    child: Text(
                      '${day.day}',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: numColor, height: 1.4),
                    ),
                  ),
                ),
                // 구글 캘린더처럼 항목마다 색 막대로
                Positioned.fill(
                  top: 19,
                  child: CalChipStack(items: items, graph: graph, past: overdue, faded: !inMonth),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 날짜를 누르면: 그날 일정·마감 할 일 목록 + 일정(또는 그날 마감 할 일) 추가
Future<void> showDayDialog(BuildContext context, DateTime day) {
  final data = DeskScope.of(context);
  final key = dateKey(day);
  final title = DateFormat('M월 d일 (E)', 'ko').format(day);
  final c = TextEditingController();
  final asEvent = ValueNotifier(true);
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      void submit() {
        final t = c.text.trim();
        if (t.isEmpty) return;
        data.add(t, due: key, event: asEvent.value);
        c.clear();
      }

      return AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
        contentPadding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        title: Row(
          children: [
            Expanded(child: Text(title, style: const TextStyle(fontSize: 17))),
            IconButton(tooltip: '닫기', icon: const Icon(Icons.close, size: 18), onPressed: () => Navigator.pop(ctx)),
          ],
        ),
        content: SizedBox(
          width: 360,
          child: ListenableBuilder(
            listenable: Listenable.merge([data, asEvent]),
            builder: (context, _) {
              final g = data.graph;
              final items = g.byDate[key] ?? const <Item>[];
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                      child: Text('이날 일정이나 마감인 할 일이 없어요.', style: TextStyle(color: Tone.muted(context))),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 260),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final it in items)
                            it.isEvent
                                ? DeskEventRow(it: it, onOpen: openItemSheet)
                                : DeskItemRow(it: it, graph: g, onOpen: openItemSheet),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final (ev, label) in [(true, '일정'), (false, '할 일')])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(label),
                            selected: asEvent.value == ev,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => asEvent.value = ev,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: c,
                          autofocus: true,
                          decoration: InputDecoration(
                            hintText: asEvent.value ? '일정 추가' : '이날 마감인 할 일 추가',
                            isDense: true,
                          ),
                          onSubmitted: (_) => submit(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ListenableBuilder(
                        listenable: c,
                        builder: (context, _) =>
                            FilledButton(onPressed: c.text.trim().isEmpty ? null : submit, child: const Text('추가')),
                      ),
                      // 시간·장소·알림까지 정해서 추가
                      if (asEvent.value)
                        IconButton(
                          tooltip: '시간·장소·알림 정하기',
                          icon: const Icon(Icons.tune, size: 18),
                          onPressed: () {
                            final t = c.text.trim();
                            c.clear();
                            openEventEditor(context, day: day, title: t);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
              );
            },
          ),
        ),
      );
    },
  );
}

/// 일정 줄: 색 막대 · 제목. 누르면 편집.
class DeskEventRow extends StatelessWidget {
  const DeskEventRow({super.key, required this.it, this.onOpen});
  final Item it;
  final Future<void> Function(BuildContext, String)? onOpen;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onOpen == null ? null : () => onOpen!(context, it.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 40,
              child: Center(
                child: Container(
                  width: 4,
                  height: 20,
                  decoration: BoxDecoration(
                    color: eventColor(context, it.colorKey),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 6, right: 10),
              child: Text(it.eventSummary, maxLines: 1, style: TextStyle(fontSize: 11.5, color: Tone.muted(context))),
            ),
          ],
        ),
      ),
    );
  }
}

/// 위젯 공용 항목 줄: 완료 체크 · 제목/경로 · 배지 · ★
class DeskItemRow extends StatelessWidget {
  const DeskItemRow({
    super.key,
    required this.it,
    required this.graph,
    this.onOpen,
    this.showPath = true,
    this.dateButton = false,
  });

  /// 날짜를 정하는 버튼을 보일지 (할 일 창)
  final bool dateButton;
  final Item it;
  final Graph graph;
  final Future<void> Function(BuildContext, String)? onOpen;

  /// 계열 안에서 보여 줄 때는 상위 경로를 생략한다
  final bool showPath;

  @override
  Widget build(BuildContext context) {
    final data = DeskScope.of(context);
    final done = graph.isDone(it.id);
    final leaf = graph.isLeaf(it.id);
    final path = showPath ? graph.path(it.id) : '';
    final badges = itemBadges(context, graph, it);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onOpen == null ? null : () => onOpen!(context, it.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            if (leaf)
              StatusCheck(
                status: it.status,
                blocked: graph.blockers(it.id).isNotEmpty,
                onTap: () => data.toggleDone(it.id),
              )
            else
              const SizedBox(width: 40, child: Icon(Icons.folder_outlined, size: 18)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    it.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      color: done ? Tone.muted(context) : null,
                      decoration: done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  if (path.isNotEmpty || badges.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        children: [
                          if (path.isNotEmpty)
                            Flexible(
                              child: Text(
                                path,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, color: Tone.muted(context)),
                              ),
                            ),
                          for (final b in badges.take(2)) Padding(padding: const EdgeInsets.only(left: 4), child: b),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (dateButton && !done) DeskDateButton(due: it.due, onPick: (d) => data.setDue(it.id, d)),
            if (leaf && !done)
              IconButton(
                tooltip: it.today ? '오늘 할 일에서 빼기' : '오늘 할 일로',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: () => data.toggleToday(it.id),
                icon: Icon(
                  it.today ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: it.today ? Tone.warn(context) : Tone.muted(context),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 날짜 정하기 버튼: 빠른 선택(오늘·내일…)과 날짜 고르기, 지우기.
/// [label]을 주면 글자가 있는 버튼으로(추가 줄), 없으면 작은 아이콘으로(목록 줄) 그린다.
class DeskDateButton extends StatelessWidget {
  const DeskDateButton({super.key, required this.due, required this.onPick, this.label = false});
  final String? due;
  final void Function(String? due) onPick;
  final bool label;

  @override
  Widget build(BuildContext context) {
    final has = due != null && due!.isNotEmpty;
    final color = has ? Theme.of(context).colorScheme.primary : Tone.muted(context);
    final short = has ? DateFormat('M/d').format(DateTime.tryParse(due!) ?? DateTime.now()) : '날짜';
    return PopupMenuButton<String>(
      tooltip: has ? '날짜 바꾸기 ($due)' : '날짜 정하기',
      padding: EdgeInsets.zero,
      onSelected: (v) async {
        if (v == 'none') return onPick(null);
        if (v != 'pick') return onPick(v);
        final now = DateTime.now();
        final small = MediaQuery.sizeOf(context).height < 560 || MediaQuery.sizeOf(context).width < 340;
        final d = await showDatePicker(
          context: context,
          initialDate: DateTime.tryParse(due ?? '') ?? now,
          firstDate: DateTime(now.year - 2),
          lastDate: DateTime(now.year + 10),
          // 창이 작으면 달력 대신 날짜를 적는 작은 창으로
          initialEntryMode: small ? DatePickerEntryMode.inputOnly : DatePickerEntryMode.calendar,
        );
        if (d != null) onPick(dateKey(d));
      },
      itemBuilder: (_) => [
        for (final (name, d) in duePresets())
          PopupMenuItem(
            value: dateKey(d),
            height: 36,
            child: Row(
              children: [
                Expanded(child: Text(name)),
                Text(DateFormat('M/d (E)', 'ko').format(d), style: TextStyle(fontSize: 12, color: Tone.muted(context))),
              ],
            ),
          ),
        const PopupMenuItem(value: 'pick', height: 36, child: Text('날짜 고르기…')),
        if (has) const PopupMenuItem(value: 'none', height: 36, child: Text('날짜 지우기')),
      ],
      child: label
          ? Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.event_outlined, size: 16, color: color),
                  const SizedBox(width: 4),
                  Text(
                    short,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color),
                  ),
                ],
              ),
            )
          : Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(has ? Icons.event : Icons.event_outlined, size: 17, color: color),
            ),
    );
  }
}

/// 새 버전이 있으면 캘린더 창 위쪽에 뜨는 한 줄. 누르면 받아서 설치하고 다시 켠다.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Updater.instance;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final info = u.info;
        if (info == null || u.state == UpdateState.idle) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        final busy = u.state == UpdateState.downloading;
        final text = switch (u.state) {
          UpdateState.downloading => '새 버전을 받는 중… ${(u.progress * 100).round()}%',
          UpdateState.failed => '업데이트를 받지 못했어요. 다시 해 보세요.',
          _ => '새 버전 ${info.version}이 나왔어요.',
        };
        return Container(
          margin: const EdgeInsets.fromLTRB(8, 0, 8, 6),
          padding: const EdgeInsets.only(left: 12, right: 4),
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(Icons.system_update_alt, size: 16, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.all(10),
                  child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                )
              else
                TextButton(
                  onPressed: u.install,
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  child: Text(u.state == UpdateState.failed ? '다시 시도' : '업데이트'),
                ),
            ],
          ),
        );
      },
    );
  }
}
