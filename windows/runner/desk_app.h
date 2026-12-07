#ifndef RUNNER_DESK_APP_H_
#define RUNNER_DESK_APP_H_

#include <windows.h>

#include <memory>
#include <string>

#include "desk_window.h"

// 바탕화면 위젯(캘린더·할 일·메모 여러 장)과 트레이 아이콘을 관리한다.
// 캘린더 창의 Flutter 엔진이 로그인·동기화를 맡고, 할 일 창은
// "serialtodo/relay" 채널로 데이터를 받아 그린다(두 엔진 사이를 여기서 이어 준다).
class DeskApp {
 public:
  // 창 자리: 0 캘린더, 1 할 일, 2~ 메모(최대 kMaxMemos 장)
  static constexpr int kFirstMemo = 2;
  static constexpr int kMaxMemos = 8;
  static constexpr int kCount = kFirstMemo + kMaxMemos;

  explicit DeskApp(const std::wstring& data_dir);
  ~DeskApp();

  // 이미 실행 중이면 그쪽 창을 보이게 하고 false.
  static bool AcquireSingleInstance();

  bool Start();
  void Shutdown();

  bool locked() const { return locked_; }
  void Relay(DeskWindow* from, const uint8_t* message, size_t size);
  void ShowWindowById(const std::string& id);
  void SaveState();
  void OnWindowLost(DeskWindow* window);

  // 메모 한 장 더 만들기 / 이 메모 없애기(창이 자기 처리 중일 수 있어 나중에 실행)
  void NewMemo(DeskWindow* from);
  void RequestDeleteMemo(DeskWindow* window);

 private:
  static LRESULT CALLBACK MessageProc(HWND hwnd, UINT message, WPARAM wparam,
                                      LPARAM lparam) noexcept;
  LRESULT HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

  bool CreateDesk(int index);
  void ShowAll();
  void DeleteMemo(int index);
  RECT DefaultBounds(int index) const;
  void AddTrayIcon();
  void ShowTrayMenu();
  void SetLocked(bool locked);
  bool AutoStartEnabled() const;
  void SetAutoStart(bool enabled);
  void LoadState();

  std::wstring data_dir_;
  std::wstring ini_path_;
  HWND msg_hwnd_ = nullptr;
  UINT taskbar_created_ = 0;
  bool locked_ = false;
  bool quitting_ = false;
  // 그 자리에 창이 있는지 (캘린더·할 일·첫 메모는 기본으로 있다)
  bool exists_[kCount] = {true, true, true};
  bool visible_[kCount] = {};
  RECT bounds_[kCount] = {};
  bool has_bounds_[kCount] = {};
  // 창 투명도(30~100 %)
  int opacity_[kCount] = {};
  std::unique_ptr<DeskWindow> windows_[kCount];
};

#endif  // RUNNER_DESK_APP_H_
