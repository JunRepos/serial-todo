#include "desk_window.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>
#include <shellapi.h>

#include "desk_app.h"
#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

constexpr wchar_t kClassName[] = L"SERIAL_TODO_DESK_WINDOW";
constexpr char kRelayChannel[] = "serialtodo/relay";
constexpr char kDeskChannel[] = "serialtodo/desk";

constexpr wchar_t kViewProp[] = L"SerialTodoDeskWindow";
// 엔진이 프레임워크의 답을 받는 창(스레드마다 하나)
constexpr wchar_t kTaskRunnerClass[] = L"FlutterTaskRunnerWindow";
// 일반 키 하나의 처리를 기다려 주는 최대 시간(ms)
constexpr ULONGLONG kKeyWaitMs = 80;

const MSG* g_current_message = nullptr;
bool g_current_message_seen = false;

#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif

}  // namespace

DeskWindow::DeskWindow(DeskApp* app, std::string id)
    : app_(app), id_(std::move(id)) {}

DeskWindow::~DeskWindow() { Destroy(); }

void DeskWindow::SetCurrentMessage(const MSG* message) {
  g_current_message = message;
  g_current_message_seen = false;
}

// ── 한글 입력 순서 지키기 ───────────────────────────────────────────────
// Flutter 엔진은 키 입력을 하나씩 프레임워크에 물어본 뒤에 처리한다. 그래서 띄어쓰기 같은
// 일반 글자는 조금 늦게 글에 들어가는데, 그 사이에 다음 한글 조합이 시작되면 늦게 온 글자가
// 조합 중이던 글자를 지우고 들어가 글이 뒤섞인다("올리기" → "리옭"). 빠르게 칠수록 잘 생긴다.
// 여기서는 한글 조합 메시지를 엔진에 넘기기 전에, 앞서 넘긴 일반 키의 처리가 끝날 때까지
// 엔진의 작업만 먼저 돌려 순서를 맞춘다.

void DeskWindow::HookView() {
  if (!child_ || view_proc_) return;
  SetPropW(child_, kViewProp, this);
  view_proc_ = reinterpret_cast<WNDPROC>(SetWindowLongPtrW(
      child_, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(DeskWindow::ViewProc)));
}

void DeskWindow::UnhookView() {
  if (!child_ || !view_proc_) return;
  if (IsWindow(child_)) {
    SetWindowLongPtrW(child_, GWLP_WNDPROC,
                      reinterpret_cast<LONG_PTR>(view_proc_));
    RemovePropW(child_, kViewProp);
  }
  view_proc_ = nullptr;
  pending_keys_.clear();
}

LRESULT CALLBACK DeskWindow::ViewProc(HWND hwnd, UINT message, WPARAM wparam,
                                      LPARAM lparam) noexcept {
  auto* that = static_cast<DeskWindow*>(GetPropW(hwnd, kViewProp));
  if (!that || !that->view_proc_) {
    return DefWindowProcW(hwnd, message, wparam, lparam);
  }
  const WNDPROC next = that->view_proc_;
  switch (message) {
    case WM_KEYDOWN:
    case WM_KEYUP:
      that->TrackKey(message, wparam, lparam);
      break;
    case WM_IME_STARTCOMPOSITION:
    case WM_IME_COMPOSITION:
      that->DrainPendingKeys();
      break;
    case WM_NCDESTROY:
      that->view_proc_ = nullptr;
      that->pending_keys_.clear();
      RemovePropW(hwnd, kViewProp);
      break;
  }
  return CallWindowProcW(next, hwnd, message, wparam, lparam);
}

void DeskWindow::TrackKey(UINT message, WPARAM wparam, LPARAM lparam) {
  // 메시지 큐에서 막 꺼낸 진짜 입력인지(엔진이 다시 보낸 것은 큐를 거치지 않는다)
  const MSG* cur = g_current_message;
  const bool from_queue = cur && !g_current_message_seen &&
                          cur->hwnd == child_ && cur->message == message &&
                          cur->wParam == wparam && cur->lParam == lparam;
  if (from_queue) {
    g_current_message_seen = true;
    // 한글 입력기가 가져간 키(VK_PROCESSKEY)는 글을 바꾸지 않으므로 세지 않는다.
    if (message == WM_KEYDOWN && wparam != VK_PROCESSKEY) {
      pending_keys_.push_back({wparam, GetTickCount64()});
      if (pending_keys_.size() > 32) pending_keys_.pop_front();
    }
    return;
  }
  // 엔진이 처리를 마치고 다시 보낸 키: 그 키는 끝났다.
  if (message == WM_KEYDOWN) {
    for (auto it = pending_keys_.begin(); it != pending_keys_.end(); ++it) {
      if (it->key == wparam) {
        pending_keys_.erase(it);
        break;
      }
    }
  }
}

