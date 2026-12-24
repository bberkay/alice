#include "single_instance.h"

#include <shellapi.h>

#include <vector>

#include "win32_window.h"

namespace {

// Held by the Alice that is running, for as long as it is. The installer looks
// for it too (windows/packaging/alice.iss).
constexpr const wchar_t kMutexName[] = L"io.github.bberkay.alice";

// Marks a WM_COPYDATA message as one between two Alices.
constexpr ULONG_PTR kBook = 0x416C6963;

// The books this process was started with, as paths that mean the same in any
// process, whatever folder it runs in.
std::vector<std::wstring> GivenBooks() {
  std::vector<std::wstring> books;
  int count = 0;
  wchar_t** given = ::CommandLineToArgvW(::GetCommandLineW(), &count);
  if (given == nullptr) {
    return books;
  }
  for (int i = 1; i < count; i++) {
    DWORD size = ::GetFullPathNameW(given[i], 0, nullptr, nullptr);
    if (size == 0) {
      continue;
    }
    std::wstring path(size, L'\0');
    DWORD length = ::GetFullPathNameW(given[i], size, path.data(), nullptr);
    if (length == 0 || length >= size) {
      continue;
    }
    path.resize(length);
    books.push_back(path);
  }
  ::LocalFree(given);
  return books;
}

void HandOver(HWND window, const std::wstring& path) {
  COPYDATASTRUCT data{};
  data.dwData = kBook;
  data.cbData = static_cast<DWORD>(path.size() * sizeof(wchar_t));
  data.lpData = const_cast<wchar_t*>(path.data());
  DWORD_PTR answer = 0;
  ::SendMessageTimeoutW(window, WM_COPYDATA, 0,
                        reinterpret_cast<LPARAM>(&data), SMTO_ABORTIFHUNG,
                        10000, &answer);
}

}  // namespace

bool BecomeTheOnlyOne() {
  // The other Alice may have no window yet, or none any more: it is waited for
  // either way, for ten seconds at most.
  for (int tries = 0; tries < 200; tries++) {
    HANDLE mutex = ::CreateMutexW(nullptr, FALSE, kMutexName);
    if (mutex != nullptr && ::GetLastError() != ERROR_ALREADY_EXISTS) {
      // Kept open on purpose: Windows lets go of it when the process ends.
      return true;
    }
    if (mutex != nullptr) {
      ::CloseHandle(mutex);
    }

    HWND window = ::FindWindowW(Win32Window::kClassName, nullptr);
    if (window != nullptr) {
      // Only the program the user has just started may put a window in front,
      // so it passes that on.
      DWORD process = 0;
      ::GetWindowThreadProcessId(window, &process);
      ::AllowSetForegroundWindow(process);
      std::vector<std::wstring> books = GivenBooks();
      if (books.empty()) {
        HandOver(window, std::wstring());
      }
      for (const std::wstring& book : books) {
        HandOver(window, book);
      }
      return false;
    }
    ::Sleep(50);
  }
  return false;
}

std::optional<std::wstring> BookIn(const COPYDATASTRUCT* data) {
  if (data == nullptr || data->dwData != kBook) {
    return std::nullopt;
  }
  if (data->lpData == nullptr) {
    return std::wstring();
  }
  return std::wstring(static_cast<const wchar_t*>(data->lpData),
                      data->cbData / sizeof(wchar_t));
}
