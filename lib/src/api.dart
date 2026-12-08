/// Data access: Supabase REST + Kavora public API, with an offline cache.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'models.dart';
import 'storage.dart';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class LankaToday {
  final List<(String, double)> temps; // (city key, °C)
  final double? usd;
  const LankaToday(this.temps, this.usd);
}

class Api {
  static final http.Client _c = http.Client();
  static const _articleCols = 'slug,title,summary,lang,category,image_url,image_caption,youtube_id,author_name,featured,breaking,published_at,views';
  static const _headers = {'apikey': K.sbKey, 'Accept': 'application/json'};

  static Future<dynamic> _get(Uri u, {Map<String, String>? headers, Duration timeout = const Duration(seconds: 15)}) async {
    final r = await _c.get(u, headers: headers).timeout(timeout);
    if (r.statusCode != 200) throw ApiException('HTTP ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  static Future<dynamic> rest(String table, Map<String, String> q) =>
      _get(Uri.parse('${K.sbUrl}/rest/v1/$table').replace(queryParameters: q), headers: _headers);

  /// Network first; on failure fall back to the last cached copy (and say so).
  static Future<(T, bool fromCache)> cached<T>(String key, Future<dynamic> Function() fetch, T Function(dynamic) parse) async {
    try {
      final v = await fetch();
      unawaited(Disk.writeCache(key, v));
      return (parse(v), false);
    } catch (e) {
      final c = await Disk.readCache(key);
      if (c != null) return (parse(c.$1), true);
      rethrow;
    }
  }

  static Future<dynamic> peekCache(String key) async => (await Disk.readCache(key))?.$1;

  static String feedKey(String lang, String? cat, int offset) => 'feed|$lang|${cat ?? ''}|$offset';

  static Map<String, String> _feedQuery(String lang, String? cat, int offset, int limit) => {
    'select': _articleCols,
    'status': 'eq.published',
    'order': 'published_at.desc',
    'limit': '$limit',
    'offset': '$offset',
    if (lang != 'all') 'lang': 'eq.$lang',
    if (cat != null) 'category': 'eq.$cat',
  };

  static List<Article> parseArticles(dynamic v) => (v as List).whereType<Map<String, dynamic>>().map(Article.fromRow).where((a) => a.slug.isNotEmpty).toList();

  static Future<(List<Article>, bool)> feed(String lang, {String? cat, int offset = 0, int limit = K.pageSize}) =>
      cached(feedKey(lang, cat, offset), () => rest('articles', _feedQuery(lang, cat, offset, limit)), parseArticles);

  static Future<Article?> article(String slug) async {
    final (list, _) = await cached('article|$slug', () => rest('articles', {'select': '$_articleCols,body', 'slug': 'eq.$slug', 'limit': '1'}), parseArticles);
    return list.isEmpty ? null : list.first;
  }

  static Future<List<Article>> search(String text, String lang) async {
    final q = text.replaceAll(RegExp(r'[,()*%\\]'), ' ').trim();
    if (q.isEmpty) return [];
    final v = await rest('articles', {
      'select': _articleCols,
      'status': 'eq.published',
      'or': '(title.ilike.*$q*,summary.ilike.*$q*,body.ilike.*$q*)',
      'order': 'published_at.desc',
      'limit': '40',
      if (lang != 'all') 'lang': 'eq.$lang',
    });
    return parseArticles(v);
  }

  static Future<List<Article>> related(Article a, String lang) async {
    final (list, _) = await feed(lang, cat: a.category, limit: 7);
    return list.where((x) => x.slug != a.slug).take(4).toList();
  }

  static Future<(List<Video>, bool)> videos({int limit = 60}) => cached(
    'videos',
    () => rest('videos', {
      'select': 'youtube_id,title,description,thumbnail,lang,category,featured,published_at',
      'order': 'published_at.desc',
      'limit': '$limit',
    }),
    (v) => (v as List).whereType<Map<String, dynamic>>().map(Video.fromRow).where((x) => x.id.isNotEmpty).toList(),
  );

  static Future<List<Article>> popular(String lang) async {
    final (list, _) = await cached(
      'popular|$lang',
      () => _get(Uri.parse('${K.api}/popular?lang=${lang == 'all' ? 'si' : lang}&limit=5&days=7')),
      (v) => parseArticles((v as Map)['data'] ?? []),
    );
    return list;
  }

  static Future<(bool enabled, List<Comment>)> comments(String slug) async {
    final v = await _get(Uri.parse('${K.api}/comments').replace(queryParameters: {'slug': slug, 't': '${DateTime.now().millisecondsSinceEpoch ~/ 20000}'}));
    final m = v as Map<String, dynamic>;
    final list = ((m['data'] as List?) ?? []).whereType<Map<String, dynamic>>().map(Comment.fromRow).toList();
    return (m['enabled'] != false, list);
  }

  /// Returns 'approved' / 'pending', or throws with the server's message.
  static Future<String> postComment({required String slug, required String name, required String body, String? parentId, required int openedAt}) async {
    final r = await _c
        .post(
          Uri.parse('${K.api}/comments'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'slug': slug, 'name': name, 'body': body, 'parent_id': parentId, 'website': '', 't': openedAt}),
        )
        .timeout(const Duration(seconds: 20));
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    if (j['ok'] != true) throw ApiException('${j['error'] ?? 'HTTP ${r.statusCode}'}');
    return '${j['status'] ?? 'pending'}';
  }

  static Future<void> countView(String slug) async {
    try {
      await _c.post(
        Uri.parse('${K.sbUrl}/rest/v1/rpc/increment_view'),
        headers: {..._headers, 'Content-Type': 'application/json'},
        body: jsonEncode({'p_slug': slug}),
      );
    } catch (_) {}
  }

  static Future<void> ping({required String device, required String platform, required String version, required String lang, required bool notify}) async {
    final r = await _c.post(
      Uri.parse('${K.sbUrl}/rest/v1/rpc/app_ping'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode({'p_device': device, 'p_platform': platform, 'p_version': version, 'p_lang': lang, 'p_notify': notify}),
    );
    if (r.statusCode >= 300) throw ApiException('ping ${r.statusCode}');
  }

  /// Counts a tap on a push alert (anonymous; feeds the admin "opens" stat).
  static Future<void> alertOpened(int id) async {
    if (id <= 0) return;
    try {
      await _c
          .post(Uri.parse('${K.sbUrl}/rest/v1/rpc/app_alert_open'), headers: {..._headers, 'Content-Type': 'application/json'}, body: jsonEncode({'p_id': id}))
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  static Future<List<Alert>> alerts({int afterId = 0, int limit = 20}) async {
    final v = await rest('app_notifications', {
      'select': 'id,title,body,url,image,lang,kind,category,created_at',
      'order': 'id.desc',
      'limit': '$limit',
      if (afterId > 0) 'id': 'gt.$afterId',
    });
    return (v as List).whereType<Map<String, dynamic>>().map(Alert.fromRow).toList();
  }

  static const cities = [
    ('colombo', 'කොළඹ', 'Colombo', 6.93, 79.85),
    ('kandy', 'මහනුවර', 'Kandy', 7.29, 80.63),
    ('galle', 'ගාල්ල', 'Galle', 6.03, 80.22),
    ('jaffna', 'යාපනය', 'Jaffna', 9.66, 80.02),
  ];

  static Future<LankaToday?> lankaToday() async {
    final c = await Disk.readCache('lanka');
    if (c != null && DateTime.now().difference(c.$2).inMinutes < 30) return _parseLanka(c.$1);
    try {
      final lat = cities.map((c) => c.$4).join(','), lon = cities.map((c) => c.$5).join(',');
      final results = await Future.wait([
        _get(Uri.parse('https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current=temperature_2m&timezone=Asia%2FColombo')),
        _get(Uri.parse('https://open.er-api.com/v6/latest/USD')).catchError((_) => null),
      ]);
      final v = {'w': results[0], 'r': results[1]};
      await Disk.writeCache('lanka', v);
      return _parseLanka(v);
    } catch (_) {
      return c == null ? null : _parseLanka(c.$1);
    }
  }

  static LankaToday? _parseLanka(dynamic v) {
    try {
      final w = v['w'];
      final list = w is List ? w : [w];
      final temps = <(String, double)>[];
      for (var i = 0; i < list.length && i < cities.length; i++) {
        temps.add((cities[i].$1, (list[i]['current']['temperature_2m'] as num).toDouble()));
      }
      final usd = (v['r']?['rates']?['LKR'] as num?)?.toDouble();
      return LankaToday(temps, usd);
    } catch (_) {
      return null;
    }
  }
}
