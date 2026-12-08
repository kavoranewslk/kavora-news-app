/// In-app updates for Android (APK), Windows (installer) and Linux (AppImage / deb / rpm).
///
/// The release workflow publishes `update.json`:
/// { "version": "2.0.1", "min_version": "2.0.0", "date": "...", "notes": {"si": [...], "en": [...]},
///   "assets": { "android": {"url", "sha256", "size"}, "windows-x64": {...}, "linux-x64-appimage": {...},
///               "linux-arm64-appimage", "linux-x64-deb", "linux-arm64-deb", "linux-x64-rpm", "linux-arm64-rpm" } }
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'config.dart';
import 'format.dart';
import 'native.dart';
import 'state.dart';

class UpdateAsset {
  final String url, sha256;
  final int size;
  const UpdateAsset(this.url, this.sha256, this.size);
}

class UpdateInfo {
  final String version, minVersion;
  final DateTime? date;
  final Map<String, List<String>> notes;
  final Map<String, UpdateAsset> assets;
  const UpdateInfo(this.version, this.minVersion, this.date, this.notes, this.assets);

  factory UpdateInfo.fromJson(Map<String, dynamic> j) {
    final notes = <String, List<String>>{};
    (j['notes'] as Map? ?? {}).forEach((k, v) => notes['$k'] = (v is List ? v : ['$v']).map((e) => '$e').toList());
    final assets = <String, UpdateAsset>{};
    (j['assets'] as Map? ?? {}).forEach((k, v) {
      if (v is Map && v['url'] != null) assets['$k'] = UpdateAsset('${v['url']}', '${v['sha256'] ?? ''}', (v['size'] as num?)?.toInt() ?? 0);
    });
    return UpdateInfo('${j['version']}', '${j['min_version'] ?? '0.0.0'}', DateTime.tryParse('${j['date']}'), notes, assets);
  }

  List<String> notesFor(String lang) => notes[lang] ?? notes['en'] ?? notes['si'] ?? const [];
}

enum InstallKind { android, windows, appimage, deb, rpm, unsupported }

enum UpdatePhase { idle, checking, available, downloading, verifying, installing, done, error }

class Updater extends ChangeNotifier {
  Updater._();
  static final Updater I = Updater._();

  UpdateInfo? info;
  UpdatePhase phase = UpdatePhase.idle;
  double progress = 0; // 0..1
  int received = 0, total = 0;
  String? error;
  DateTime? lastCheck;
  InstallKind? _kind;
  String? manualCommand; // Linux deb/rpm fallback

  bool get hasUpdate => info != null && compareVersions(info!.version, AppState.I.version) > 0;
  bool get mandatory => info != null && compareVersions(AppState.I.version, info!.minVersion) < 0;
  bool get busy => phase == UpdatePhase.downloading || phase == UpdatePhase.verifying || phase == UpdatePhase.installing;

  static final http.Client _c = http.Client();

  Future<InstallKind> kind() async => _kind ??= await _detect();

  static String get _arch => Abi.current() == Abi.linuxArm64 || Abi.current() == Abi.windowsArm64 ? 'arm64' : 'x64';

  Future<InstallKind> _detect() async {
    if (kIsWeb) return InstallKind.unsupported;
    if (Platform.isAndroid) return InstallKind.android;
    if (Platform.isWindows) {
      // Installed by our setup (per-user, %LOCALAPPDATA%\Kavora News) → self-update. Portable zip → download page.
      final exe = Platform.resolvedExecutable.toLowerCase();
      final local = (Platform.environment['LOCALAPPDATA'] ?? '').toLowerCase();
      return local.isNotEmpty && exe.startsWith(local) ? InstallKind.windows : InstallKind.unsupported;
    }
    if (Platform.isLinux) {
      if ((Platform.environment['APPIMAGE'] ?? '').isNotEmpty) return InstallKind.appimage;
      if (Platform.resolvedExecutable.startsWith('/opt/kavora-news/')) {
        if (await _ok('dpkg-query', ['-W', 'kavora-news'])) return InstallKind.deb;
        if (await _ok('rpm', ['-q', 'kavora-news'])) return InstallKind.rpm;
      }
    }
    return InstallKind.unsupported;
  }

