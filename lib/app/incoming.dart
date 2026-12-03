import 'dart:io';

import 'package:flutter/services.dart';

/// Books handed to Leaf by another app: "Open with" on the phone. The other
/// half is in MainActivity.kt, which copies the file to where Leaf can read
/// it and passes its path on.
class Incoming {
  static const _channel = MethodChannel('leaf/incoming');

  /// Calls [onFile] with the path of every file handed over from now on, and
  /// first with the one the app was started for, if there is one.
  static void listen(void Function(String path) onFile) {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      final path = call.arguments;
      if (call.method == 'incoming' && path is String) onFile(path);
    });
    _channel.invokeMethod<String>('take').then((path) {
      if (path != null) onFile(path);
    }, onError: (Object _) {});
  }
}
