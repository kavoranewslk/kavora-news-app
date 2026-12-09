/// Kavora account: Supabase email/password sign-in, cloud bookmark sync and
/// the server-verified admin flag.
///
/// Security model: the app never decides who is an admin. After sign-in it asks
/// the database (`rpc/app_me`), which only reports `is_admin` for the owner
/// account, and every admin action is re-checked by Postgres RLS / RPC guards.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'captcha.dart';
import 'config.dart';
import 'models.dart';
import 'secure_store.dart';
import 'state.dart';

class AuthException implements Exception {
  /// An i18n key (see `i18n.dart`, prefix `auth_err_`).
  final String key;

  /// The raw server error code, when there is one.
  final String detail;
  AuthException(this.key, {this.detail = ''});
  @override
  String toString() => key;
}

class Account extends ChangeNotifier {
  Account._();
  static final Account I = Account._();

  /// Shared HTTP client (Account + Studio). Tests swap in a `MockClient`.
  static http.Client httpClient = http.Client();
  static http.Client get _c => httpClient;
  static const _kSession = 'auth.session';
  static const _kPending = 'auth.bmPending';
  static const _kSynced = 'auth.bmSyncedAt';
  static const _kSettingsAt = 'auth.settingsSyncedAt';

  String? _access, _refresh;
  int _expiresAt = 0; // epoch seconds
  String userId = '', email = '', role = 'reader';
  bool isAdmin = false;
  bool syncing = false;
  DateTime? syncedAt;
  Future<String>? _refreshing;

  bool get signedIn => _refresh != null && userId.isNotEmpty;

  /// What a long-running auth action is doing right now (`verifying` while the
  /// anti-bot puzzle is solved, `working` while talking to the server).
  final ValueNotifier<String?> stage = ValueNotifier(null);

  /// Initials for the avatar.
  String get initials {
    final n = email.split('@').first.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    return n.isEmpty ? '?' : n.substring(0, n.length >= 2 ? 2 : 1).toUpperCase();
  }

  // --------------------------------------------------------------- lifecycle

