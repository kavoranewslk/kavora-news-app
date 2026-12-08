/// Platform integration: Android native channel, desktop notifications, deep links.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'api.dart';
import 'models.dart';
import 'state.dart';

class Native {
  static const _ch = MethodChannel('lk.kavoranews.app/native');
  static final _links = StreamController<String>.broadcast();
  static final _alerts = StreamController<Alert>.broadcast();
  static String? _pendingLink;

  /// Links to open (deep links, notification taps, widget taps).
  static Stream<String> get links => _links.stream;

  /// Alerts that arrived while the app was in the foreground (shown as an in-app banner).
  static Stream<Alert> get alerts => _alerts.stream;

  static bool get isAndroid => !kIsWeb && Platform.isAndroid;
  static bool get isDesktop => !kIsWeb && (Platform.isWindows || Platform.isLinux);

  static String get platformName {
    if (kIsWeb) return 'web';
    if (Platform.isAndroid) return 'android';
    if (Platform.isWindows) return 'windows';
    if (Platform.isLinux) return 'linux';
    return Platform.operatingSystem;
  }

  static String? takePendingLink() {
    final l = _pendingLink;
    _pendingLink = null;
    return l;
  }

  /// Notification taps carry `ka=<alert id>`: count the open, then drop the marker.
  @visibleForTesting
  static String trackAlertLink(String l) {
    final u = Uri.tryParse(l);
    final id = int.tryParse(u?.queryParameters['ka'] ?? '');
    if (u == null || id == null) return l;
    unawaited(Api.alertOpened(id));
    final q = Map.of(u.queryParameters)..remove('ka');
    if (q.isNotEmpty) return u.replace(queryParameters: q).toString();
    return '${l.split('?').first}${u.hasFragment ? '#${u.fragment}' : ''}';
  }

  static void _emitLink(String raw) {
    final l = trackAlertLink(raw);
    if (_links.hasListener) {
      _links.add(l);
    } else {
      _pendingLink = l;
    }
  }

  static Future<void> init() async {
    if (kIsWeb) return;
    // Deep links (App Links, kavoranews://, notification + widget taps on Android).
    try {
      final al = AppLinks();
      final first = await al.getInitialLink();
      if (first != null) _pendingLink = trackAlertLink(first.toString());
      al.uriLinkStream.listen((u) {
        if (u.toString() != first?.toString() || _pendingLink == null) _emitLink(u.toString());
      });
    } catch (_) {}
    if (isAndroid) {
      _ch.setMethodCallHandler((call) async {
        if (call.method == 'alert') {
          try {
            _alerts.add(Alert.fromRow(jsonDecode(call.arguments as String) as Map<String, dynamic>));
          } catch (_) {}
        }
        return null;
      });
      await _invoke('setLang', {'lang': AppState.I.newsLang == 'en' ? 'en' : 'si'});
      await _invoke('setForeground', {'value': true});
    }
    if (isDesktop) await DesktopAlerts.init();
  }

  /// Adds the `ka=<id>` open-tracking marker to an alert URL.
  static String withAlertMarker(String url, int id) {
    final u = url.isEmpty ? '/' : url;
    return '$u${u.contains('?') ? '&' : '?'}ka=$id';
  }

  static Future<T?> _invoke<T>(String m, [Object? args]) async {
    if (!isAndroid) return null;
    try {
      return await _ch.invokeMethod<T>(m, args);
    } catch (e) {
      debugPrint('native $m: $e');
      return null;
    }
  }

  static Future<void> setForeground(bool v) => _invoke('setForeground', {'value': v});

  /// 'granted' | 'denied' | 'default'
  static Future<String> notifyPermission() async {
    if (isAndroid) return await _invoke<String>('notifyPermission') ?? 'default';
    return isDesktop ? 'granted' : 'denied';
  }

  /// Turns breaking-news alerts on/off. Returns false if the OS permission was refused.
  static Future<bool> setNotify(bool on, String lang) async {
    if (isAndroid) {
      final ok = await _invoke<bool>('setNotify', {'enabled': on, 'lang': lang}) ?? false;
      return !on || ok;
    }
    if (isDesktop && on) await DesktopAlerts.requestPermission();
    return true;
  }

  /// Alert type filter + quiet hours (Android background worker reads these).
  static Future<void> setAlertPrefs() {
    final s = AppState.I;
    return _invoke('setAlertPrefs', {
      'kind': s.notifyKind,
      'quiet': s.quiet,
      'from': s.quietFrom,
      'to': s.quietTo,
      'lang': s.notifyLang,
      'cats': s.notifyCats.join(','),
    });
  }