void DeskWindow::DrainPendingKeys() {
  if (pending_keys_.empty() || draining_) return;
  // 메시지 루프가 이 화면 창의 메시지를 처리하는 중일 때만 기다린다. 엔진이 자기 작업 도중에
  // 일으킨 조합 메시지(입력 취소 등)에서 엔진 작업을 또 돌리면 안 된다.
  if (!g_current_message || g_current_message->hwnd != child_) return;
  // 프레임워크가 직접 처리한 키는 다시 오지 않으므로 시간이 지나면 끝난 것으로 본다.
  auto prune = [this]() {
    const ULONGLONG now = GetTickCount64();
    while (!pending_keys_.empty() &&
           now - pending_keys_.front().at >= kKeyWaitMs) {
      pending_keys_.pop_front();
    }
  };
  prune();
  if (pending_keys_.empty()) return;
  HWND runner =
      FindWindowExW(HWND_MESSAGE, nullptr, kTaskRunnerClass, nullptr);
  if (!runner) {
    pending_keys_.clear();
    return;
  }
  draining_ = true;
  const ULONGLONG deadline = GetTickCount64() + kKeyWaitMs + 40;
  while (!pending_keys_.empty() && GetTickCount64() < deadline) {
    MSG msg;
    bool any = false;
    // 엔진의 작업만 돌린다. 다른 키 입력은 큐에 순서대로 남아 있다.
    while (!pending_keys_.empty() &&
           PeekMessageW(&msg, runner, 0, 0, PM_REMOVE)) {
      DispatchMessageW(&msg);
      any = true;
    }
    prune();
    if (!any && !pending_keys_.empty()) Sleep(1);
  }
  pending_keys_.clear();
  draining_ = false;
}

bool DeskWindow::Create(const flutter::DartProject& project,
                        const RECT& bounds, bool visible, int opacity) {
  static bool registered = false;
  if (!registered) {
    WNDCLASSW wc{};
    wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
    wc.lpszClassName = kClassName;
    wc.style = CS_HREDRAW | CS_VREDRAW;
    wc.hInstance = GetModuleHandle(nullptr);
    wc.hIcon = LoadIcon(wc.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    wc.lpfnWndProc = DeskWindow::WndProc;
    RegisterClassW(&wc);
    registered = true;
  }
  want_visible_ = visible;

  // 소유자를 바탕화면 창(Progman)으로 두면 '바탕 화면 보기'에도 숨지 않는다.
  HWND desktop = FindWindowW(L"Progman", nullptr);
  const std::wstring title =
      id_ == "calendar" ? L"할일이많아 캘린더"
                        : (id_ == "todo" ? L"할일이많아 할 일" : L"할일이많아 메모");
  hwnd_ = CreateWindowExW(
      WS_EX_TOOLWINDOW, kClassName, title.c_str(),
      WS_POPUP | WS_THICKFRAME | WS_CLIPCHILDREN, bounds.left, bounds.top,
      bounds.right - bounds.left, bounds.bottom - bounds.top, desktop, nullptr,
      GetModuleHandle(nullptr), this);
  if (!hwnd_) return false;

  SetOpacity(opacity);

  // Windows 11: 둥근 모서리
  DWORD corner = 2;  // DWMWCP_ROUND
  DwmSetWindowAttribute(hwnd_, DWMWA_WINDOW_CORNER_PREFERENCE, &corner,
                        sizeof(corner));

  RECT client;
  GetClientRect(hwnd_, &client);
  controller_ = std::make_unique<flutter::FlutterViewController>(
      client.right - client.left, client.bottom - client.top, project);
  if (!controller_->engine() || !controller_->view()) return false;
  RegisterPlugins(controller_->engine());

  child_ = controller_->view()->GetNativeWindow();
  SetParent(child_, hwnd_);
  MoveWindow(child_, 0, 0, client.right - client.left,
             client.bottom - client.top, TRUE);
  HookView();

  auto* messenger = controller_->engine()->messenger();
  messenger->SetMessageHandler(
      kRelayChannel, [this](const uint8_t* message, size_t size,
                            flutter::BinaryReply reply) {
        app_->Relay(this, message, size);
        reply(nullptr, 0);
      });

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, kDeskChannel, &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HandleMethod(call, std::move(result));
  });

  controller_->engine()->SetNextFrameCallback([this]() {
    if (want_visible_ && hwnd_) {
      ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
      SetWindowPos(hwnd_, HWND_BOTTOM, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }
  });
  controller_->ForceRedraw();
  return true;
}

