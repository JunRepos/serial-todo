import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// 위젯 창마다 따로 쓰는 작은 설정 파일(%APPDATA%\SerialTodo\desk_<이름>.json).
///
/// 창마다 Flutter 엔진이 따로 돌기 때문에 shared_preferences를 같이 쓰면 서로의 저장 내용을
/// 통째로 덮어쓴다(로그인 세션·할 일 캐시까지). 그래서 캘린더 창 말고는 이 파일만 쓴다.
class DeskStore {
  DeskStore(this.name) {
    try {
      final base = Platform.environment['APPDATA'];
      if (base != null && base.isNotEmpty) {
        _file = File('$base\\SerialTodo\\desk_$name.json');
        if (_file!.existsSync()) {
          _data.addAll(Map<String, dynamic>.from(jsonDecode(_file!.readAsStringSync()) as Map));
        }
      }
    } catch (e) {
      debugPrint('desk store load failed: $e');
    }
  }

  final String name;
  File? _file;
  final Map<String, dynamic> _data = {};

  /// 파일째 지운다 (메모를 없앨 때)
  void delete() {
    _data.clear();
    try {
      if (_file?.existsSync() ?? false) _file!.deleteSync();
    } catch (e) {
      debugPrint('desk store delete failed: $e');
    }
  }

  T? get<T>(String key) => _data[key] is T ? _data[key] as T : null;

  List<String> getList(String key) => [for (final e in (_data[key] as List? ?? const [])) e.toString()];

  void set(String key, Object? value) {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
    final f = _file;
    if (f == null) return; // 테스트 등 저장 위치가 없는 환경: 메모리에만
    try {
      f.parent.createSync(recursive: true);
      // 쓰다 꺼져도 파일이 깨지지 않게 임시 파일에 쓰고 바꿔치기한다
      final tmp = File('${f.path}.tmp')..writeAsStringSync(jsonEncode(_data), flush: true);
      tmp.renameSync(f.path);
    } catch (e) {
      debugPrint('desk store save failed: $e');
    }
  }
}
