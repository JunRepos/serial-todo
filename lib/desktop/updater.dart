import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// 이 빌드의 번호(CI가 --dart-define=APP_BUILD=N 으로 넣는다). 0이면 개발용 빌드.
const appBuild = int.fromEnvironment('APP_BUILD');

/// 새 버전 정보
class UpdateInfo {
  const UpdateInfo(this.build, this.setupUrl);
  final int build;

  /// 설치 프로그램(serial-todo-setup.exe) 주소
  final String setupUrl;
  String get version => '1.0.$build';
}

enum UpdateState { idle, available, downloading, failed }

/// 윈도우 위젯의 업데이트: GitHub의 최신 릴리스를 확인하고, 누르면 설치 프로그램을 받아 실행한다.
/// 설치 프로그램이 이 앱을 끄고 새 파일로 바꾼 뒤 다시 켠다.
class Updater extends ChangeNotifier {
  Updater._();
  static final instance = Updater._();

  static const _latest = 'https://api.github.com/repos/JunRepos/serial-todo/releases/latest';

  UpdateState state = UpdateState.idle;
  UpdateInfo? info;
  double progress = 0;
  Timer? _timer;

  /// 릴리스 응답에서 지금 빌드보다 새 버전을 찾는다. 설치 프로그램이 붙어 있지 않으면 없는 것으로 본다.
  static UpdateInfo? parse(Map<String, dynamic> release, int current) {
    final m = RegExp(r'^v?\d+\.\d+\.(\d+)$').firstMatch('${release['tag_name'] ?? ''}');
    final build = int.tryParse(m?[1] ?? '');
    if (build == null || build <= current) return null;
    for (final a in (release['assets'] as List? ?? const [])) {
      if (a is Map && a['name'] == 'serial-todo-setup.exe' && a['browser_download_url'] is String) {
        return UpdateInfo(build, a['browser_download_url'] as String);
      }
    }
    return null;
  }

  /// 시작할 때 한 번, 그 뒤로는 여섯 시간마다 확인한다.
  void start() {
    if (appBuild <= 0 || _timer != null || kIsWeb || !Platform.isWindows) return;
    _timer = Timer.periodic(const Duration(hours: 6), (_) => check());
    Timer(const Duration(seconds: 20), check);
  }

  Future<void> check() async {
    if (state == UpdateState.downloading) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(_latest));
      req.headers.set(HttpHeaders.userAgentHeader, 'serial-todo-updater');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final res = await req.close();
      if (res.statusCode != 200) return;
      final body = await res.transform(utf8.decoder).join();
      final found = parse(Map<String, dynamic>.from(jsonDecode(body) as Map), appBuild);
      if (found != null) {
        info = found;
        state = UpdateState.available;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('update check failed: $e');
    } finally {
      client.close(force: true);
    }
  }

  /// 설치 프로그램을 받아 실행한다. 성공하면 설치 프로그램이 이 앱을 끄므로 돌아오지 않는다.
  Future<void> install() async {
    final target = info;
    if (target == null || state == UpdateState.downloading) return;
    state = UpdateState.downloading;
    progress = 0;
    notifyListeners();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(Uri.parse(target.setupUrl));
      req.headers.set(HttpHeaders.userAgentHeader, 'serial-todo-updater');
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final file = File('${Directory.systemTemp.path}\\serial-todo-setup-${target.build}.exe');
      final sink = file.openWrite();
      final total = res.contentLength;
      var got = 0;
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) {
          final p = got / total;
          if (p - progress >= .02) {
            progress = p;
            notifyListeners();
          }
        }
      }
      await sink.close();
      if (got < 1024 * 1024) throw const HttpException('내려받은 파일이 너무 작습니다');
      // 조용히 설치: 진행 창만 보이고, 끝나면 앱이 다시 켜진다
      await Process.start(file.path, const [
        '/SILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
      ], mode: ProcessStartMode.detached);
    } catch (e) {
      debugPrint('update failed: $e');
      state = UpdateState.failed;
      notifyListeners();
    } finally {
      client.close(force: true);
    }
  }
}