void DeskWindow::Destroy() {
  if (destroying_) return;
  destroying_ = true;
  UnhookView();
  channel_ = nullptr;
  controller_ = nullptr;
  if (hwnd_) {
    HWND h = hwnd_;
    hwnd_ = nullptr;
    DestroyWindow(h);
  }
}

void DeskWindow::SetVisible(bool visible) {
  want_visible_ = visible;
  if (!hwnd_) return;
  if (visible) {
    ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
    SetWindowPos(hwnd_, HWND_BOTTOM, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
  } else {
    ShowWindow(hwnd_, SW_HIDE);
  }
}

bool DeskWindow::IsVisible() const {
  return hwnd_ && IsWindowVisible(hwnd_);
}

void DeskWindow::SetOpacity(int percent) {
  if (percent < 30) percent = 30;
  if (percent > 100) percent = 100;
  opacity_ = percent;
  if (!hwnd_) return;
  const LONG_PTR ex = GetWindowLongPtr(hwnd_, GWL_EXSTYLE);
  if (percent >= 100) {
    // 불투명이면 겹침 창 속성을 떼어 그리기 부담을 없앤다.
    if (ex & WS_EX_LAYERED) {
      SetWindowLongPtr(hwnd_, GWL_EXSTYLE, ex & ~WS_EX_LAYERED);
    }
    return;
  }
  if (!(ex & WS_EX_LAYERED)) {
    SetWindowLongPtr(hwnd_, GWL_EXSTYLE, ex | WS_EX_LAYERED);
  }
  SetLayeredWindowAttributes(hwnd_, 0, static_cast<BYTE>(255 * percent / 100),
                             LWA_ALPHA);
}

void DeskWindow::NotifyLocked(bool locked) {
  if (channel_) {
    channel_->InvokeMethod(
        "locked", std::make_unique<flutter::EncodableValue>(locked));
  }
}

void DeskWindow::StartSysCommand(WPARAM command) {
  ReleaseCapture();
  // 이동·크기 조절 모달 루프. 끝날 때까지 돌아오지 않는다.
  SendMessageW(hwnd_, WM_SYSCOMMAND, command, 0);
  // 모달 루프가 마우스 떼기를 먹어 버리므로 Flutter에 알려 준다.
  if (child_) {
    POINT p;
    GetCursorPos(&p);
    ScreenToClient(child_, &p);
    PostMessageW(child_, WM_LBUTTONUP, 0, MAKELPARAM(p.x, p.y));
  }
  app_->SaveState();
}

void DeskWindow::HandleMethod(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& m = call.method_name();
  if (m == "startDrag" || m == "startResize") {
    result->Success();
    if (!app_->locked() && hwnd_) {
      StartSysCommand(m == "startDrag" ? (SC_MOVE | HTCAPTION)
                                       : (SC_SIZE | 8 /* WMSZ_BOTTOMRIGHT */));
    }
  } else if (m == "hide") {
    result->Success();
    SetVisible(false);
    app_->SaveState();
  } else if (m == "show") {
    const auto* target = std::get_if<std::string>(call.arguments());
    result->Success();
    if (target) app_->ShowWindowById(*target);
  } else if (m == "openWeb") {
    result->Success();
    ShellExecuteW(nullptr, L"open", L"https://junrepos.github.io/serial-todo/",
                  nullptr, nullptr, SW_SHOWNORMAL);
  } else if (m == "newMemo") {
    result->Success();
    app_->NewMemo(this);
  } else if (m == "deleteMemo") {
    // 이 창을 없앤다. 지금은 이 창의 호출을 처리하는 중이라 앱이 조금 뒤에 실행한다.
    result->Success();
    app_->RequestDeleteMemo(this);
  } else if (m == "setOpacity") {
    const auto* percent = std::get_if<int32_t>(call.arguments());
    result->Success();
    if (percent) {
      SetOpacity(*percent);
      app_->SaveState();
    }
  } else if (m == "getOpacity") {
    result->Success(flutter::EncodableValue(opacity_));
  } else if (m == "isLocked") {
    result->Success(flutter::EncodableValue(app_->locked()));
  } else if (m == "activate") {
    // 입력창을 쓰려면 키보드 포커스가 필요하다.
    result->Success();
    if (hwnd_) {
      SetForegroundWindow(hwnd_);
      if (child_) SetFocus(child_);
    }
  } else {
    result->NotImplemented();
  }
}

LRESULT CALLBACK DeskWindow::WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                     LPARAM lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto cs = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(hwnd, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
    auto* that = static_cast<DeskWindow*>(cs->lpCreateParams);
    that->hwnd_ = hwnd;
    EnableNonClientDpiScaling(hwnd);
  } else if (auto* that = reinterpret_cast<DeskWindow*>(
                 GetWindowLongPtr(hwnd, GWLP_USERDATA))) {
    return that->Handle(message, wparam, lparam);
  }
  return DefWindowProc(hwnd, message, wparam, lparam);
}

