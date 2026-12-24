#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <string>
#include <vector>

#include "win32_window.h"

// The window that hosts the Flutter view. It also takes the books that a
// second Alice was started with (see single_instance.h) and passes them to the
// Dart side (lib/app/incoming.dart), which adds them to the library.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Takes a book handed over by a second Alice, or comes to the front if
  // |path| is empty.
  void TakeOver(const std::wstring& path);

  // Passes the books that are waiting to the Dart side, once it listens.
  void PassOn();

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> incoming_;

  // Explorer starts one Alice for every book that is opened at once, so
  // several may come before the Dart side is there to take them.
  std::vector<std::string> waiting_;
  bool listening_ = false;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
