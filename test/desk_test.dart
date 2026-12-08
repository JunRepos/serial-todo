import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:serial_todo/desktop/desk_bridge.dart';
import 'package:serial_todo/desktop/desk_calendar.dart';
import 'package:serial_todo/desktop/desk_main.dart';
import 'package:serial_todo/desktop/desk_memo.dart';
import 'package:serial_todo/desktop/desk_store.dart';
import 'package:serial_todo/desktop/memo_markdown.dart';
import 'package:serial_todo/desktop/updater.dart';
import 'package:serial_todo/desktop/desk_todo.dart';
import 'package:serial_todo/logic/graph.dart';
import 'package:serial_todo/models/item.dart';
import 'package:serial_todo/ui/common.dart';
import 'package:serial_todo/ui/theme.dart';

/// 네이티브·서버 없이 위젯 화면만 확인하는 가짜 데이터
class FakeData extends DeskData {
  FakeData(List<Item> items) : _items = items;
  final List<Item> _items;
  final added = <(String, String?, bool, bool)>[];

  @override
  Graph get graph => Graph(_items);
  @override
  bool signedIn = true;
  @override
  bool get ready => true;
  @override
  DeskSync get sync => DeskSync.synced;
  @override
  int get pending => 0;

  @override
  void toggleDone(String id) {
    final it = _items.firstWhere((e) => e.id == id);
    it.status = it.status == 'done' ? 'todo' : 'done';
    it.doneAt = it.status == 'done' ? DateTime.now().toUtc() : null;
    notifyListeners();
  }

  @override
  void toggleToday(String id) {
    final it = _items.firstWhere((e) => e.id == id);
    it.today = !it.today;
    notifyListeners();
  }

  @override
  void setDue(String id, String? due) {
    _items.firstWhere((e) => e.id == id).due = due;
    notifyListeners();
  }

  @override
  void add(String title, {String? due, bool today = false, bool event = false}) {
    added.add((title, due, today, event));
    _items.add(
      Item(id: 'n${added.length}', title: title, due: due, today: today, sort: 99, level: event ? Item.eventLevel : 0),
    );
    notifyListeners();
  }

  @override
  void refresh() {}
}

List<Item> _items() {
  final today = dateKey(DateTime.now());
  return [
    Item(id: 'g', title: '여행 준비', sort: 1, due: today),
    Item(id: 'a', parentId: 'g', level: 1, sort: 1, title: '숙소 예약', today: true, due: today),
    Item(id: 'b', parentId: 'g', level: 1, sort: 2, title: '짐 싸기'),
    Item(id: 'c', title: '물 마시기', sort: 2),
  ];
}

