// Shared setup for local verification runs (not part of CI).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kavora_news/src/account.dart';
import 'package:kavora_news/src/config.dart';
import 'package:kavora_news/src/state.dart';
import 'package:kavora_news/src/storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakePaths extends PathProviderPlatform {
  final String root;
  FakePaths(this.root);
  @override
  Future<String?> getApplicationSupportPath() async => '$root/support';
  @override
  Future<String?> getApplicationCachePath() async => '$root/cache';
  @override
  Future<String?> getTemporaryPath() async => '$root/tmp';
  @override
  Future<String?> getApplicationDocumentsPath() async => '$root/docs';
}

String env(String k) => Platform.environment[k] ?? '';

Future<void> bootApp({Map<String, Object> prefs = const {}}) async {
  HttpOverrides.global = null; // real network
  SharedPreferences.setMockInitialValues({'onboarded': true, ...prefs});
  FlutterSecureStorage.setMockInitialValues({});
  final dir = await Directory.systemTemp.createTemp('kavora-verify');
  PathProviderPlatform.instance = FakePaths(dir.path);
  await Disk.init();
  await AppState.I.init(version: '2.2.0', platform: 'linux');
  await Account.I.init();
}

/// Service-role helper for cleanup only.
Future<void> deleteUserByEmail(String email) async {
  final s = env('SB_SERVICE');
  if (s.isEmpty) return;
  final h = {'apikey': s, 'Authorization': 'Bearer $s'};
  final r = await http.get(Uri.parse('${K.sbUrl}/auth/v1/admin/users?per_page=200'), headers: h);
  final users = (jsonDecode(r.body)['users'] as List).cast<Map<String, dynamic>>();
  for (final u in users.where((u) => u['email'] == email)) {
    await http.delete(Uri.parse('${K.sbUrl}/auth/v1/admin/users/${u['id']}'), headers: h);
  }
}

Map<String, String> _svc() => {'apikey': env('SB_SERVICE'), 'Authorization': 'Bearer ${env('SB_SERVICE')}', 'Content-Type': 'application/json'};

Future<List<dynamic>> serviceGet(String path) async {
  final r = await http.get(Uri.parse('${K.sbUrl}/rest/v1/$path'), headers: _svc());
  if (r.statusCode != 200) throw StateError('serviceGet $path: ${r.statusCode} ${r.body}');
  return jsonDecode(r.body) as List;
}

/// Puts a table slice back exactly as it was (delete the slice, re-insert the snapshot).
Future<void> restoreRows(String table, String filter, List<dynamic> rows, {required String conflict}) async {
  await http.delete(Uri.parse('${K.sbUrl}/rest/v1/$table?$filter'), headers: _svc());
  if (rows.isEmpty) return;
  final r = await http.post(
    Uri.parse('${K.sbUrl}/rest/v1/$table?on_conflict=$conflict'),
    headers: {..._svc(), 'Prefer': 'resolution=merge-duplicates,return=minimal'},
    body: jsonEncode(rows),
  );
  if (r.statusCode >= 300) throw StateError('restore $table: ${r.statusCode} ${r.body}');
}

Future<void> loadFonts() async {
  Future<void> fam(String name, List<String> assets) async {
    final l = FontLoader(name);
    for (final a in assets) {
      l.addFont(rootBundle.load(a));
    }
    await l.load();
  }

  await fam('Inter', [for (final w in [400, 500, 600, 700, 800]) 'assets/fonts/Inter-$w.ttf'].where((p) => File(p).existsSync()).toList());
  await fam('NotoSansSinhala', [for (final w in [400, 500, 600, 700, 800]) 'assets/fonts/NotoSansSinhala-$w.ttf']);
  await fam('NotoSerifSinhala', [for (final w in [600, 700, 800]) 'assets/fonts/NotoSerifSinhala-$w.ttf']);
  final icons = File('${env('HOME')}/.local/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  final l = FontLoader('MaterialIcons')..addFont(icons.readAsBytes().then((b) => ByteData.view(b.buffer)));
  await l.load();
  final roboto = FontLoader('Roboto')
    ..addFont(File('${env('HOME')}/.local/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
  await roboto.load();
}