  Future<void> init() async {
    final p = AppState.I.prefs;
    var raw = await SecureStore.read(_kSession);
    final legacy = p.getString(_kSession);
    if (legacy != null) {
      // v2.1 kept the session in plain preferences — move it into the keystore.
      raw ??= legacy;
      await SecureStore.write(_kSession, legacy);
      await p.remove(_kSession);
    }
    final ts = p.getInt(_kSynced);
    if (ts != null) syncedAt = DateTime.fromMillisecondsSinceEpoch(ts);
    AppState.I.onSaveChanged = _onLocalSaveChanged;
    AppState.I.onPrefsChanged = _onLocalPrefsChanged;
    AppState.I.onHistoryChanged = _onLocalPrefsChanged;
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _access = j['access'] as String?;
      _refresh = j['refresh'] as String?;
      _expiresAt = (j['exp'] as num?)?.toInt() ?? 0;
      userId = '${j['id'] ?? ''}';
      email = '${j['email'] ?? ''}';
      role = '${j['role'] ?? 'reader'}';
      // Cached admin flag only decides what to *show* while offline; the server re-checks every action.
      isAdmin = j['admin'] == true;
    } catch (_) {
      await SecureStore.delete(_kSession);
      return;
    }
    // Re-verify the account and sync in the background.
    unawaited(_afterLaunch());
  }

  Future<void> _afterLaunch() async {
    try {
      await _loadMe();
      await syncBookmarks();
      await syncSettings();
    } on AuthException catch (e) {
      if (e.key == 'auth_err_session') await _clear();
    } catch (_) {
      /* offline — try again next launch */
    }
  }

  // ------------------------------------------------------------------- auth

  Map<String, String> get _baseHeaders => {'apikey': K.sbKey, 'Content-Type': 'application/json', 'Accept': 'application/json'};

  Future<Map<String, dynamic>> _authCall(String path, Map<String, dynamic> body) async {
    http.Response r;
    try {
      r = await _c
          .post(Uri.parse('${K.sbUrl}/auth/v1/$path'), headers: {..._baseHeaders, 'Authorization': 'Bearer ${K.sbKey}'}, body: jsonEncode(body))
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw AuthException('auth_err_network');
    }
    Map<String, dynamic> j = {};
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {}
    if (r.statusCode >= 200 && r.statusCode < 300) return j;
    final code = '${j['error_code'] ?? j['code'] ?? j['error'] ?? ''}';
    final msg = '${j['msg'] ?? j['message'] ?? j['error_description'] ?? ''}'.toLowerCase();
    if (r.statusCode == 429 || code.contains('rate_limit')) throw AuthException('auth_err_rate');
    if (code == 'invalid_credentials' || code == 'invalid_grant' || msg.contains('invalid login')) {
      throw AuthException(path.contains('refresh') ? 'auth_err_session' : 'auth_err_credentials');
    }
    if (code == 'refresh_token_not_found' || code == 'refresh_token_already_used' || code == 'session_not_found') {
      throw AuthException('auth_err_session');
    }
    if (code == 'user_already_exists' || code == 'email_exists' || msg.contains('already registered')) throw AuthException('auth_err_exists');
    if (code == 'weak_password' || msg.contains('password should')) throw AuthException('auth_err_weak');
    if (code == 'email_address_invalid' || msg.contains('invalid format') || msg.contains('email address')) throw AuthException('auth_err_email');
    if (code == 'signup_disabled') throw AuthException('auth_err_signup_off');
    if (code == 'email_not_confirmed') throw AuthException('auth_err_unconfirmed');
    throw AuthException('auth_err_generic');
  }

  static bool validEmail(String e) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(e.trim());

  Future<void> signIn(String mail, String password) async {
    final j = await _authCall('token?grant_type=password', {'email': mail.trim().toLowerCase(), 'password': password});
    await _takeSession(j);
    await _afterSignIn();
  }

  /// Creates an account through Kavora's own `account` service (public GoTrue
  /// sign-up is closed). The app first solves the anti-bot puzzle.
  Future<void> signUp(String mail, String password) async {
    final j = await _withCaptcha(
      (captcha) =>
          _fn({'action': 'signup', 'email': mail.trim().toLowerCase(), 'password': password, 'captcha': captcha, 'website': '', 'lang': AppState.I.lang}),
    );
    final session = j['session'];
    if (session is! Map<String, dynamic> || session['access_token'] == null) throw AuthException('auth_err_generic');
    await _takeSession(session);
    await _afterSignIn();
  }

  Future<void> _afterSignIn() async {
    try {
      await _loadMe();
    } catch (_) {}
    unawaited(syncBookmarks(firstSync: true).then((_) => syncSettings(firstSync: true)).catchError((_) {}));
  }

  // ------------------------------------------------- account service (own)

  /// Test hook: overrides the HTTP call to the account service.
  @visibleForTesting
  static Future<(int, Map<String, dynamic>)> Function(Map<String, dynamic> body, String? bearer)? fnOverride;

  static const _fnErrors = {
    'captcha_required': 'auth_err_captcha',
    'captcha_invalid': 'auth_err_captcha',
    'captcha_expired': 'auth_err_captcha',
    'captcha_used': 'auth_err_captcha',
    'rate_limited': 'auth_err_rate',
    'email_invalid': 'auth_err_email',
    'weak_password': 'auth_err_weak',
    'user_already_exists': 'auth_err_exists',
    'email_unavailable': 'auth_err_reset_off',
    'email_failed': 'auth_err_reset_off',
    'code_invalid': 'auth_err_code',
    'owner_protected': 'auth_err_protected',
    'staff_protected': 'auth_err_protected',
    'not_signed_in': 'auth_err_session',
    'confirm_required': 'auth_err_generic',
  };

  Future<Map<String, dynamic>> _fn(Map<String, dynamic> body, {String? bearer}) async {
    int status;
    Map<String, dynamic> j = {};
    try {
      final o = fnOverride;
      if (o != null) {
        (status, j) = await o(body, bearer);
      } else {
        final r = await _c
            .post(
              Uri.parse('${K.sbUrl}/functions/v1/account'),
              headers: {..._baseHeaders, 'Authorization': 'Bearer ${bearer ?? K.sbKey}'},
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 30));
        status = r.statusCode;
        try {
          j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
        } catch (_) {}
      }
    } on AuthException {
      rethrow;
    } catch (_) {
      throw AuthException('auth_err_network');
    }
    if (status >= 200 && status < 300 && j['ok'] == true) return j;
    final err = '${j['error'] ?? ''}';
    if (status == 429) throw AuthException('auth_err_rate');
    throw AuthException(_fnErrors[err] ?? 'auth_err_generic', detail: err);
  }

  /// Fetches a puzzle, solves it in an isolate and runs [call]. A stale or
  /// already-used puzzle is retried once with a fresh one.
  Future<Map<String, dynamic>> _withCaptcha(Future<Map<String, dynamic>> Function(Map<String, dynamic> captcha) call) async {
    for (var attempt = 0; ; attempt++) {
      try {
        stage.value = 'verifying';
        final c = PowChallenge.fromJson(await _fn({'action': 'challenge'}));
        final String nonce;
        try {
          nonce = await solvePow(c);
        } on StateError {
          throw AuthException('auth_err_captcha');
        }
        stage.value = 'working';
        return await call(c.solved(nonce));
      } on AuthException catch (e) {
        final retry = attempt == 0 && (e.detail == 'captcha_expired' || e.detail == 'captcha_used');
        if (!retry) rethrow;
      } finally {
        stage.value = null;
      }
    }
  }

  /// Permanently deletes the signed-in account and its cloud data (bookmarks,
  /// synced settings and history). Local bookmarks on this device are kept.
  Future<void> deleteAccount() async {
    if (!signedIn) throw AuthException('auth_err_session');
    stage.value = 'working';
    try {
      await _fn({'action': 'delete', 'confirm': 'DELETE'}, bearer: await token());
    } finally {
      stage.value = null;
    }
    await _clear();
  }

  /// Emails an 8-digit reset code (the reply is the same whether or not the account exists).
  Future<void> requestPasswordReset(String mail) async {
    await _withCaptcha((captcha) => _fn({'action': 'reset_request', 'email': mail.trim().toLowerCase(), 'captcha': captcha, 'lang': AppState.I.lang}));
  }

  /// Sets a new password with the emailed code and signs in.
  Future<void> confirmPasswordReset(String mail, String code, String password) async {
    stage.value = 'working';
    final Map<String, dynamic> j;
    try {
      j = await _fn({'action': 'reset_confirm', 'email': mail.trim().toLowerCase(), 'code': code.replaceAll(RegExp(r'\s'), ''), 'password': password});
    } finally {
      stage.value = null;
    }
    final session = j['session'];
    if (session is Map<String, dynamic> && session['access_token'] != null) {
      await _takeSession(session);
      await _afterSignIn();
    }
  }

  Future<void> signOut() async {
    final tok = _access;
    await _clear();
    if (tok != null) {
      try {
        await _c
            .post(Uri.parse('${K.sbUrl}/auth/v1/logout?scope=local'), headers: {..._baseHeaders, 'Authorization': 'Bearer $tok'})
            .timeout(const Duration(seconds: 8));
      } catch (_) {}
    }
  }

  Future<void> _clear() async {
    _access = _refresh = null;
    _expiresAt = 0;
    userId = email = '';
    role = 'reader';
    isAdmin = false;
    syncedAt = null;
    final p = AppState.I.prefs;
    await SecureStore.delete(_kSession);
    await p.remove(_kPending);
    await p.remove(_kSynced);
    await p.remove(_kSettingsAt);
    notifyListeners();
  }

  Future<void> _takeSession(Map<String, dynamic> j) async {
    _access = j['access_token'] as String?;
    _refresh = j['refresh_token'] as String?;
    final exp = (j['expires_at'] as num?)?.toInt();
    _expiresAt = exp ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000 + ((j['expires_in'] as num?)?.toInt() ?? 3600));
    final u = j['user'];
    if (u is Map) {
      userId = '${u['id'] ?? userId}';
      email = '${u['email'] ?? email}';
    }
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() => SecureStore.write(
    _kSession,
    jsonEncode({'access': _access, 'refresh': _refresh, 'exp': _expiresAt, 'id': userId, 'email': email, 'role': role, 'admin': isAdmin}),
  );

  /// Puts a fake staff session in memory (tests only — nothing is persisted).
  @visibleForTesting
  void debugSession({required String userId, required String email, String role = 'admin', bool admin = true}) {
    _access = 'test-access';
    _refresh = 'test-refresh';
    _expiresAt = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    this.userId = userId;
    this.email = email;
    this.role = role;
    isAdmin = admin;
    notifyListeners();
  }

  /// A valid access token (refreshes it when it is about to expire).
  Future<String> token() async {
    if (_refresh == null) throw AuthException('auth_err_session');
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (_access != null && _expiresAt - now > 60) return _access!;
    return _refreshing ??= _doRefresh().whenComplete(() {
      _refreshing = null;
    });
  }

  Future<String> _doRefresh() async {
    final j = await _authCall('token?grant_type=refresh_token', {'refresh_token': _refresh});
    await _takeSession(j);
    return _access!;
  }

  /// Authenticated request to PostgREST. Retries once after a token refresh on 401.
  Future<http.Response> rest(String method, String path, {Object? body, Map<String, String>? headers}) async {
    Future<http.Response> go(String tok) {
      final req = http.Request(method, Uri.parse('${K.sbUrl}/rest/v1/$path'))..headers.addAll({..._baseHeaders, 'Authorization': 'Bearer $tok', ...?headers});
      if (body != null) req.body = jsonEncode(body);
      return _c.send(req).then(http.Response.fromStream).timeout(const Duration(seconds: 20));
    }

    var r = await go(await token());
    if (r.statusCode == 401) {
      _expiresAt = 0;
      r = await go(await token());
    }
    return r;
  }

  dynamic _json(http.Response r) {
    if (r.statusCode == 401) throw AuthException('auth_err_session');
    if (r.statusCode == 403) throw AuthException('auth_err_forbidden');
    if (r.statusCode >= 300) throw ApiException('HTTP ${r.statusCode}');
    if (r.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  /// Asks the server who we are. `is_admin` is decided by the database only.
  Future<void> _loadMe() async {
    final j = _json(await rest('POST', 'rpc/app_me', body: const {}));
    if (j is! Map) throw AuthException('auth_err_session');
    userId = '${j['id'] ?? userId}';
    email = '${j['email'] ?? email}';
    role = '${j['role'] ?? 'reader'}';
    isAdmin = j['is_admin'] == true && email.toLowerCase() == K.email;
    await _persist();
    notifyListeners();
  }

  // ------------------------------------------------------- cloud bookmarks

  List<Map<String, dynamic>> _pending() {
    try {
      final raw = AppState.I.prefs.getString(_kPending);
      if (raw == null) return [];
      return (jsonDecode(raw) as List).whereType<Map<String, dynamic>>().toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _setPending(List<Map<String, dynamic>> ops) async {
    final p = AppState.I.prefs;
    if (ops.isEmpty) {
      await p.remove(_kPending);
    } else {
      await p.setString(_kPending, jsonEncode(ops));
    }
  }

  Map<String, dynamic> _row(Article a) => {
    'user_id': userId,
    'slug': a.slug,
    'title': a.title.length > 400 ? a.title.substring(0, 400) : a.title,
    'category': a.category,
    'image_url': a.image.length > 1000 ? '' : a.image,
    'lang': a.lang,
  };

  void _onLocalSaveChanged(Article a, bool saved) {
    if (!signedIn) return;
    unawaited(_push(saved ? {'op': 'add', 'slug': a.slug, 'row': _row(a)} : {'op': 'del', 'slug': a.slug}));
  }

  Future<void> _push(Map<String, dynamic> op) async {
    // Collapse with any queued op for the same story, then try to flush.
    final ops = _pending()..removeWhere((o) => o['slug'] == op['slug']);
    ops.add(op);
    await _setPending(ops);
    try {
      await _flush();
    } catch (_) {
      /* stays queued; retried on next sync */
    }
  }

  Future<void> _flush() async {
    final ops = _pending();
    if (ops.isEmpty) return;
    final adds = ops.where((o) => o['op'] == 'add').map((o) => Map<String, dynamic>.from(o['row'] as Map)..['user_id'] = userId).toList();
    final dels = ops.where((o) => o['op'] == 'del').map((o) => '${o['slug']}').where(_safeSlug).toList();
    if (adds.isNotEmpty) {
      _json(await rest('POST', 'bookmarks?on_conflict=user_id,slug', body: adds, headers: {'Prefer': 'resolution=merge-duplicates,return=minimal'}));
    }
    if (dels.isNotEmpty) {
      _json(await rest('DELETE', 'bookmarks?slug=in.(${dels.join(',')})', headers: {'Prefer': 'return=minimal'}));
    }
    await _setPending([]);
  }

  static bool _safeSlug(String s) => RegExp(r'^[A-Za-z0-9._~-]{1,200}$').hasMatch(s);

  /// Two-way merge: queued local changes go up first, then cloud bookmarks that
  /// this device doesn't have yet come down (with full text for offline reading).
  /// On the very first sync every local bookmark is uploaded too.
  Future<int> syncBookmarks({bool firstSync = false}) async {
    if (!signedIn || syncing) return 0;
    syncing = true;
    notifyListeners();
    var added = 0;
    try {
      await _flush();
      final s = AppState.I;
      final rows = _json(await rest('GET', 'bookmarks?select=slug,title,category,image_url,lang,created_at&order=created_at.desc&limit=1000'));
      final cloud = (rows as List).whereType<Map<String, dynamic>>().toList();
      final cloudSlugs = cloud.map((r) => '${r['slug']}').toSet();

      if (firstSync || syncedAt == null) {
        final up = s.saved.where((a) => !cloudSlugs.contains(a.slug)).map(_row).toList();
        if (up.isNotEmpty) {
          _json(await rest('POST', 'bookmarks?on_conflict=user_id,slug', body: up, headers: {'Prefer': 'resolution=merge-duplicates,return=minimal'}));
        }
      }

      final local = s.saved.map((a) => a.slug).toSet();
      final missing = cloud.where((r) => !local.contains('${r['slug']}') && _safeSlug('${r['slug']}')).toList();
      if (missing.isNotEmpty) {
        final full = <String, Article>{};
        for (var i = 0; i < missing.length; i += 40) {
          final chunk = missing.skip(i).take(40).map((r) => '${r['slug']}').join(',');
          try {
            final v = await Api.rest('articles', {
              'select': 'slug,title,summary,lang,category,image_url,image_caption,youtube_id,author_name,featured,breaking,published_at,views,body',
              'slug': 'in.($chunk)',
            });
            for (final a in Api.parseArticles(v)) {
              full[a.slug] = a;
            }
          } catch (_) {}
        }
        final list = [
          for (final r in missing)
            full['${r['slug']}'] ??
                Article.fromRow({
                  'slug': r['slug'],
                  'title': r['title'],
                  'category': r['category'],
                  'image_url': r['image_url'],
                  'lang': r['lang'],
                  'published_at': r['created_at'],
                }),
        ];
        added = list.length;
        await s.mergeSaved(list);
      }
      syncedAt = DateTime.now();
      await AppState.I.prefs.setInt(_kSynced, syncedAt!.millisecondsSinceEpoch);
    } on AuthException catch (e) {
      if (e.key == 'auth_err_session') await _clear();
      rethrow;
    } finally {
      syncing = false;
      notifyListeners();
    }
    return added;
  }

  // ------------------------------------------- settings & history sync

  Timer? _prefsDebounce;
  bool _applyingRemote = false;

  void _onLocalPrefsChanged() {
    if (!signedIn || _applyingRemote) return;
    _prefsDebounce?.cancel();
    _prefsDebounce = Timer(const Duration(seconds: 4), () => unawaited(syncSettings(pushOnly: true).catchError((_) {})));
  }

  /// Keeps settings and reading history the same on every device of this account.
  ///
  /// The newest side wins for settings (compared by change time); history is a
  /// union of both sides. The alerts on/off switch is per device and not synced.
  Future<void> syncSettings({bool firstSync = false, bool pushOnly = false}) async {
    if (!signedIn) return;
    final s = AppState.I;
    final p = s.prefs;
    final localAt = s.prefsChangedAt;
    if (!pushOnly) {
      final rows = _json(await rest('GET', 'user_settings?select=settings,history,updated_at&limit=1'));
      final row = rows is List && rows.isNotEmpty ? rows.first as Map<String, dynamic> : null;
      if (row != null) {
        final remoteAt = DateTime.tryParse('${row['updated_at']}')?.millisecondsSinceEpoch ?? 0;
        final remoteSettings = row['settings'];
        _applyingRemote = true;
        try {
          if (remoteSettings is Map && remoteSettings.isNotEmpty && (remoteAt > localAt || (firstSync && localAt == 0))) {
            s.applySyncedSettings(Map<String, dynamic>.from(remoteSettings), at: remoteAt);
          }
          final h = row['history'];
          if (h is List) await s.mergeHistory(h.whereType<Map<String, dynamic>>().map(Article.fromRow).toList());
        } finally {
          _applyingRemote = false;
        }
        if (remoteAt >= s.prefsChangedAt && !firstSync) {
          await p.setInt(_kSettingsAt, DateTime.now().millisecondsSinceEpoch);
          return;
        }
      }
    }
    final history = [
      for (final a in s.history.take(60))
        {
          'slug': a.slug,
          'title': a.title,
          'category': a.category,
          'image_url': a.image.length > 500 ? '' : a.image,
          'lang': a.lang,
          'published_at': a.published.toIso8601String(),
        },
    ];
    _json(
      await rest(
        'POST',
        'user_settings?on_conflict=user_id',
        body: {
          'user_id': userId,
          'settings': s.syncedSettings(),
          'history': history,
          // The row's time is the time of the last *settings* change, so a device that never
          // touched its settings can't overwrite another device's choices with defaults.
          'updated_at': DateTime.fromMillisecondsSinceEpoch(s.prefsChangedAt, isUtc: true).toIso8601String(),
        },
        headers: {'Prefer': 'resolution=merge-duplicates,return=minimal'},
      ),
    );
    await p.setInt(_kSettingsAt, DateTime.now().millisecondsSinceEpoch);
  }

  // ------------------------------------------------------------ admin only

  void _requireAdmin() {
    if (!signedIn || !isAdmin) throw AuthException('auth_err_forbidden');
  }

  Future<Map<String, dynamic>> adminStats() async {
    _requireAdmin();
    final j = _json(await rest('POST', 'rpc/app_admin_stats', body: const {}));
    return Map<String, dynamic>.from(j as Map);
  }

  Future<List<Map<String, dynamic>>> pendingComments() async {
    _requireAdmin();
    final v = _json(await rest('GET', 'comments?select=id,article_slug,name,body,created_at&status=eq.pending&order=created_at.desc&limit=100'));
    return (v as List).whereType<Map<String, dynamic>>().toList();
  }

  Future<void> moderateComment(String id, {required bool approve}) async {
    _requireAdmin();
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) throw ApiException('bad id');
    if (approve) {
      _json(await rest('PATCH', 'comments?id=eq.$id', body: {'status': 'approved'}, headers: {'Prefer': 'return=minimal'}));
    } else {
      _json(await rest('DELETE', 'comments?id=eq.$id', headers: {'Prefer': 'return=minimal'}));
    }
  }

  /// Sends a push alert to every app with alerts on (server checks staff rights).
  Future<void> sendAlert({
    required String title,
    String body = '',
    String url = '/',
    String? lang,
    bool breaking = true,
    String? articleSlug,
    String? image,
  }) async {
    _requireAdmin();
    _json(
      await rest(
        'POST',
        'app_notifications',
        body: {
          'title': title.trim(),
          'body': body.trim(),
          'url': url.isEmpty ? '/' : url,
          'lang': lang,
          'kind': breaking ? 'breaking' : 'manual',
          'article_slug': articleSlug,
          if (image != null && image.isNotEmpty) 'image': image,
        },
        headers: {'Prefer': 'return=minimal'},
      ),
    );
  }

  /// App crash reports (newest first).
  Future<List<Map<String, dynamic>>> appErrors({bool includeResolved = false}) async {
    _requireAdmin();
    final v = _json(
      await rest(
        'GET',
        'app_errors?select=fingerprint,kind,message,stack,platform,version,count,devices,resolved,first_seen,last_seen&order=last_seen.desc&limit=100${includeResolved ? '' : '&resolved=eq.false'}',
      ),
    );
    return (v as List).whereType<Map<String, dynamic>>().toList();
  }

  Future<void> resolveError(String fingerprint, {bool delete = false}) async {
    _requireAdmin();
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(fingerprint)) throw ApiException('bad id');
    if (delete) {
      _json(await rest('DELETE', 'app_errors?fingerprint=eq.$fingerprint', headers: {'Prefer': 'return=minimal'}));
    } else {
      _json(await rest('PATCH', 'app_errors?fingerprint=eq.$fingerprint', body: {'resolved': true}, headers: {'Prefer': 'return=minimal'}));
    }
  }

  /// Alerts waiting to go out (released by the server every minute).
  Future<List<Map<String, dynamic>>> scheduledAlerts() async {
    _requireAdmin();
    final v = _json(await rest('GET', 'scheduled_alerts?select=id,send_at,title,body,lang,kind,url&sent_id=is.null&order=send_at.asc&limit=50'));
    return (v as List).whereType<Map<String, dynamic>>().toList();
  }

  Future<void> scheduleAlert({
    required DateTime sendAt,
    required String title,
    String body = '',
    String url = '/',
    String? lang,
    bool breaking = true,
    String? articleSlug,
    String? image,
  }) async {
    _requireAdmin();
    _json(
      await rest(
        'POST',
        'scheduled_alerts',
        body: {
          'send_at': sendAt.toUtc().toIso8601String(),
          'title': title.trim(),
          'body': body.trim(),
          'url': url.isEmpty ? '/' : url,
          'lang': lang,
          'kind': breaking ? 'breaking' : 'manual',
          'article_slug': articleSlug,
          if (image != null && image.isNotEmpty) 'image': image,
        },
        headers: {'Prefer': 'return=minimal'},
      ),
    );
  }

  Future<void> cancelScheduled(int id) async {
    _requireAdmin();
    _json(await rest('DELETE', 'scheduled_alerts?id=eq.$id&sent_id=is.null', headers: {'Prefer': 'return=minimal'}));
  }

  /// Recent alerts with how many people opened them.
  Future<List<Map<String, dynamic>>> recentAlertStats() async {
    _requireAdmin();
    final v = _json(await rest('GET', 'app_notifications?select=id,title,kind,lang,category,opens,created_at&order=id.desc&limit=20'));
    return (v as List).whereType<Map<String, dynamic>>().toList();
  }
}
