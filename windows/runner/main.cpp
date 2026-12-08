#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>

#include "app_links/app_links_plugin_c_api.h"
#include "flutter_window.h"
#include "utils.h"

namespace {

constexpr const wchar_t kWindowTitle[] = L"Kavora News";
constexpr const wchar_t kInstanceMutex[] = L"Local\\lk.kavoranews.app.instance";

// Brings an already-running Kavora News window to the front.
bool FocusExistingInstance() {
  HWND hwnd = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", kWindowTitle);
  if (!hwnd) return false;
  WINDOWPLACEMENT place = {sizeof(WINDOWPLACEMENT)};
  ::GetWindowPlacement(hwnd, &place);
  ::ShowWindow(hwnd, place.showCmd == SW_SHOWMINIMIZED ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(hwnd);
  return true;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // A kavoranews:// or https link opened while the app is running goes to
  // the existing window (handled by app_links).
  if (SendAppLinkToInstance()) {
    return EXIT_SUCCESS;
  }
  // Single instance: a second launch just focuses the first window.
  HANDLE mutex = ::CreateMutexW(nullptr, TRUE, kInstanceMutex);
  if (mutex && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    if (FocusExistingInstance()) {
      ::CloseHandle(mutex);
      return EXIT_SUCCESS;
    }
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  // Centre a comfortable window on the work area (logical pixels).
  RECT work = {0, 0, 1366, 728};
  ::SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
  const double scale = ::GetDpiForSystem() / 96.0;
  const int work_w = static_cast<int>((work.right - work.left) / scale);
  const int work_h = static_cast<int>((work.bottom - work.top) / scale);
  const int width = std::min(1280, work_w - 48);
  const int height = std::min(840, work_h - 48);
  Win32Window::Point origin(
      static_cast<unsigned int>(work.left / scale + (work_w - width) / 2),
      static_cast<unsigned int>(work.top / scale + (work_h - height) / 2));
  Win32Window::Size size(width, height);

  FlutterWindow window(project);
  if (!window.Create(kWindowTitle, origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (mutex) ::CloseHandle(mutex);
  return EXIT_SUCCESS;
}
