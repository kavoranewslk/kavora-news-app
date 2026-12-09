/// Crash & error reporting to Kavora's own database (no third-party SDK).
///
/// Uncaught Flutter/Dart errors are sent to `rpc/app_report_error` with the
/// anonymous install id, platform and version — never the user's email or the
/// article they were reading. The server de-duplicates by fingerprint and caps
/// each device at 20 reports an hour; the app additionally sends each distinct
/// error only once per session.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'config.dart';
import 'state.dart';

class CrashReporter {
  CrashReporter._();

  static final Set<String> _sent = {};
  static int _count = 0;
  static bool _installed = false;

  /// Test hook: replaces the network call.
  @visibleForTesting
  static Future<void> Function(Map<String, dynamic> body)? sender;

  static void install() {
    if (_installed) return;
    _installed = true;
    final prevFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      if (kReleaseMode) {
        FlutterError.presentError(details);
      } else {
        prevFlutter?.call(details);
      }
      // Layout overflow warnings are debug-only noise.
      if (details.silent) return;
      unawaited(report(details.exception, details.stack, kind: 'flutter'));
    };
    final prevPlatform = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(report(error, stack, kind: 'dart'));
      return prevPlatform?.call(error, stack) ?? true;
    };
  }

  static String _clean(String s) => s
      // Strip anything that looks like a token or e-mail before it leaves the device.
      .replaceAll(RegExp(r'eyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+'), '<jwt>')
      .replaceAll(RegExp(r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}'), '<email>')
      .replaceAll(RegExp(r'(apikey|Bearer|refresh_token|access_token|password)[=: "]+[^\s,"&]+', caseSensitive: false), r'$1=<redacted>');

  /// Reports one error. Safe to call from anywhere; never throws.
  static Future<void> report(Object error, StackTrace? stack, {String kind = 'error'}) async {
    try {
      final message = _clean('${error.runtimeType}: $error');
      final st = _clean((stack ?? StackTrace.empty).toString());
      final key = '$kind|$message|${st.length > 300 ? st.substring(0, 300) : st}';
      if (_sent.contains(key) || _count >= 15) return;
      _sent.add(key);
      _count++;
      final s = AppState.I;
      final body = {
        'p_device': s.deviceId,
        'p_platform': s.platform,
        'p_version': s.version,
        'p_kind': kind,
        'p_message': message.length > 600 ? message.substring(0, 600) : message,
        'p_stack': st.length > 4000 ? st.substring(0, 4000) : st,
      };
      final send = sender;
      if (send != null) {
        await send(body);
        return;
      }
      if (s.deviceId.isEmpty) return;
      await http
          .post(
            Uri.parse('${K.sbUrl}/rest/v1/rpc/app_report_error'),
            headers: {'apikey': K.sbKey, 'Authorization': 'Bearer ${K.sbKey}', 'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      /* reporting must never crash the app */
    }
  }

  @visibleForTesting
  static void resetForTest() {
    _sent.clear();
    _count = 0;
  }
}
