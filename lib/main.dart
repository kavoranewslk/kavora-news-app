import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'src/account.dart';
import 'src/crash.dart';
import 'src/native.dart';
import 'src/state.dart';
import 'src/storage.dart';
import 'src/theme.dart';
import 'src/ui/onboarding.dart';
import 'src/ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Disk.init();
  String version = '2.2.0';
  try {
    version = (await PackageInfo.fromPlatform()).version;
  } catch (_) {}
  await AppState.I.init(version: version, platform: Native.platformName);
  // Crash reports go to our own database (anonymous install id only).
  if (kReleaseMode) CrashReporter.install();
  await Account.I.init();
  AppState.I.onSyncedApplied = () => unawaited(Native.setAlertPrefs());
  unawaited(Native.init());
  unawaited(Native.setAlertPrefs());
  runApp(const KavoraApp());
}

class KavoraApp extends StatelessWidget {
  const KavoraApp({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppState.I,
    builder: (context, _) {
      final s = AppState.I;
      return MaterialApp(
        title: 'Kavora News',
        debugShowCheckedModeBanner: false,
        theme: KTheme.build(Brightness.light),
        darkTheme: KTheme.build(Brightness.dark),
        themeMode: s.theme,
        locale: Locale(s.lang),
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          // Respect the system text size, but keep layouts sane at extremes.
          return MediaQuery(
            data: mq.copyWith(textScaler: mq.textScaler.clamp(minScaleFactor: .9, maxScaleFactor: 1.3)),
            child: child!,
          );
        },
        home: AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: s.onboarded ? const Shell(key: ValueKey('shell')) : const Onboarding(key: ValueKey('onboard')),
        ),
      );
    },
  );
}
