import 'dart:io';

import 'package:flutter/services.dart';

/// What other apps hand to Leaf on the phone: books, by "Open with", and the
/// setup code for syncing, as a link that a camera app has read off the
/// desktop's screen. The other half is in MainActivity.kt, which copies a
/// book to where Leaf can read it and passes its path on.
class Incoming {
  static const _channel = MethodChannel('leaf/incoming');

  /// Calls [onFile] with the path of every book handed over from now on, and
  /// [onSetup] with every setup code; first of all with what the app was
  /// started for, if it was started for something.
  static void listen(void Function(String path) onFile, {required void Function(String code) onSetup}) {
    if (!Platform.isAndroid) return;
    void take(String what) => what.startsWith('leaf:') ? onSetup(what) : onFile(what);
    _channel.setMethodCallHandler((call) async {
      final what = call.arguments;
      if (call.method == 'incoming' && what is String) take(what);
    });
    _channel.invokeMethod<String>('take').then((what) {
      if (what != null) take(what);
    }, onError: (Object _) {});
  }
}