Widget _wrap(DeskData data, Widget child, Brightness b) => DeskScope(
  data: data,
  child: MaterialApp(
    theme: buildTheme(b),
    locale: const Locale('ko'),
    supportedLocales: const [Locale('ko')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: child,
  ),
);

void main() {
  setUpAll(() => initializeDateFormatting('ko'));

  for (final b in Brightness.values) {
    for (final size in [const Size(340, 460), const Size(240, 220)]) {
      testWidgets('할 일 창 ${size.width.toInt()} ${b.name}', (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final data = FakeData(_items());
        await t.pumpWidget(_wrap(data, const DeskTodo(), b));
        await t.pump();
        expect(find.text('할 일'), findsOneWidget);
        if (size.height > 300) {
          expect(find.text('숙소 예약'), findsOneWidget);
          expect(find.text('짐 싸기'), findsOneWidget);
        }
      });

      testWidgets('캘린더 창 ${size.width.toInt()} ${b.name}', (t) async {
        t.view.physicalSize = size.width < 300 ? const Size(260, 240) : const Size(520, 460);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(_wrap(FakeData(_items()), const DeskCalendar(), b));
        await t.pump();
        expect(find.textContaining('월'), findsWidgets);
      });
    }
  }

  testWidgets('할 일 창: 체크·★·추가', (t) async {
    t.view.physicalSize = const Size(340, 460);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final data = FakeData(_items());
    await t.pumpWidget(_wrap(data, const DeskTodo(), Brightness.light));
    await t.pump();

    // ★ 오늘: 숙소 예약 1개 → 완료하면 '오늘 끝냄'으로
    await t.tap(find.byType(StatusCheck).first);
    await t.pump();
    expect(data.graph['a']!.status, 'done');
    expect(find.text('오늘 끝냄  1'), findsOneWidget);

    // 짐 싸기를 ★로
    await t.tap(find.byTooltip('오늘 할 일로').first);
    await t.pump();
    expect(data.graph.byId.values.where((e) => e.today && e.status != 'done').length, 1);

    // 추가 버튼은 비어 있으면 꺼져 있고, 쓰면 (날짜 없는) 할 일로 추가된다
    final btn = find.widgetWithText(FilledButton, '추가');
    expect(t.widget<FilledButton>(btn).onPressed, isNull);
    await t.enterText(find.byType(TextField), '보고서 쓰기');
    await t.pump();
    await t.tap(btn);
    await t.pump();
    expect(data.added.single, ('보고서 쓰기', null, false, false)); // ★ 없이 그냥 할 일로
    expect(find.text('보고서 쓰기'), findsOneWidget);
  });

  testWidgets('캘린더: 오늘 칸에 마감 항목, 날짜를 누르면 목록과 추가', (t) async {
    t.view.physicalSize = const Size(520, 460);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final data = FakeData(_items());
    await t.pumpWidget(_wrap(data, const DeskCalendar(), Brightness.light));
    await t.pump();
    expect(find.text('숙소 예약'), findsOneWidget);

    await t.tap(find.text('${DateTime.now().day}').first);
    await t.pumpAndSettle();
    // 기본은 일정으로 추가되고, 일정은 할 일 목록에 섞이지 않는다
    expect(find.text('일정 추가'), findsOneWidget);
    await t.enterText(find.byType(TextField), '체크인');
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, '추가'));
    await t.pump();
    expect(data.added.single, ('체크인', dateKey(DateTime.now()), false, true));
    expect(data.graph.events.values.single.title, '체크인');
    final lists = data.graph.todayLists();
    expect([...lists.today, ...lists.ready, ...lists.wait].any((e) => e.title == '체크인'), isFalse);

    // 할 일로 고르면 그날 마감인 할 일로
    await t.tap(find.widgetWithText(ChoiceChip, '할 일'));
    await t.pump();
    await t.enterText(find.byType(TextField), '환전');
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, '추가'));
    await t.pump();
    expect(data.added.last, ('환전', dateKey(DateTime.now()), false, false));
  });

  testWidgets('할 일 창: 계열을 펼치면 하위 항목이 순서대로 보인다', (t) async {
    t.view.physicalSize = const Size(340, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final data = FakeData([
      Item(id: 'g', title: '여행 준비', sort: 1),
      Item(id: 'p', parentId: 'g', level: 1, sort: 1, title: '예약', seq: true),
      Item(id: 'a', parentId: 'p', level: 2, sort: 1, title: '항공권'),
      Item(id: 'b', parentId: 'p', level: 2, sort: 2, title: '숙소'),
      Item(id: 'e', title: '출발', level: Item.eventLevel, due: dateKey(DateTime.now())),
    ]);
    await t.pumpWidget(_wrap(data, const DeskTodo(), Brightness.light));
    await t.pump();
    // 일정은 할 일 목록에 섞이지 않고 '오늘 일정'에만 한 번 보인다
    expect(find.text('오늘 일정  1'), findsOneWidget);
    expect(find.text('출발'), findsOneWidget);
    expect(find.text('바로 할 수 있음  1'), findsOneWidget);
    expect(find.text('계열  1'), findsOneWidget);
    expect(find.text('숙소'), findsNothing); // 대기 중이라 접힌 계열 안에만 있다

    await t.tap(find.text('여행 준비'));
    await t.pump();
    expect(find.text('예약'), findsOneWidget);
    expect(find.text('숙소'), findsOneWidget);
    expect(find.text('0/2'), findsNWidgets(2));

    // 프로젝트도 접을 수 있다
    await t.tap(find.text('예약'));
    await t.pump();
    expect(find.text('숙소'), findsNothing);
  });

  testWidgets('할 일 창: 날짜를 골라 추가하고, 줄에서 날짜를 바꾼다 · 캘린더에서 할 일 표시 끄기', (t) async {
    t.view.physicalSize = const Size(360, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final data = FakeData([Item(id: 'x', title: '출결 서류 확인', sort: 1)]);
    await t.pumpWidget(_wrap(data, const DeskTodo(), Brightness.light));
    await t.pump();

    // 추가 줄의 날짜 버튼 → 내일
    await t.tap(find.byTooltip('날짜 정하기').last);
    await t.pumpAndSettle();
    await t.tap(find.text('내일'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '창체 셋팅');
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, '추가'));
    await t.pump();
    final tomorrow = dateKey(DateTime.now().add(const Duration(days: 1)));
    expect(data.added.single, ('창체 셋팅', tomorrow, false, false));

    // 목록 줄의 날짜 버튼 → 오늘: '오늘 마감' 구역으로 올라온다
    await t.tap(find.byTooltip('날짜 정하기').first);
    await t.pumpAndSettle();
    await t.tap(find.text('오늘'));
    await t.pumpAndSettle();
    expect(data.graph['x']!.due, dateKey(DateTime.now()));
    expect(find.text('오늘 마감 · 지난 마감  1'), findsOneWidget);

    // 캘린더: 할 일 표시를 끄면 칸에는 일정만
    t.view.physicalSize = const Size(560, 480);
    final cal = FakeData([
      Item(id: 't', title: '마감 할 일', sort: 1, due: dateKey(DateTime.now())),
      Item(id: 'e', title: '회의', level: Item.eventLevel, due: dateKey(DateTime.now())),
    ]);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_wrap(cal, const DeskCalendar(), Brightness.light));
    await t.pump();
    expect(find.text('마감 할 일'), findsOneWidget);
    await t.tap(find.byTooltip('날짜별 할 일 숨기기 (일정만 보기)'));
    await t.pump();
    expect(find.text('마감 할 일'), findsNothing);
    expect(find.text('회의'), findsOneWidget);
    await t.tap(find.byTooltip('날짜별 할 일 보이기'));
    await t.pump();
    expect(find.text('마감 할 일'), findsOneWidget);
  });

  testWidgets('메모 창: 적으면 저장되고, 마크다운으로 보이고, 체크박스를 누를 수 있다', (t) async {
    t.view.physicalSize = const Size(300, 320);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = DeskStore('memo-test');
    await t.pumpWidget(_wrap(NoData(), DeskMemo(store: store), Brightness.light));
    await t.pump();
    // 비어 있으면 바로 적을 수 있다
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byTooltip('투명도'), findsOneWidget);
    expect(find.byTooltip('새 메모'), findsOneWidget);

    const text = '# 오늘\n- [ ] 우유 사기\n- [x] 학부모 전화\n**급식** 12:10';
    await t.enterText(find.byType(TextField), text);
    await t.pump(const Duration(milliseconds: 500));
    expect(store.get<String>('text'), text);

    // 다 적으면 꾸며 보기: 기호는 사라지고 첫 줄이 창 제목이 된다
    await t.tap(find.byTooltip('다 적었어요 (Esc)'));
    await t.pump();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('오늘'), findsNWidgets(2)); // 창 제목 + 본문 제목
    expect(find.textContaining('#'), findsNothing);
    expect(find.byIcon(Icons.check_box), findsOneWidget);
    expect(find.byIcon(Icons.check_box_outline_blank), findsOneWidget);

    // 체크박스를 누르면 원문이 바뀌어 저장된다
    await t.tap(find.byIcon(Icons.check_box_outline_blank));
    await t.pump();
    expect(store.get<String>('text'), contains('- [x] 우유 사기'));
    expect(find.byIcon(Icons.check_box), findsNWidgets(2));

    // 색 바꾸기
    await t.tap(find.byTooltip('색 · 글자 크기 · 없애기'));
    await t.pumpAndSettle();
    await t.tap(find.text('분홍'));
    await t.pumpAndSettle();
    expect(store.get<int>('color'), 2);

    // 글을 누르면 다시 고치기
    await t.tap(find.textContaining('급식'));
    await t.pump();
    expect(find.byType(TextField), findsOneWidget);

    // 다시 열면 적어 둔 내용이 꾸며 보기로
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_wrap(NoData(), DeskMemo(store: store), Brightness.dark));
    await t.pump();
    expect(find.byType(TextField), findsNothing);
    expect(find.byIcon(Icons.check_box), findsNWidgets(2));

    // 투명도 조절 창
    await t.tap(find.byTooltip('투명도'));
    await t.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
  });

  test('메모 마크다운: 체크박스 켜고 끄기는 그 줄만 바꾼다', () {
    const src = '할 일\n- [ ] 하나\n  - [x] 둘\n- 셋';
    expect(MemoMarkdown.toggled(src, 1), '할 일\n- [x] 하나\n  - [x] 둘\n- 셋');
    expect(MemoMarkdown.toggled(src, 2), '할 일\n- [ ] 하나\n  - [ ] 둘\n- 셋');
    expect(MemoMarkdown.toggled(src, 3), src); // 체크박스가 아닌 줄은 그대로
    expect(MemoMarkdown.toggled(src, 9), src);
  });

  testWidgets('메모 마크다운: 목록·굵게·코드·인용·구분선이 넘침 없이 그려진다', (t) async {
    t.view.physicalSize = const Size(240, 400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    const text =
        '## 제목\n1. 첫째 **굵게** *기울임* ~~지움~~ `코드`\n- 아주아주아주아주아주 긴 목록 항목이 창 너비를 넘어가면 줄이 바뀐다\n'
        '  - 안쪽\n> 인용\n---\n```\nprint(1)\n```\n[링크](https://example.com) 끝';
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MemoMarkdown(text: text, style: const TextStyle(fontSize: 15)),
          ),
        ),
      ),
    );
    expect(find.textContaining('굵게', findRichText: true), findsOneWidget);
    expect(find.text('print(1)'), findsOneWidget);
    expect(find.textContaining('**', findRichText: true), findsNothing);
    expect(find.textContaining('example.com', findRichText: true), findsNothing);
  });

  test('업데이트 확인: 더 새 버전이고 설치 프로그램이 붙어 있을 때만 알린다', () {
    Map<String, dynamic> rel(String tag, List<String> assets) => {
      'tag_name': tag,
      'assets': [
        for (final n in assets) {'name': n, 'browser_download_url': 'https://example.com/$n'},
      ],
    };
    final u = Updater.parse(rel('v1.0.12', ['serial-todo.apk', 'serial-todo-setup.exe']), 11);
    expect(u!.version, '1.0.12');
    expect(u.setupUrl, 'https://example.com/serial-todo-setup.exe');
    expect(Updater.parse(rel('v1.0.11', ['serial-todo-setup.exe']), 11), isNull); // 같은 버전
    expect(Updater.parse(rel('v1.0.9', ['serial-todo-setup.exe']), 11), isNull); // 옛 버전
    expect(Updater.parse(rel('v1.0.12', ['serial-todo-windows.zip']), 11), isNull); // 설치 프로그램 없음
    expect(Updater.parse(rel('nightly', ['serial-todo-setup.exe']), 11), isNull);
  });

  testWidgets('업데이트 안내 줄: 새 버전이 있으면 캘린더 창에 뜬다', (t) async {
    t.view.physicalSize = const Size(520, 460);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(_wrap(FakeData(_items()), const DeskCalendar(), Brightness.light));
    await t.pump();
    expect(find.text('업데이트'), findsNothing);
    Updater.instance
      ..info = const UpdateInfo(99, 'https://example.com/x.exe')
      ..state = UpdateState.available
      ..notifyListeners();
    await t.pump();
    expect(find.text('새 버전 1.0.99이 나왔어요.'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '업데이트'), findsOneWidget);
    Updater.instance
      ..info = null
      ..state = UpdateState.idle
      ..notifyListeners();
  });

  testWidgets('로그인 전: 할 일 창은 캘린더 창으로 안내', (t) async {
    final data = FakeData(_items())..signedIn = false;
    await t.pumpWidget(_wrap(data, const DeskTodo(), Brightness.light));
    await t.pump();
    expect(find.text('캘린더 창에서 로그인'), findsOneWidget);
  });
}
