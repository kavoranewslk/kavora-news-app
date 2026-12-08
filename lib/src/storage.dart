/// Small JSON-on-disk cache + image cache directory helpers.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

class Disk {
  static Directory? _data, _cache;

  static Future<void> init() async {
    _data = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}kavora');
    _cache = Directory('${(await getApplicationCacheDirectory()).path}${Platform.pathSeparator}kavora');
    await _data!.create(recursive: true);
    await _cache!.create(recursive: true);
  }

  static Directory get data => _data!;
  static Directory get cache => _cache!;
  static String hash(String s) => sha1.convert(utf8.encode(s)).toString();

  static File _file(Directory d, String name) => File('${d.path}${Platform.pathSeparator}$name');

  /// Persistent app data (saved articles, history).
  static Future<dynamic> readData(String name) async {
    try {
      final f = _file(data, name);
      if (!await f.exists()) return null;
      return jsonDecode(await f.readAsString());
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeData(String name, Object value) async {
    final f = _file(data, name);
    final tmp = _file(data, '$name.tmp');
    await tmp.writeAsString(jsonEncode(value), flush: true);
    await tmp.rename(f.path);
  }

  /// API response cache: returns (json, savedAt) or null.
  static Future<(dynamic, DateTime)?> readCache(String key) async {
    try {
      final f = _file(cache, 'api-${hash(key)}.json');
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      return (j['v'], DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt()));
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeCache(String key, Object? value) async {
    try {
      await _file(cache, 'api-${hash(key)}.json')
          .writeAsString(jsonEncode({'t': DateTime.now().millisecondsSinceEpoch, 'v': value}));
    } catch (_) {}
  }

  static Directory get images => Directory('${cache.path}${Platform.pathSeparator}img');

  static Future<int> cacheSize() async {
    var n = 0;
    try {
      await for (final e in cache.list(recursive: true, followLinks: false)) {
        if (e is File) n += await e.length();
      }
    } catch (_) {}
    return n;
  }

  static Future<void> clearCache() async {
    try {
      await for (final e in cache.list(followLinks: false)) {
        await e.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// Keep the image cache under [maxBytes] by deleting the least recently used files.
  static Future<void> trimImages({int maxBytes = 200 << 20}) async {
    try {
      if (!await images.exists()) return;
      final files = <File, FileStat>{};
      await for (final e in images.list(followLinks: false)) {
        if (e is File) files[e] = await e.stat();
      }
      var total = files.values.fold<int>(0, (a, s) => a + s.size);
      if (total <= maxBytes) return;
      final sorted = files.entries.toList()..sort((a, b) => a.value.accessed.compareTo(b.value.accessed));
      for (final e in sorted) {
        if (total <= maxBytes * 0.7) break;
        total -= e.value.size;
        await e.key.delete();
      }
    } catch (_) {}
  }
}
