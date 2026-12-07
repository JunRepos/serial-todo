#ifndef RUNNER_DESK_WINDOW_H_
#define RUNNER_DESK_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <deque>
#include <memory>
#include <string>

class DeskApp;

// 바탕화면에 붙어 있는 위젯 창 하나(캘린더·할 일·메모).
// - 테두리·작업 표시줄 버튼 없는 팝업 창
// - 소유자를 바탕화면(Progman)으로 두어 Win+D(바탕 화면 보기)에도 남는다
// - 항상 다른 창들 뒤(바탕화면 바로 위)에 머문다
class DeskWindow {
 public:
  DeskWindow(DeskApp* app, std::string id);
  ~DeskWindow();

  bool Create(const flutter::DartProject& project, const RECT& bounds,
              bool visible, int opacity);
  void Destroy();

  HWND hwnd() const { return hwnd_; }
  const std::string& id() const { return id_; }
  flutter::FlutterViewController* controller() { return controller_.get(); }

  void SetVisible(bool visible);
  bool IsVisible() const;
  void NotifyLocked(bool locked);

  // 창 전체 투명도(30~100 %). 100이면 불투명.
  void SetOpacity(int percent);

  // 메시지 루프가 지금 꺼내서 처리 중인 메시지(없으면 nullptr).
  // 큐에서 온 진짜 키 입력과, 엔진이 다시 보낸 키 메시지를 구분하는 데 쓴다.
  static void SetCurrentMessage(const MSG* message);
  int opacity() const { return opacity_; }

 private:
  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam) noexcept;
  LRESULT Handle(UINT message, WPARAM wparam, LPARAM lparam) noexcept;
  void HandleMethod(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void StartSysCommand(WPARAM command);

  // 한글 입력이 뒤섞이지 않게 Flutter 화면 창의 메시지를 먼저 본다(아래 설명 참고).
  static LRESULT CALLBACK ViewProc(HWND hwnd, UINT message, WPARAM wparam,
                                   LPARAM lparam) noexcept;
  void HookView();
  void UnhookView();
  void TrackKey(UINT message, WPARAM wparam, LPARAM lparam);
  void DrainPendingKeys();

  DeskApp* app_;
  std::string id_;
  HWND hwnd_ = nullptr;
  HWND child_ = nullptr;
  bool want_visible_ = true;
  bool destroying_ = false;
  int opacity_ = 100;
  WNDPROC view_proc_ = nullptr;
  // 엔진에 넘겼지만 아직 처리가 끝났는지 모르는 일반 키(가상 키 코드, 넘긴 시각)
  struct PendingKey {
    WPARAM key;
    ULONGLONG at;
  };
  std::deque<PendingKey> pending_keys_;
  bool draining_ = false;
  std::unique_ptr<flutter::FlutterViewController> controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_DESK_WINDOW_H_
