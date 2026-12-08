// Live end-to-end check of v2.1/v2.2 account / admin / bookmark / CAPTCHA logic against Supabase.
// Run: ADMIN_PW=... SB_SERVICE=... flutter test verify/e2e_test.dart
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kavora_news/src/account.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:kavora_news/src/api.dart';
import 'package:kavora_news/src/config.dart';
import 'package:kavora_news/src/crash.dart';
import 'package:kavora_news/src/secure_store.dart';
import 'package:kavora_news/src/models.dart';
import 'package:kavora_news/src/state.dart';
import 'package:kavora_news/src/storage.dart';

import 'harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final testEmail = 'kavora.verify.${Random().nextInt(1 << 30)}@example.com';
  const testPw = 'Verify-pass-2026';
  late List<Article> feed;

  // The owner account is used by some tests: snapshot its cloud data so the run
  // can't leave test bookmarks / settings behind on the real account.
  late List<dynamic> ownerBookmarks, ownerSettings;
  final ownerFilter = 'user_id=eq.e448e1ec-1acd-41ff-a0e1-d7364eb19b3a';

  setUpAll(() async {
    await bootApp(); // (also enables real network)
    ownerBookmarks = await serviceGet('bookmarks?select=*&$ownerFilter');
    ownerSettings = await serviceGet('user_settings?select=*&$ownerFilter');
    feed = (await Api.feed('all', limit: 6)).$1;
    expect(feed.length, greaterThanOrEqualTo(4), reason: 'need live articles');
  });

  tearDownAll(() async {
    await Account.I.signOut();
    await deleteUserByEmail(testEmail);
    await restoreRows('bookmarks', ownerFilter, ownerBookmarks, conflict: 'user_id,slug');
    await restoreRows('user_settings', ownerFilter, ownerSettings, conflict: 'user_id');
  });

  Future<List<String>> cloudSlugs() async {
    final r = await Account.I.rest('GET', 'bookmarks?select=slug');
    return (jsonDecode(r.body) as List).map((e) => '${e['slug']}').toList()..sort();
  }

  Future<void> waitSync() async {
    for (var i = 0; i < 60 && Account.I.syncing; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }

  test('1. wrong admin password is rejected, no admin', () async {
    await expectLater(Account.I.signIn(K.email, 'definitely-wrong-password'),
        throwsA(isA<AuthException>().having((e) => e.key, 'key', 'auth_err_credentials')));
    expect(Account.I.signedIn, isFalse);
    expect(Account.I.isAdmin, isFalse);
  });

  test('2. owner email + Studio password → admin unlocked (server-verified)', () async {
    expect(env('ADMIN_PW'), isNotEmpty);
    await Account.I.signIn(K.email, env('ADMIN_PW'));
    expect(Account.I.signedIn, isTrue);
    expect(Account.I.isAdmin, isTrue);
    expect(Account.I.role, 'admin');
    final s = await Account.I.adminStats();
    for (final k in ['articles', 'views_today', 'installs', 'notify_on', 'users', 'pending_comments', 'top']) {
      expect(s.containsKey(k), isTrue, reason: k);
    }
    // ignore: avoid_print
    print('   admin stats: articles=${s['articles']} today=${s['articles_today']} views_today=${s['views_today']} installs=${s['installs']} users=${s['users']}');
    expect(await Account.I.pendingComments(), isA<List>());
    await Account.I.signOut();
    await waitSync();
    expect(Account.I.isAdmin, isFalse);
    expect(AppState.I.prefs.getString('auth.session'), isNull);
  });

  test('3. sign-out revokes the session on the server', () async {
    await Account.I.signIn(K.email, env('ADMIN_PW'));
    await waitSync();
    expect(AppState.I.prefs.getString('auth.session'), isNull, reason: 'v2.2: session lives in the keystore, not prefs');
    final refresh = jsonDecode((await SecureStore.read('auth.session'))!)['refresh'];
    await Account.I.signOut();
    await Future<void>.delayed(const Duration(seconds: 2));
    final r = await http.post(Uri.parse('${K.sbUrl}/auth/v1/token?grant_type=refresh_token'),
        headers: {'apikey': K.sbKey, 'Content-Type': 'application/json'}, body: jsonEncode({'refresh_token': refresh}));
    expect(r.statusCode, greaterThanOrEqualTo(400), reason: 'old refresh token must be dead');
  });

  test('4. bookmarks saved while signed out are uploaded on first sign-up', () async {
    await AppState.I.toggleSave(feed[0]);
    await AppState.I.toggleSave(feed[1]);
    expect(AppState.I.saved.map((a) => a.slug).toList(), hasLength(2), reason: 'saved=${AppState.I.saved.map((a) => a.slug).toList()} feed=${feed.take(2).map((a) => a.slug).toList()}');
    await Account.I.signUp(testEmail, testPw);
    await waitSync();
    expect(Account.I.signedIn, isTrue);
    expect(Account.I.isAdmin, isFalse, reason: 'normal user must never be admin');
    expect(Account.I.role, 'reader');
    expect(await cloudSlugs(), ([feed[0].slug, feed[1].slug]..sort()));
  });

  test('5. normal user is blocked from every admin action (client and server)', () async {
    await expectLater(Account.I.adminStats(), throwsA(isA<AuthException>()));
    await expectLater(Account.I.sendAlert(title: 'test alert'), throwsA(isA<AuthException>()));
    // Bypass the app's own guard and hit the server directly:
    final stats = await Account.I.rest('POST', 'rpc/app_admin_stats', body: {});
    expect(stats.statusCode, 403);
    final alert = await Account.I.rest('POST', 'app_notifications', body: {'title': 'hacked alert'});
    expect(alert.statusCode, anyOf(401, 403));
    final prof = await Account.I.rest('POST', 'profiles', body: {'id': Account.I.userId, 'email': testEmail, 'role': 'admin'});
    expect(prof.statusCode, greaterThanOrEqualTo(400));
    final writer = await Account.I.rest('POST', 'profiles', body: {'id': Account.I.userId, 'email': testEmail, 'role': 'writer'});
    expect(writer.statusCode, greaterThanOrEqualTo(400), reason: 'cannot self-promote to staff');
    final comments = await Account.I.rest('GET', 'comments?select=id,body&status=eq.pending');
    expect(jsonDecode(comments.body), isEmpty, reason: 'pending comments hidden from readers');
    final drafts = await Account.I.rest('GET', 'articles?select=slug&status=neq.published');
    expect(jsonDecode(drafts.body), isEmpty, reason: 'drafts hidden from readers');
  });

  test('6. save / unsave while signed in mirrors to the cloud', () async {
    await AppState.I.toggleSave(feed[2]);
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(await cloudSlugs(), contains(feed[2].slug));
    await AppState.I.toggleSave(feed[0]); // unsave
    await Future<void>.delayed(const Duration(seconds: 2));
    final c = await cloudSlugs();
    expect(c, isNot(contains(feed[0].slug)));
    expect(c, ([feed[1].slug, feed[2].slug]..sort()));
    // undo restores it
    await AppState.I.restoreSaved(feed[0], 0);
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(await cloudSlugs(), contains(feed[0].slug));
    await AppState.I.toggleSave(feed[0]);
    await Future<void>.delayed(const Duration(seconds: 2));
  });

  test('7. new device: bookmarks come back with full text after sign-in', () async {
    await Account.I.signOut();
    AppState.I.saved = [];
    await Disk.writeData('saved.json', <Object>[]);
    expect(AppState.I.saved, isEmpty);
    await Account.I.signIn(testEmail, testPw);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await waitSync();
    final slugs = AppState.I.saved.map((a) => a.slug).toList()..sort();
    expect(slugs, ([feed[1].slug, feed[2].slug]..sort()));
    expect(AppState.I.saved.every((a) => a.body.isNotEmpty), isTrue, reason: 'offline copy has body');
    expect(AppState.I.saved.every((a) => a.title.isNotEmpty), isTrue);
  });

  test('8. expired access token is refreshed automatically on launch', () async {
    final j = jsonDecode((await SecureStore.read('auth.session'))!) as Map<String, dynamic>;
    final oldAccess = j['access'];
    j['exp'] = 0;
    await SecureStore.write('auth.session', jsonEncode(j));
    await Account.I.init(); // simulate app restart
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final n = jsonDecode(await SecureStore.read('auth.session') ?? '{}');
      if (n['access'] != null && n['access'] != oldAccess) break;
    }
    await waitSync();
    final n = jsonDecode((await SecureStore.read('auth.session'))!);
    expect(n['access'], isNot(oldAccess));
    expect((n['exp'] as int) > DateTime.now().millisecondsSinceEpoch ~/ 1000, isTrue);
    expect(Account.I.signedIn, isTrue);
    expect(Account.I.isAdmin, isFalse);
  });

  test('9. tampered local "admin" flag does not grant server access', () async {
    final j = jsonDecode((await SecureStore.read('auth.session'))!) as Map<String, dynamic>;
    j['admin'] = true;
    j['role'] = 'admin';
    await SecureStore.write('auth.session', jsonEncode(j));
    await Account.I.init();
    // Even if the UI briefly believed it, the server refuses …
    final r = await Account.I.rest('POST', 'rpc/app_admin_stats', body: {});
    expect(r.statusCode, 403);
    // … and the re-check on launch clears the flag.
    for (var i = 0; i < 40 && Account.I.isAdmin; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    expect(Account.I.isAdmin, isFalse);
  });

  test('10. sign-up validation errors are friendly', () async {
    await Account.I.signOut();
    await expectLater(Account.I.signUp(testEmail, testPw), throwsA(isA<AuthException>().having((e) => e.key, 'key', 'auth_err_exists')));
    await expectLater(Account.I.signUp('x${Random().nextInt(99999)}@example.com', '123'), throwsA(isA<AuthException>().having((e) => e.key, 'key', 'auth_err_weak')));
    expect(Account.I.signedIn, isFalse);
  });

  // ------------------------------------------------------------------ v2.2

  Map<String, String> svc() => {'apikey': env('SB_SERVICE'), 'Authorization': 'Bearer ${env('SB_SERVICE')}'};

  test('11. public GoTrue sign-up is closed — the CAPTCHA service is the only door', () async {
    final r = await http.post(
      Uri.parse('${K.sbUrl}/auth/v1/signup'),
      headers: {'apikey': K.sbKey, 'Content-Type': 'application/json'},
      body: jsonEncode({'email': 'bypass.${Random().nextInt(1 << 30)}@example.com', 'password': 'Bypass-pass-2026'}),
    );
    expect(r.statusCode, anyOf(400, 403, 422), reason: r.body);
    expect(r.body, contains('signup'));
    // And the account service refuses a request without a solved puzzle.
    final f = await http.post(
      Uri.parse('${K.sbUrl}/functions/v1/account'),
      headers: {'apikey': K.sbKey, 'Authorization': 'Bearer ${K.sbKey}', 'Content-Type': 'application/json'},
      body: jsonEncode({'action': 'signup', 'email': 'bot@example.com', 'password': 'Bypass-pass-2026'}),
    );
    expect(f.statusCode, anyOf(400, 429));
    expect(jsonDecode(f.body)['error'], anyOf('captcha_required', 'rate_limited'));
  });

  test('12. settings + history follow the account to a new device', () async {
    await Account.I.signIn(testEmail, testPw);
    await waitSync();
    final s = AppState.I;
    s.setTheme(ThemeMode.dark);
    s.setNotifyCats(['sports', 'politics']);
    await s.addHistory(feed[0]);
    await Account.I.syncSettings(pushOnly: true);
    final r = await Account.I.rest('GET', 'user_settings?select=settings,history');
    final row = (jsonDecode(r.body) as List).single as Map<String, dynamic>;
    expect(row['settings']['theme'], 'dark');
    expect(row['settings']['notifyCats'], ['sports', 'politics']);
    expect((row['history'] as List).first['slug'], feed[0].slug);

    // "New device": fresh local state, then sign in.
    await Account.I.signOut();
    await bootApp();
    expect(AppState.I.theme, ThemeMode.system);
    await Account.I.signIn(testEmail, testPw);
    for (var i = 0; i < 40 && AppState.I.theme != ThemeMode.dark; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    expect(AppState.I.theme, ThemeMode.dark);
    expect(AppState.I.notifyCats, ['sports', 'politics']);
    expect(AppState.I.history.map((a) => a.slug), contains(feed[0].slug));
  });

  test('13. crash report lands in the admin error list (and is cleaned up)', () async {
    final marker = 'VerifyCrash${Random().nextInt(1 << 30)}';
    CrashReporter.resetForTest();
    await CrashReporter.report(StateError('$marker for spy@example.com'), StackTrace.current, kind: 'verify');
    final r = await http.get(Uri.parse('${K.sbUrl}/rest/v1/app_errors?select=fingerprint,message,kind,platform&message=ilike.*$marker*'), headers: svc());
    final rows = jsonDecode(r.body) as List;
    expect(rows.length, 1);
    expect(rows.first['kind'], 'verify');
    expect('${rows.first['message']}', isNot(contains('spy@example.com')));
    // A normal reader can't read crash reports.
    final rr = await Account.I.rest('GET', 'app_errors?select=fingerprint&limit=1');
    expect(jsonDecode(rr.body), isEmpty);
    await http.delete(Uri.parse('${K.sbUrl}/rest/v1/app_errors?fingerprint=eq.${rows.first['fingerprint']}'), headers: svc());
  });

  test('14. readers cannot schedule alerts; the owner can (then cancels)', () async {
    final r = await Account.I.rest('POST', 'scheduled_alerts', body: {'send_at': DateTime.now().add(const Duration(days: 20)).toUtc().toIso8601String(), 'title': 'nope nope'});
    expect(r.statusCode, anyOf(401, 403));
    await Account.I.signOut();
    await Account.I.signIn(K.email, env('ADMIN_PW'));
    expect(Account.I.isAdmin, isTrue);
    final at = DateTime.now().add(const Duration(days: 29));
    await Account.I.scheduleAlert(sendAt: at, title: 'VERIFY test — will be cancelled', lang: 'en', breaking: false);
    final list = await Account.I.scheduledAlerts();
    final mine = list.where((a) => a['title'] == 'VERIFY test — will be cancelled').toList();
    expect(mine.length, 1);
    await Account.I.cancelScheduled((mine.first['id'] as num).toInt());
    expect((await Account.I.scheduledAlerts()).where((a) => a['title'] == 'VERIFY test — will be cancelled'), isEmpty);
    final stats = await Account.I.adminStats();
    expect(stats.containsKey('errors_24h'), isTrue);
    expect(stats.containsKey('scheduled'), isTrue);
    expect(await Account.I.appErrors(), isA<List>());
    expect(await Account.I.recentAlertStats(), isA<List>());
  });

  test('15. the owner account cannot be deleted from the app', () async {
    expect(Account.I.isAdmin, isTrue);
    await expectLater(Account.I.deleteAccount(), throwsA(isA<AuthException>().having((e) => e.key, 'key', 'auth_err_protected')));
    expect(Account.I.signedIn, isTrue);
    await Account.I.signOut();
  });

  test('16. password reset without SMTP fails politely (after the CAPTCHA)', () async {
    await expectLater(
      Account.I.requestPasswordReset(testEmail),
      throwsA(isA<AuthException>().having((e) => e.key, 'key', anyOf('auth_err_reset_off', 'auth_err_rate'))),
    );
  });

  test('17. delete account removes the user and all cloud data', () async {
    await Account.I.signIn(testEmail, testPw);
    await waitSync();
    final uid = Account.I.userId;
    expect(uid, isNotEmpty);
    await Account.I.deleteAccount();
    expect(Account.I.signedIn, isFalse);
    await expectLater(Account.I.signIn(testEmail, testPw), throwsA(isA<AuthException>().having((e) => e.key, 'key', 'auth_err_credentials')));
    for (final t in ['bookmarks', 'user_settings']) {
      final r = await http.get(Uri.parse('${K.sbUrl}/rest/v1/$t?select=user_id&user_id=eq.$uid'), headers: svc());
      expect(jsonDecode(r.body), isEmpty, reason: '$t rows must be gone');
    }
  });
}