  static Future<void> pollNow() => _invoke('pollNow');
  static Future<void> openNotificationSettings() => _invoke('openNotificationSettings');
  static Future<void> setWidgetLang(String lang) => _invoke('setLang', {'lang': lang});
  static Future<void> refreshWidgets() => _invoke('refreshWidgets');
  static Future<bool> canPinWidget() async => await _invoke<bool>('canPinWidget') ?? false;
  static Future<bool> pinWidget() async => await _invoke<bool>('pinWidget') ?? false;
  static Future<bool> canInstallPackages() async => await _invoke<bool>('canInstallPackages') ?? true;
  static Future<void> openInstallSettings() => _invoke('openInstallSettings');
  static Future<bool> installApk(String path) async => await _invoke<bool>('installApk', {'path': path}) ?? false;
}

/// Windows / Linux: polls the alert feed while the app runs and shows system notifications.
class DesktopAlerts {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static Timer? _timer;
  static bool _ready = false;

  /// Linux notifications need a D-Bus session bus (missing in some minimal/kiosk sessions).
  static bool _hasSessionBus() {
    if (!Platform.isLinux) return true;
    final env = Platform.environment;
    if ((env['DBUS_SESSION_BUS_ADDRESS'] ?? '').isNotEmpty) return true;
    final rt = env['XDG_RUNTIME_DIR'];
    return rt != null && File('$rt/bus').existsSync();
  }

  static Future<void> init() async {
    if (_hasSessionBus()) {
      // The plugin can fail inside a stream listener, outside try/catch — so guard the whole zone.
      final done = Completer<void>();
      runZonedGuarded(
        () async {
          await _initPlugin();
          if (!done.isCompleted) done.complete();
        },
        (e, _) {
          debugPrint('desktop notifications unavailable: $e');
          _ready = false;
          if (!done.isCompleted) done.complete();
        },
      );
      await done.future;
    }
    unawaited(poll());
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => poll());
  }

  static Future<void> _initPlugin() async {
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final icon = Platform.isWindows ? '$exeDir\\data\\flutter_assets\\assets\\brand\\icon.png' : '$exeDir/data/flutter_assets/assets/brand/icon.png';
      await _plugin.initialize(
        settings: InitializationSettings(
          linux: LinuxInitializationSettings(defaultActionName: 'Open', defaultIcon: FilePathLinuxIcon(icon)),
          windows: WindowsInitializationSettings(
            appName: 'Kavora News',
            appUserModelId: 'lk.kavoranews.app',
            guid: '5b0a7c1e-3c55-4f43-9a51-6a8c0f2b7d19',
            iconPath: icon,
          ),
        ),
        onDidReceiveNotificationResponse: (r) {
          final p = r.payload;
          if (p != null && p.isNotEmpty) Native._emitLink(p);
        },
      );
      _ready = true;
    } catch (e) {
      debugPrint('desktop notifications unavailable: $e');
    }
  }

  static Future<void> requestPermission() async {}

  static Future<void> poll() async {
    final p = AppState.I.prefs;
    final last = p.getInt('alertLastId') ?? 0;
    try {
      final items = await Api.alerts(afterId: last, limit: 10);
      if (items.isEmpty) return;
      final maxId = items.map((a) => a.id).reduce((a, b) => a > b ? a : b);
      await p.setInt('alertLastId', maxId);
      if (last == 0) return; // first run: don't replay old alerts
      final s = AppState.I;
      final fresh =
          items
              .where((a) => s.notifyLang == 'all' || a.lang.isEmpty || a.lang == s.notifyLang)
              .where((a) => s.notifyKind != 'breaking' || a.kind == 'breaking')
              .where((a) => s.wantsCategory(a.category))
              .toList()
            ..sort((a, b) => a.id.compareTo(b.id));
      // Quiet hours: keep the in-app alert list, but skip the system pop-up.
      final popup = s.notify && _ready && !s.inQuietHours;
      for (final a in fresh.take(3)) {
        Native._alerts.add(a);
        if (popup) {
          await _plugin.show(
            id: a.id % 0x7fffffff,
            title: a.title,
            body: a.body.isEmpty ? (a.kind == 'breaking' ? '⚡ Breaking · Kavora News' : 'Kavora News') : a.body,
            notificationDetails: const NotificationDetails(
              linux: LinuxNotificationDetails(urgency: LinuxNotificationUrgency.critical),
              windows: WindowsNotificationDetails(),
            ),
            payload: Native.withAlertMarker(a.url, a.id),
          );
        }
      }
    } catch (_) {}
  }

  static void dispose() => _timer?.cancel();
}