  static Future<bool> _ok(String cmd, List<String> args) async {
    try {
      return (await Process.run(cmd, args)).exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  String? assetKey(InstallKind k) => switch (k) {
        InstallKind.android => 'android',
        InstallKind.windows => 'windows-x64',
        InstallKind.appimage => 'linux-$_arch-appimage',
        InstallKind.deb => 'linux-$_arch-deb',
        InstallKind.rpm => 'linux-$_arch-rpm',
        InstallKind.unsupported => null,
      };

  /// Fetches update.json. Returns true when a newer version exists.
  Future<bool> check({bool manual = false}) async {
    if (kIsWeb || busy) return hasUpdate;
    phase = UpdatePhase.checking;
    error = null;
    notifyListeners();
    Object? lastErr;
    for (final url in K.updateManifests) {
      try {
        final r = await _c.get(Uri.parse('$url?t=${DateTime.now().millisecondsSinceEpoch ~/ 60000}')).timeout(const Duration(seconds: 15));
        if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
        info = UpdateInfo.fromJson(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>);
        lastCheck = DateTime.now();
        phase = hasUpdate ? UpdatePhase.available : UpdatePhase.idle;
        notifyListeners();
        return hasUpdate;
      } catch (e) {
        lastErr = e;
      }
    }
    phase = UpdatePhase.idle;
    if (manual) {
      error = '$lastErr';
      phase = UpdatePhase.error;
    }
    notifyListeners();
    return false;
  }

  /// Should the "update available" prompt be shown now (respects "Later" for 24 h)?
  bool shouldPrompt() {
    if (!hasUpdate) return false;
    if (mandatory) return true;
    final p = AppState.I.prefs;
    final skipped = p.getString('skipVersion');
    final until = p.getInt('skipUntil') ?? 0;
    return !(skipped == info!.version && DateTime.now().millisecondsSinceEpoch < until);
  }

  void snooze() {
    final p = AppState.I.prefs;
    p.setString('skipVersion', info?.version ?? '');
    p.setInt('skipUntil', DateTime.now().add(const Duration(hours: 24)).millisecondsSinceEpoch);
  }

  /// Download → verify sha256 → hand over to the platform installer.
  /// Returns normally when the installer was launched (the app may exit right after).
  Future<void> install() async {
    final i = info;
    if (i == null || busy) return;
    final k = await kind();
    final key = assetKey(k);
    final asset = key == null ? null : i.assets[key];
    if (asset == null) throw UnsupportedError('no-asset');
    error = null;
    manualCommand = null;
    try {
      phase = UpdatePhase.downloading;
      progress = 0;
      received = 0;
      total = asset.size;
      notifyListeners();
      final file = await _download(asset, k);
      phase = UpdatePhase.installing;
      notifyListeners();
      await _launch(file, k);
      phase = UpdatePhase.done;
      notifyListeners();
    } catch (e) {
      phase = UpdatePhase.error;
      error = '$e';
      notifyListeners();
      rethrow;
    }
  }

  Future<File> _download(UpdateAsset a, InstallKind k) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}${Platform.pathSeparator}updates');
    if (await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
    await dir.create(recursive: true);
    final name = Uri.parse(a.url).pathSegments.last;
    final file = File('${dir.path}${Platform.pathSeparator}$name');
    final req = http.Request('GET', Uri.parse(a.url));
    final res = await _c.send(req).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    if ((res.contentLength ?? 0) > 0) total = res.contentLength!;
    final sink = file.openWrite();
    final digest = _DigestSink();
    final hasher = sha256.startChunkedConversion(digest);
    var lastNotify = DateTime.now();
    try {
      await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
        sink.add(chunk);
        hasher.add(chunk);
        received += chunk.length;
        if (total > 0) progress = received / total;
        if (DateTime.now().difference(lastNotify).inMilliseconds > 120) {
          lastNotify = DateTime.now();
          notifyListeners();
        }
      }
    } finally {
      await sink.close();
    }
    hasher.close();
    phase = UpdatePhase.verifying;
    notifyListeners();
    if (a.sha256.isNotEmpty && digest.value.toString() != a.sha256.toLowerCase()) {
      await file.delete();
      throw const FormatException('checksum');
    }
    return file;
  }

  Future<void> _launch(File f, InstallKind k) async {
    switch (k) {
      case InstallKind.android:
        if (!await Native.canInstallPackages()) throw StateError('install-permission');
        if (!await Native.installApk(f.path)) throw StateError('installer');
      case InstallKind.windows:
        // NSIS: /P = passive (progress only), /R = relaunch the app when done.
        await Process.start(f.path, ['/P', '/R'], mode: ProcessStartMode.detached);
        await Future<void>.delayed(const Duration(milliseconds: 600));
        exit(0);
      case InstallKind.appimage:
        final target = Platform.environment['APPIMAGE']!;
        final tmp = File('$target.new');
        await f.copy(tmp.path);
        await Process.run('chmod', ['755', tmp.path]);
        await tmp.rename(target);
        await _relaunch(target);
      case InstallKind.deb:
      case InstallKind.rpm:
        final cmd = k == InstallKind.deb
            ? ['apt-get', 'install', '-y', '--allow-downgrades', f.path]
            : (await _ok('which', ['dnf']) ? ['dnf', 'install', '-y', f.path] : ['zypper', '--non-interactive', 'install', '--allow-unsigned-rpm', f.path]);
        ProcessResult? r;
        try {
          r = await Process.run('pkexec', cmd);
        } catch (_) {}
        if (r == null || r.exitCode != 0) {
          manualCommand = k == InstallKind.deb
              ? 'sudo apt update && sudo apt install --only-upgrade kavora-news'
              : 'sudo dnf upgrade --refresh kavora-news';
          throw StateError('pkexec');
        }
        await _relaunch('/usr/bin/kavora-news');
      case InstallKind.unsupported:
        throw UnsupportedError('unsupported');
    }
  }

  /// Linux is single-instance (GApplication), so start the new copy only after this one exits.
  static Future<Never> _relaunch(String exe) async {
    final q = "'${exe.replaceAll("'", "'\\''")}'";
    await Process.start('sh', ['-c', 'sleep 1.5; exec $q'], mode: ProcessStartMode.detached);
    exit(0);
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
