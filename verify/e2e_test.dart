// Live end-to-end check of v2.1 account / admin / bookmark logic against Supabase.
// Run: ADMIN_PW=... SB_SERVICE=... flutter test verify/e2e_test.dart
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kavora_news/src/account.dart';
import 'package:kavora_news/src/api.dart';
import 'package:kavora_news/src/config.dart';
import 'package:kavora_news/src/models.dart';
import 'package:kavora_news/src/state.dart';
import 'package:kavora_news/src/storage.dart';

import 'harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final testEmail = 'kavora.verify.${Random().nextInt(1 << 30)}@example.com';
  const testPw = 'Verify-pass-2026';
  late List<Article> feed;

  setUpAll(() async {
    await bootApp();
    feed = (await Api.feed('all', limit: 6)).$1;
    expect(feed.length, greaterThanOrEqualTo(4), reason: 'need live articles');
  });

  tearDownAll(() async {
    await Account.I.signOut();
    await deleteUserByEmail(testEmail);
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
    final refresh = jsonDecode(AppState.I.prefs.getString('auth.session')!)['refresh'];
    await Account.I.signOut();
    await Future<void>.delayed(const Duration(seconds: 2));
    final r = await http.post(Uri.parse('${K.sbUrl}/auth/v1/token?grant_type=refresh_token'),
        headers: {'apikey': K.sbKey, 'Content-Type': 'application/json'}, body: jsonEncode({'refresh_token': refresh}));
    expect(r.statusCode, greaterThanOrEqualTo(400), reason: 'old refresh token must be dead');
  });

  test('4. bookmarks saved while signed out are uploaded on first sign-up', () async {
    await AppState.I.toggleSave(feed[0]);
    await AppState.I.toggleSave(feed[1]);
    expect(AppState.I.saved.length, 2);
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
    final p = AppState.I.prefs;
    final j = jsonDecode(p.getString('auth.session')!) as Map<String, dynamic>;
    final oldAccess = j['access'];
    j['exp'] = 0;
    await p.setString('auth.session', jsonEncode(j));
    await Account.I.init(); // simulate app restart
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final n = jsonDecode(p.getString('auth.session') ?? '{}');
      if (n['access'] != null && n['access'] != oldAccess) break;
    }
    await waitSync();
    final n = jsonDecode(p.getString('auth.session')!);
    expect(n['access'], isNot(oldAccess));
    expect((n['exp'] as int) > DateTime.now().millisecondsSinceEpoch ~/ 1000, isTrue);
    expect(Account.I.signedIn, isTrue);
    expect(Account.I.isAdmin, isFalse);
  });

  test('9. tampered local "admin" flag does not grant server access', () async {
    final p = AppState.I.prefs;
    final j = jsonDecode(p.getString('auth.session')!) as Map<String, dynamic>;
    j['admin'] = true;
    j['role'] = 'admin';
    await p.setString('auth.session', jsonEncode(j));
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
}
