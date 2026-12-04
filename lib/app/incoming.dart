import 'dart:io';

import 'package:flutter/services.dart';

/// What is handed to Feather from outside while it runs.
///
/// On the phone: books, by "Open with" in another app, and the setup code
/// for syncing, as a link that a camera app has read off the desktop's
/// screen. The other half is in MainActivity.kt, which copies a book to
/// where Feather can read it and passes its path on.
///
/// On the desktop: books opened with Feather from the file manager while Feather
/// is running already. The other half is in linux/runner/my_application.cc.
class Incoming {
  static const _channel = MethodChannel('leaf/incoming');

  /// Calls [onFile] with the path of every book handed over from now on, and
  /// [onSetup] with every setup code; on the phone, first of all with what
  /// the app was started for, if it was started for something.
  static void listen(Future<void> Function(String path) onFile, {required void Function(String code) onSetup}) {
    if (!Platform.isAndroid && !Platform.isLinux) return;
    Future<void> take(String what) async {
      if (what.startsWith('leaf:')) return onSetup(what);
      await onFile(what);
      // On the phone the book was copied for Feather alone. On the desktop it
      // is the reader's own file, where they keep it.
      if (Platform.isAndroid) File(what).delete().ignore();
    }

    _channel.setMethodCallHandler((call) async {
      final what = call.arguments;
      if (call.method == 'incoming' && what is String) await take(what);
    });
    if (!Platform.isAndroid) return;
    _channel.invokeMethod<String>('take').then((what) {
      if (what != null) take(what);
    }, onError: (Object _) {});
  }
}