LRESULT DeskWindow::Handle(UINT message, WPARAM wparam,
                           LPARAM lparam) noexcept {
  HWND hwnd = hwnd_;
  if (controller_) {
    auto r = controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                   lparam);
    if (r) return *r;
  }
  switch (message) {
    case WM_NCCALCSIZE:
      // 크기 조절은 되지만 테두리는 그리지 않는다(클라이언트 = 창 전체).
      if (wparam) return 0;
      break;
    case WM_NCACTIVATE:
      // 비활성화될 때 테두리를 다시 그리지 않게
      return TRUE;
    case WM_WINDOWPOSCHANGING: {
      // 언제나 다른 창들 뒤에 머문다.
      auto* pos = reinterpret_cast<WINDOWPOS*>(lparam);
      if (!(pos->flags & SWP_NOZORDER)) pos->hwndInsertAfter = HWND_BOTTOM;
      return 0;
    }
    case WM_GETMINMAXINFO: {
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      UINT dpi = hwnd ? GetDpiForWindow(hwnd) : 96;
      info->ptMinTrackSize.x = MulDiv(240, dpi, 96);
      info->ptMinTrackSize.y = MulDiv(220, dpi, 96);
      return 0;
    }
    case WM_DPICHANGED: {
      auto* r = reinterpret_cast<RECT*>(lparam);
      SetWindowPos(hwnd, nullptr, r->left, r->top, r->right - r->left,
                   r->bottom - r->top, SWP_NOZORDER | SWP_NOACTIVATE);
      return 0;
    }
    case WM_SIZE:
      if (child_) {
        RECT rc;
        GetClientRect(hwnd, &rc);
        MoveWindow(child_, 0, 0, rc.right - rc.left, rc.bottom - rc.top, TRUE);
      }
      return 0;
    case WM_ACTIVATE:
      if (child_ && LOWORD(wparam) != WA_INACTIVE) SetFocus(child_);
      return 0;
    case WM_EXITSIZEMOVE:
      app_->SaveState();
      break;
    case WM_CLOSE:
      // Alt+F4 등은 숨기기만 한다. 종료는 트레이 메뉴에서.
      SetVisible(false);
      app_->SaveState();
      return 0;
    case WM_FONTCHANGE:
      if (controller_) controller_->engine()->ReloadSystemFonts();
      break;
    case WM_DESTROY:
      if (!destroying_) {
        // 탐색기가 다시 시작되면서 소유자(Progman)와 함께 사라진 경우
        destroying_ = true;
        UnhookView();
        channel_ = nullptr;
        controller_ = nullptr;
        hwnd_ = nullptr;
        app_->OnWindowLost(this);
      }
      return 0;
  }
  return DefWindowProc(hwnd, message, wparam, lparam);
}
