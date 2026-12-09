/// Mobile Studio data layer — the same backend the web Studio uses.
///
/// * Articles, site videos and automation rules go straight to PostgREST with
///   the signed-in user's JWT; Postgres RLS (`is_staff()`) decides what's allowed.
/// * Images go to the `media` storage bucket (staff-only write policy).
/// * Site rebuilds / build status / channel import go through the `studio` edge function.
/// * YouTube: the `youtube` edge function holds the encrypted channel token and
///   hands staff a short-lived access token; the app then calls the YouTube
///   Data / Analytics APIs directly (exactly like the web Studio).
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../account.dart';
import '../config.dart';

class StudioException implements Exception {
  /// i18n key for `st()` (prefix `err_`), or a raw message.
  final String key;
  final String detail;
  StudioException(this.key, [this.detail = '']);
  @override
  String toString() => detail.isEmpty ? key : '$key: $detail';
}

// ---------------------------------------------------------------- helpers

const slOffset = Duration(hours: 5, minutes: 30);

String slugify(String s) {
  final out = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  final cut = out.length > 80 ? out.substring(0, 80) : out;
  return cut.replaceAll(RegExp(r'-+$'), '');
}

/// Sinhala titles slugify to nothing — fall back to a dated slug (same rule as web Studio).
String autoSlug(String title, {DateTime? now}) {
  final s = slugify(title);
  if (s.length >= 6) return s;
  final d = (now ?? DateTime.now()).toUtc().add(slOffset);
  String two(int n) => n.toString().padLeft(2, '0');
  return 'news-${d.year}${two(d.month)}${two(d.day)}-${two(d.hour)}${two(d.minute)}${s.isEmpty ? '' : '-$s'}';
}

/// Accepts an 11-char id or any YouTube URL form.
String? ytId(String? input) {
  final s = (input ?? '').trim();
  if (RegExp(r'^[\w-]{11}$').hasMatch(s)) return s;
  final m = RegExp(r'(?:youtu\.be/|youtube(?:-nocookie)?\.com/(?:watch\?(?:.*&)?v=|embed/|shorts/|live/|v/))([\w-]{11})').firstMatch(s);
  return m?.group(1);
}

String ytThumb(String id) => 'https://i.ytimg.com/vi/$id/hqdefault.jpg';

