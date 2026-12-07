import 'dart:io';

import 'package:flutter/services.dart';

/// Whether the connection in use may cost by the megabyte: mobile data, or a
/// Wi-Fi marked as such. Only the phone can tell, and where it cannot say it
/// is taken to be; the desktop's never is.
Future<bool> connectionIsMetered() async {
  if (!Platform.isAndroid) return false;
  try {
    return await const MethodChannel('alice/incoming').invokeMethod<bool>('metered') ?? true;
  } on Object {
    return true;
  }
}