/// Plain-text summary from markdown (used when publishing without a summary).
String autoSummary(String body) {
  final t = body.replaceAll(RegExp(r'[#*>\[\]()!_`-]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > 180 ? t.substring(0, 180) : t;
}

String _enc(String v) => Uri.encodeComponent(v);

// ----------------------------------------------------------------- models

enum PubState { draft, scheduled, published }

class StudioArticle {
  final String id, slug, title, summary, body, lang, category, imageUrl, imageCaption, authorName, status;
  final String? youtubeId;
  final bool featured, breaking;
  final DateTime? publishedAt, updatedAt;
  final int views;

  const StudioArticle({
    this.id = '',
    this.slug = '',
    this.title = '',
    this.summary = '',
    this.body = '',
    this.lang = 'si',
    this.category = 'local',
    this.imageUrl = '',
    this.imageCaption = '',
    this.authorName = 'Kavora News',
    this.status = 'draft',
    this.youtubeId,
    this.featured = false,
    this.breaking = false,
    this.publishedAt,
    this.updatedAt,
    this.views = 0,
  });

  static String _s(Object? v) => v == null ? '' : '$v';

  factory StudioArticle.fromRow(Map<String, dynamic> r) => StudioArticle(
    id: _s(r['id']),
    slug: _s(r['slug']),
    title: _s(r['title']),
    summary: _s(r['summary']),
    body: _s(r['body']),
    lang: _s(r['lang']).isEmpty ? 'si' : _s(r['lang']),
    category: _s(r['category']).isEmpty ? 'local' : _s(r['category']),
    imageUrl: _s(r['image_url']),
    imageCaption: _s(r['image_caption']),
    authorName: _s(r['author_name']).isEmpty ? 'Kavora News' : _s(r['author_name']),
    status: _s(r['status']).isEmpty ? 'draft' : _s(r['status']),
    youtubeId: _s(r['youtube_id']).isEmpty ? null : _s(r['youtube_id']),
    featured: r['featured'] == true,
    breaking: r['breaking'] == true,
    publishedAt: DateTime.tryParse(_s(r['published_at'])),
    updatedAt: DateTime.tryParse(_s(r['updated_at'])),
    views: (r['views'] as num?)?.toInt() ?? 0,
  );

  bool get isNew => id.isEmpty;

  PubState stateAt(DateTime now) {
    if (status != 'published') return PubState.draft;
    final p = publishedAt;
    return p != null && p.isAfter(now) ? PubState.scheduled : PubState.published;
  }

  PubState get state => stateAt(DateTime.now());

  /// Fields the editor may write (id, views and timestamps are server-owned).
  Map<String, dynamic> payload() => {
    'slug': slug,
    'title': title.trim(),
    'summary': summary.trim(),
    'body': body,
    'lang': lang,
    'category': category,
    'image_url': imageUrl.trim(),
    'image_caption': imageCaption.trim(),
    'youtube_id': youtubeId,
    'author_name': authorName.trim().isEmpty ? 'Kavora News' : authorName.trim(),
    'status': status,
    'featured': featured,
    'breaking': breaking,
    'published_at': publishedAt?.toUtc().toIso8601String(),
  };

  Map<String, dynamic> toJson() => {'id': id, ...payload(), 'views': views, 'updated_at': updatedAt?.toUtc().toIso8601String()};

  StudioArticle copyWith({
    String? id,
    String? slug,
    String? title,
    String? summary,
    String? body,
    String? lang,
    String? category,
    String? imageUrl,
    String? imageCaption,
    String? authorName,
    String? status,
    String? Function()? youtubeId,
    bool? featured,
    bool? breaking,
    DateTime? Function()? publishedAt,
  }) => StudioArticle(
    id: id ?? this.id,
    slug: slug ?? this.slug,
    title: title ?? this.title,
    summary: summary ?? this.summary,
    body: body ?? this.body,
    lang: lang ?? this.lang,
    category: category ?? this.category,
    imageUrl: imageUrl ?? this.imageUrl,
    imageCaption: imageCaption ?? this.imageCaption,
    authorName: authorName ?? this.authorName,
    status: status ?? this.status,
    youtubeId: youtubeId != null ? youtubeId() : this.youtubeId,
    featured: featured ?? this.featured,
    breaking: breaking ?? this.breaking,
    publishedAt: publishedAt != null ? publishedAt() : this.publishedAt,
    updatedAt: updatedAt,
    views: views,
  );
}

class YtVideo {
  final String id, title, description, privacy, thumb, duration;
  final List<String> tags;
  final String categoryId, defaultLanguage;
  final DateTime? publishedAt, publishAt;
  final int views, likes, comments;
  final bool? syntheticMedia;

  const YtVideo({
    required this.id,
    this.title = '',
    this.description = '',
    this.privacy = 'public',
    this.thumb = '',
    this.duration = '',
    this.tags = const [],
    this.categoryId = '25',
    this.defaultLanguage = '',
    this.publishedAt,
    this.publishAt,
    this.views = 0,
    this.likes = 0,
    this.comments = 0,
    this.syntheticMedia,
  });

  factory YtVideo.fromApi(Map<String, dynamic> v) {
    final sn = (v['snippet'] as Map?)?.cast<String, dynamic>() ?? {};
    final st = (v['status'] as Map?)?.cast<String, dynamic>() ?? {};
    final stats = (v['statistics'] as Map?)?.cast<String, dynamic>() ?? {};
    final th = (sn['thumbnails'] as Map?)?.cast<String, dynamic>() ?? {};
    String thumb = '';
    for (final k in ['medium', 'high', 'default']) {
      final t = th[k];
      if (t is Map && t['url'] != null) {
        thumb = '${t['url']}';
        break;
      }
    }
    int n(Object? x) => int.tryParse('${x ?? 0}') ?? 0;
    return YtVideo(
      id: '${v['id']}',
      title: '${sn['title'] ?? ''}',
      description: '${sn['description'] ?? ''}',
      privacy: '${st['privacyStatus'] ?? 'public'}',
      thumb: thumb.isEmpty ? ytThumb('${v['id']}') : thumb,
      duration: '${(v['contentDetails'] as Map?)?['duration'] ?? ''}',
      tags: ((sn['tags'] as List?) ?? const []).map((e) => '$e').toList(),
      categoryId: '${sn['categoryId'] ?? '25'}',
      defaultLanguage: '${sn['defaultLanguage'] ?? ''}',
      publishedAt: DateTime.tryParse('${sn['publishedAt'] ?? ''}'),
      publishAt: DateTime.tryParse('${st['publishAt'] ?? ''}'),
      views: n(stats['viewCount']),
      likes: n(stats['likeCount']),
      comments: n(stats['commentCount']),
      syntheticMedia: st['containsSyntheticMedia'] is bool ? st['containsSyntheticMedia'] as bool : null,
    );
  }

  /// ISO-8601 duration → seconds (PT1M5S → 65).
  int get seconds {
    final m = RegExp(r'P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?').firstMatch(duration);
    if (m == null) return 0;
    int g(int i) => int.tryParse(m.group(i) ?? '') ?? 0;
    return g(1) * 86400 + g(2) * 3600 + g(3) * 60 + g(4);
  }

  bool get isShort => seconds > 0 && seconds <= 180;
  bool get isScheduled => privacy == 'private' && publishAt != null && publishAt!.isAfter(DateTime.now());
}

class ChannelInfo {
  final String id, title, thumb, uploads;
  final int subscribers, views, videos;
  const ChannelInfo({this.id = '', this.title = '', this.thumb = '', this.uploads = '', this.subscribers = 0, this.views = 0, this.videos = 0});
}

// -------------------------------------------------------------------- API

class Studio {
  Studio._();

  static http.Client get _c => Account.httpClient;

  static const _articleCols =
      'id,slug,title,summary,body,lang,category,image_url,image_caption,youtube_id,author_name,status,featured,breaking,published_at,views,updated_at';

  static dynamic _decode(http.Response r) {
    if (r.statusCode == 401) throw AuthException('auth_err_session');
    if (r.statusCode == 403) throw StudioException('err_forbidden');
    if (r.statusCode == 409 || r.body.contains('"23505"')) throw StudioException('err_slug_taken');
    if (r.statusCode >= 300) {
      var msg = 'HTTP ${r.statusCode}';
      try {
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        if (j is Map) msg = '${j['message'] ?? j['error'] ?? msg}';
      } catch (_) {}
      throw StudioException('err_server', msg);
    }
    if (r.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  static void _requireStaff() {
    if (!Account.I.signedIn || !Account.I.isAdmin) throw AuthException('auth_err_forbidden');
  }

  // ------------------------------------------------------------- articles

  /// [state]: null = all, or a [PubState]. Newest edits first.
  static Future<List<StudioArticle>> articles({PubState? state, String query = '', int offset = 0, int limit = 30}) async {
    _requireStaff();
    final now = _enc(DateTime.now().toUtc().toIso8601String());
    final f = switch (state) {
      null => '',
      PubState.draft => '&status=eq.draft',
      PubState.scheduled => '&status=eq.published&published_at=gt.$now',
      PubState.published => '&status=eq.published&published_at=lte.$now',
    };
    final q = query.trim().replaceAll(RegExp(r'[*,()]'), ' ').trim();
    final search = q.isEmpty ? '' : '&or=(title.ilike.*${_enc(q)}*,slug.ilike.*${_enc(q)}*)';
    final order = state == PubState.published ? 'published_at.desc' : 'updated_at.desc';
    final v = _decode(await Account.I.rest('GET', 'articles?select=$_articleCols$f$search&order=$order&limit=$limit&offset=$offset'));
    return (v as List).whereType<Map<String, dynamic>>().map(StudioArticle.fromRow).toList();
  }

  static Future<StudioArticle?> article(String id) async {
    _requireStaff();
    final v = _decode(await Account.I.rest('GET', 'articles?select=$_articleCols&id=eq.${_enc(id)}'));
    final l = (v as List).whereType<Map<String, dynamic>>().toList();
    return l.isEmpty ? null : StudioArticle.fromRow(l.first);
  }

  /// Saves [a] as a draft or publishes it ([publish]). A publish with a future
  /// [StudioArticle.publishedAt] becomes "scheduled". Returns the saved row.
  static Future<StudioArticle> save(StudioArticle a, {required bool publish, StudioArticle? original}) async {
    _requireStaff();
    if (a.title.trim().length < 3) throw StudioException('err_title');
    var slug = slugify(a.slug.isEmpty ? autoSlug(a.title) : a.slug);
    if (slug.isEmpty) slug = autoSlug(a.title);
    final summary = publish && a.summary.trim().isEmpty ? autoSummary(a.body) : a.summary;
    final wasLive = original != null && original.status == 'published' && original.publishedAt != null && !original.publishedAt!.isAfter(DateTime.now());
    final when = publish ? (a.publishedAt ?? (wasLive ? original.publishedAt : null) ?? DateTime.now()) : a.publishedAt;
    final p = a.copyWith(slug: slug, summary: summary, status: publish ? 'published' : 'draft', publishedAt: () => when).payload();
    final dynamic v;
    if (a.isNew) {
      v = _decode(
        await Account.I.rest(
          'POST',
          'articles?select=$_articleCols',
          body: {...p, 'author_id': Account.I.userId},
          headers: {'Prefer': 'return=representation'},
        ),
      );
    } else {
      v = _decode(await Account.I.rest('PATCH', 'articles?id=eq.${_enc(a.id)}&select=$_articleCols', body: p, headers: {'Prefer': 'return=representation'}));
    }
    final rows = (v as List).whereType<Map<String, dynamic>>().toList();
    if (rows.isEmpty) throw StudioException('err_forbidden');
    return StudioArticle.fromRow(rows.first);
  }

  static Future<void> deleteArticle(String id) async {
    _requireStaff();
    _decode(await Account.I.rest('DELETE', 'articles?id=eq.${_enc(id)}', headers: {'Prefer': 'return=minimal'}));
  }

  /// Links (or unlinks, when [youtubeId] is null) a YouTube video to an article.
  static Future<void> linkVideo(String articleId, String? youtubeId) async {
    _requireStaff();
    _decode(await Account.I.rest('PATCH', 'articles?id=eq.${_enc(articleId)}', body: {'youtube_id': youtubeId}, headers: {'Prefer': 'return=minimal'}));
  }

  // ---------------------------------------------------------------- media

  static const maxImageBytes = 10 * 1024 * 1024;

  /// Uploads an image to `media/uploads/` and returns its public URL.
  static Future<String> uploadImage(Uint8List bytes, String filename) async {
    _requireStaff();
    if (bytes.length > maxImageBytes) throw StudioException('err_image_big');
    final ext = (RegExp(r'\.(\w{2,5})$').firstMatch(filename.toLowerCase())?.group(1) ?? 'jpg').replaceAll('jpeg', 'jpg');
    const types = {'jpg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp', 'gif': 'image/gif'};
    final mime = types[ext];
    if (mime == null) throw StudioException('err_image_type');
    final base = slugify(filename.replaceAll(RegExp(r'\.\w+$'), ''));
    final d = DateTime.now().toUtc().add(slOffset);
    String two(int n) => n.toString().padLeft(2, '0');
    final rnd = List.generate(5, (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[Random.secure().nextInt(36)]).join();
    final path = 'uploads/${d.year}${two(d.month)}${two(d.day)}-$rnd-${base.isEmpty ? 'image' : (base.length > 40 ? base.substring(0, 40) : base)}.$ext';
    final r = await _c
        .post(
          Uri.parse('${K.sbUrl}/storage/v1/object/media/$path'),
          headers: {
            'apikey': K.sbKey,
            'Authorization': 'Bearer ${await Account.I.token()}',
            'Content-Type': mime,
            'cache-control': 'max-age=31536000',
            'x-upsert': 'false',
          },
          body: bytes,
        )
        .timeout(const Duration(seconds: 90));
    _decode(r);
    return '${K.sbUrl}/storage/v1/object/public/media/$path';
  }

  /// Removes an uploaded image (only files under `media/uploads/`).
  static Future<void> deleteImage(String publicUrl) async {
    _requireStaff();
    final prefix = '${K.sbUrl}/storage/v1/object/public/media/';
    if (!publicUrl.startsWith('${prefix}uploads/')) throw StudioException('err_server', 'not an uploaded image');
    final path = publicUrl.substring(prefix.length);
    final r = await _c.delete(
      Uri.parse('${K.sbUrl}/storage/v1/object/media/$path'),
      headers: {'apikey': K.sbKey, 'Authorization': 'Bearer ${await Account.I.token()}'},
    );
    _decode(r);
  }

  // ---------------------------------------------------- edge functions

  static Future<Map<String, dynamic>> _fn(String name, Map<String, dynamic> body, {Duration timeout = const Duration(seconds: 45)}) async {
    _requireStaff();
    Future<http.Response> go() async => _c
        .post(
          Uri.parse('${K.sbUrl}/functions/v1/$name'),
          headers: {'apikey': K.sbKey, 'Authorization': 'Bearer ${await Account.I.token()}', 'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(timeout);
    var r = await go();
    if (r.statusCode == 401) r = await go();
    Map<String, dynamic> j = {};
    try {
      j = (jsonDecode(utf8.decode(r.bodyBytes)) as Map).cast<String, dynamic>();
    } catch (_) {}
    if (r.statusCode == 401) throw AuthException('auth_err_session');
    if (r.statusCode >= 300 || j['ok'] == false) {
      final msg = '${j['error'] ?? 'HTTP ${r.statusCode}'}';
      if (msg.startsWith('NOT_CONNECTED') || msg.startsWith('RECONNECT')) throw StudioException('err_yt_connect', msg);
      if (r.statusCode == 403) throw StudioException('err_forbidden', msg);
      throw StudioException('err_server', msg);
    }
    return j;
  }

  /// Dashboard numbers: published, scheduled, drafts, videos, views, top[].
  static Future<Map<String, dynamic>> stats() => _fn('studio', {'action': 'stats'});

  /// Rebuilds the static website (needed after publishing for SEO pages).
  static Future<void> rebuild() => _fn('studio', {'action': 'rebuild'});

  static Future<Map<String, dynamic>?> buildStatus() async => (await _fn('studio', {'action': 'build_status'}))['run'] as Map<String, dynamic>?;

  /// Imports the latest channel videos into the website's video list.
  static Future<Map<String, dynamic>> importChannelVideos() => _fn('studio', {'action': 'youtube_sync'}, timeout: const Duration(seconds: 90));

  // ------------------------------------------------------------- YouTube

  static String? _ytToken;
  static DateTime _ytTokenExp = DateTime(2000);

  static Future<Map<String, dynamic>> ytStatus() => _fn('youtube', {'action': 'status'});

  static Future<Map<String, dynamic>> ytAnalytics(int days) => _fn('youtube', {'action': 'analytics', 'days': days}, timeout: const Duration(seconds: 60));

  static Future<String> _token({bool force = false}) async {
    if (!force && _ytToken != null && DateTime.now().isBefore(_ytTokenExp)) return _ytToken!;
    final j = await _fn('youtube', {'action': 'token', if (force) 'force': true});
    _ytToken = '${j['access_token']}';
    _ytTokenExp = DateTime.now().add(Duration(seconds: ((j['expires_in'] as num?)?.toInt() ?? 600) - 60));
    return _ytToken!;
  }

  static const _yt = 'https://www.googleapis.com/youtube/v3';

  static Future<Map<String, dynamic>> _g(String method, String url, {Object? body}) async {
    _requireStaff();
    Future<http.Response> go(String tok) {
      final h = {'Authorization': 'Bearer $tok', 'Accept': 'application/json', if (body != null) 'Content-Type': 'application/json'};
      final b = body == null ? null : jsonEncode(body);
      final req = http.Request(method, Uri.parse(url))..headers.addAll(h);
      if (b != null) req.body = b;
      return _c.send(req).then(http.Response.fromStream).timeout(const Duration(seconds: 30));
    }

    var r = await go(await _token());
    if (r.statusCode == 401) r = await go(await _token(force: true));
    Map<String, dynamic> j = {};
    try {
      j = (jsonDecode(utf8.decode(r.bodyBytes)) as Map).cast<String, dynamic>();
    } catch (_) {}
    if (r.statusCode >= 300) {
      final e = (j['error'] as Map?) ?? {};
      final reason = '${((e['errors'] as List?)?.firstOrNull as Map?)?['reason'] ?? ''}';
      if (reason == 'quotaExceeded' || reason == 'dailyLimitExceeded') throw StudioException('err_yt_quota');
      throw StudioException('err_server', '${e['message'] ?? 'YouTube HTTP ${r.statusCode}'}');
    }
    return j;
  }

  static ChannelInfo? _channel;

  static Future<ChannelInfo> channel({bool refresh = false}) async {
    if (_channel != null && !refresh) return _channel!;
    final j = await _g('GET', '$_yt/channels?part=snippet,statistics,contentDetails&mine=true');
    final it = ((j['items'] as List?) ?? const []).firstOrNull as Map<String, dynamic>?;
    if (it == null) throw StudioException('err_yt_connect');
    final st = (it['statistics'] as Map?) ?? {};
    int n(Object? x) => int.tryParse('${x ?? 0}') ?? 0;
    final th = ((it['snippet'] as Map?)?['thumbnails'] as Map?) ?? {};
    return _channel = ChannelInfo(
      id: '${it['id']}',
      title: '${(it['snippet'] as Map?)?['title'] ?? ''}',
      thumb: '${(th['default'] as Map?)?['url'] ?? ''}',
      uploads: '${((it['contentDetails'] as Map?)?['relatedPlaylists'] as Map?)?['uploads'] ?? ''}',
      subscribers: n(st['subscriberCount']),
      views: n(st['viewCount']),
      videos: n(st['videoCount']),
    );
  }

  /// Newest uploads (including private / scheduled ones). Costs ~3 quota units.
  static Future<(List<YtVideo>, String?)> channelVideos({String? pageToken}) async {
    final ch = await channel();
    final pl = await _g(
      'GET',
      '$_yt/playlistItems?part=contentDetails&maxResults=25&playlistId=${_enc(ch.uploads)}${pageToken == null ? '' : '&pageToken=${_enc(pageToken)}'}',
    );
    final ids = ((pl['items'] as List?) ?? const [])
        .map((e) => '${((e as Map)['contentDetails'] as Map?)?['videoId'] ?? ''}')
        .where((s) => s.isNotEmpty)
        .toList();
    if (ids.isEmpty) return (<YtVideo>[], null);
    final v = await _g('GET', '$_yt/videos?part=snippet,status,statistics,contentDetails&id=${ids.join(',')}');
    final byId = {for (final it in ((v['items'] as List?) ?? const []).whereType<Map<String, dynamic>>()) '${it['id']}': YtVideo.fromApi(it)};
    return ([for (final id in ids) ?byId[id]], pl['nextPageToken'] as String?);
  }

  static Future<Map<String, dynamic>> _rawVideo(String id, String parts) async {
    final j = await _g('GET', '$_yt/videos?part=$parts&id=${_enc(id)}');
    final it = ((j['items'] as List?) ?? const []).firstOrNull as Map<String, dynamic>?;
    if (it == null) throw StudioException('err_server', 'Video not found on the channel');
    return it;
  }

  /// Edits title / description / tags (50 quota units). Read-only snippet fields are stripped.
  static Future<void> updateVideoDetails(String id, {required String title, required String description, required List<String> tags}) async {
    final v = await _rawVideo(id, 'snippet');
    final sn = Map<String, dynamic>.from(v['snippet'] as Map);
    for (final k in ['thumbnails', 'localized', 'channelTitle', 'publishedAt', 'channelId', 'liveBroadcastContent']) {
      sn.remove(k);
    }
    sn['title'] = title.trim().length > 100 ? title.trim().substring(0, 100) : title.trim();
    sn['description'] = description.length > 5000 ? description.substring(0, 5000) : description;
    sn['tags'] = tags.map((t) => t.trim()).where((t) => t.isNotEmpty).take(60).toList();
    await _g('PUT', '$_yt/videos?part=snippet', body: {'id': id, 'snippet': sn});
    await _log('app:update', id, {'title': sn['title']});
  }

  /// Public / unlisted / private, or private + [publishAt] = scheduled publish (50 units).
  /// Every other status field (made-for-kids, synthetic media, licence…) is preserved.
  static Future<void> setPrivacy(String id, String privacy, {DateTime? publishAt}) async {
    if (!const ['public', 'unlisted', 'private'].contains(privacy)) throw StudioException('err_server', 'bad privacy');
    if (publishAt != null && privacy != 'private') throw StudioException('err_server', 'publishAt needs private');
    final v = await _rawVideo(id, 'status');
    final s = Map<String, dynamic>.from(v['status'] as Map);
    final status = <String, dynamic>{
      'privacyStatus': privacy,
      'embeddable': s['embeddable'] ?? true,
      'license': s['license'] ?? 'youtube',
      'publicStatsViewable': s['publicStatsViewable'] ?? true,
      'selfDeclaredMadeForKids': s['madeForKids'] ?? false,
      if (s['containsSyntheticMedia'] != null) 'containsSyntheticMedia': s['containsSyntheticMedia'],
      if (publishAt != null) 'publishAt': publishAt.toUtc().toIso8601String(),
    };
    await _g('PUT', '$_yt/videos?part=status', body: {'id': id, 'status': status});
    await _log('app:privacy', id, {'privacy': privacy, if (publishAt != null) 'publishAt': publishAt.toUtc().toIso8601String()});
  }

  /// Custom thumbnail (JPEG/PNG ≤ 2 MB, 50 quota units).
  static Future<void> setThumbnail(String id, Uint8List bytes, String filename) async {
    _requireStaff();
    if (bytes.length > 2 * 1024 * 1024) throw StudioException('err_thumb_big');
    final mime = filename.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
    Future<http.Response> go(String tok) {
      final uri = Uri.parse('https://www.googleapis.com/upload/youtube/v3/thumbnails/set?videoId=${_enc(id)}&uploadType=media');
      final h = {'Authorization': 'Bearer $tok', 'Content-Type': mime};
      return _c.post(uri, headers: h, body: bytes).timeout(const Duration(seconds: 90));
    }

    var r = await go(await _token());
    if (r.statusCode == 401) r = await go(await _token(force: true));
    if (r.statusCode >= 300) {
      var msg = 'YouTube HTTP ${r.statusCode}';
      try {
        msg = '${((jsonDecode(r.body) as Map)['error'] as Map)['message']}';
      } catch (_) {}
      throw StudioException('err_server', msg);
    }
    await _log('app:thumbnail', id, {'bytes': bytes.length});
  }

  /// Google consent URL (admin only) — opened in the browser; the callback lands in the web Studio.
  static Future<String> ytConnectUrl() async => '${(await _fn('youtube', {'action': 'connect_url'}))['url']}';

  static Future<void> ytDisconnect() async {
    await _fn('youtube', {'action': 'disconnect'});
    _ytToken = null;
    _channel = null;
  }

  static Future<void> _log(String action, String? videoId, Map<String, dynamic> details) async {
    try {
      await _fn('youtube', {
        'action': 'log',
        'entry': {'action': action, 'video_id': videoId, 'ok': true, 'details': details},
      });
    } catch (_) {}
  }

  // ---------------------------------------------------- automation rules

  static Future<List<Map<String, dynamic>>> rules() async {
    _requireStaff();
    final v = _decode(
      await Account.I.rest(
        'GET',
        'yt_rules?select=id,name,video_id,video_title,action,patch,run_at,repeat_minutes,enabled,runs,last_run_at,last_status,last_error&order=run_at.asc&limit=100',
      ),
    );
    return (v as List).whereType<Map<String, dynamic>>().toList();
  }

  static const ruleActions = ['publish', 'privacy', 'update'];

  static Future<void> createRule({
    required String name,
    required YtVideo video,
    required String action,
    required Map<String, dynamic> patch,
    required DateTime runAt,
    int? repeatMinutes,
    bool enabled = true,
  }) async {
    _requireStaff();
    if (!ruleActions.contains(action)) throw StudioException('err_server', 'bad action');
    _decode(
      await Account.I.rest(
        'POST',
        'yt_rules',
        body: {
          'name': name.trim().isEmpty ? '${action[0].toUpperCase()}${action.substring(1)} · ${video.title}' : name.trim(),
          'video_id': video.id,
          'video_title': video.title,
          'action': action,
          'patch': patch,
          'run_at': runAt.toUtc().toIso8601String(),
          'repeat_minutes': repeatMinutes,
          'enabled': enabled,
          'created_by': Account.I.userId,
        },
        headers: {'Prefer': 'return=minimal'},
      ),
    );
  }

  static Future<void> setRuleEnabled(String id, bool enabled) async {
    _requireStaff();
    _decode(await Account.I.rest('PATCH', 'yt_rules?id=eq.${_enc(id)}', body: {'enabled': enabled}, headers: {'Prefer': 'return=minimal'}));
  }

  static Future<void> deleteRule(String id) async {
    _requireStaff();
    _decode(await Account.I.rest('DELETE', 'yt_rules?id=eq.${_enc(id)}', headers: {'Prefer': 'return=minimal'}));
  }

  static Future<Map<String, dynamic>> runRule(String id) => _fn('youtube', {'action': 'run_rules', 'id': id}, timeout: const Duration(seconds: 90));

  static Future<List<Map<String, dynamic>>> activity({int limit = 50}) async {
    _requireStaff();
    final v = _decode(await Account.I.rest('GET', 'yt_activity?select=id,at,actor,action,video_id,ok,details&order=at.desc&limit=$limit'));
    return (v as List).whereType<Map<String, dynamic>>().toList();
  }

  // ---------------------------------------------------------- media library

  /// Uploaded images, newest first: [{name, url, size, created_at}].
  static Future<List<Map<String, dynamic>>> media({int offset = 0, int limit = 60}) async {
    _requireStaff();
    final r = await _c
        .post(
          Uri.parse('${K.sbUrl}/storage/v1/object/list/media'),
          headers: {'apikey': K.sbKey, 'Authorization': 'Bearer ${await Account.I.token()}', 'Content-Type': 'application/json'},
          body: jsonEncode({
            'prefix': 'uploads/',
            'limit': limit,
            'offset': offset,
            'sortBy': {'column': 'created_at', 'order': 'desc'},
          }),
        )
        .timeout(const Duration(seconds: 20));
    final v = _decode(r);
    return [
      for (final o in (v as List).whereType<Map<String, dynamic>>())
        if (o['id'] != null && '${o['name']}'.contains('.'))
          {
            'name': '${o['name']}',
            'url': '${K.sbUrl}/storage/v1/object/public/media/uploads/${o['name']}',
            'size': ((o['metadata'] as Map?)?['size'] as num?)?.toInt() ?? 0,
            'created_at': '${o['created_at'] ?? ''}',
          },
    ];
  }

  // ---------------------------------------------------- website videos

  static Future<List<Map<String, dynamic>>> siteVideos() async {
    _requireStaff();
    final v = _decode(
      await Account.I.rest('GET', 'videos?select=id,youtube_id,title,thumbnail,lang,visible,featured,published_at,source&order=published_at.desc&limit=100'),
    );
    return (v as List).whereType<Map<String, dynamic>>().toList();
  }

  static Future<void> setSiteVideo(String id, {bool? visible, bool? featured}) async {
    _requireStaff();
    _decode(
      await Account.I.rest('PATCH', 'videos?id=eq.${_enc(id)}', body: {'visible': ?visible, 'featured': ?featured}, headers: {'Prefer': 'return=minimal'}),
    );
  }

  /// Articles that could use a video (newest published first) — for the link picker.
  static Future<List<StudioArticle>> linkCandidates({String query = ''}) => articles(state: PubState.published, query: query, limit: 40);
}
