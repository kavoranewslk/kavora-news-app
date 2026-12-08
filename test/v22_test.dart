import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kavora_news/src/account.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:kavora_news/src/captcha.dart';
import 'package:kavora_news/src/crash.dart';
import 'package:kavora_news/src/i18n.dart';
import 'package:kavora_news/src/native.dart';
import 'package:kavora_news/src/secure_store.dart';
import 'package:kavora_news/src/state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await AppState.I.init(version: '2.2.0', platform: 'test');
  });

  group('own CAPTCHA (proof of work)', () {
    test('leading zero bits', () {
      expect(leadingZeroBits([0x00, 0x00, 0xff]), 16);
      expect(leadingZeroBits([0x0f]), 4);
      expect(leadingZeroBits([0x80]), 0);
      expect(leadingZeroBits([0x00, 0x01]), 15);
      expect(leadingZeroBits([0, 0]), 16);
    });

    test('search finds a nonce the server would accept', () {
      const salt = '0123456789abcdef0123456789abcdef';
      final nonce = powSearch(salt, 12)!;
      expect(RegExp(r'^[0-9]{1,12}$').hasMatch(nonce), isTrue);
      // Same check the edge function does: SHA-256(salt + nonce) has >= difficulty zero bits.
      expect(leadingZeroBits(sha256.convert(utf8.encode(salt + nonce)).bytes) >= 12, isTrue);
      expect(powCheck(salt, 12, nonce), isTrue);
      // It is the *first* solution: no smaller nonce works.
      for (var n = 0; n < int.parse(nonce); n++) {
        expect(powCheck(salt, 12, '$n'), isFalse);
      }
    });

    test('malformed challenges are rejected', () {
      expect(const PowChallenge(salt: 'zz', difficulty: 18, expires: 0, sig: 'x').valid, isFalse);
      expect(const PowChallenge(salt: '0123456789abcdef0123456789abcdef', difficulty: 0, expires: 0, sig: 'x').valid, isFalse);
      expect(const PowChallenge(salt: '0123456789abcdef0123456789abcdef', difficulty: 18, expires: 0, sig: 'x').valid, isTrue);
    });
  });

  group('account service', () {
    tearDown(() => Account.fnOverride = null);

    test('sign-up solves the puzzle, sends it, and stores the session in the keystore', () async {
      final calls = <Map<String, dynamic>>[];
      Account.fnOverride = (body, bearer) async {
        calls.add(body);
        if (body['action'] == 'challenge') {
          return (200, {'ok': true, 'salt': 'a' * 32, 'difficulty': 10, 'expires': 9999999999999, 'sig': 's1'});
        }
        final c = body['captcha'] as Map<String, dynamic>;
        expect(powCheck(c['salt'] as String, c['difficulty'] as int, c['nonce'] as String), isTrue);
        expect(body['website'], '');
        return (
          200,
          {
            'ok': true,
            'session': {
              'access_token': 'acc',
              'refresh_token': 'ref',
              'expires_in': 3600,
              'user': {'id': '11111111-1111-1111-1111-111111111111', 'email': 'reader@example.com'},
            },
          },
        );
      };
      await Account.I.signUp('Reader@Example.com', 'Good-pass-2026');
      expect(calls.map((c) => c['action']), ['challenge', 'signup']);
      expect(calls[1]['email'], 'reader@example.com');
      expect(Account.I.signedIn, isTrue);
      final stored = await SecureStore.read('auth.session');
      expect(stored, contains('"refresh":"ref"'));
      expect(AppState.I.prefs.getString('auth.session'), isNull, reason: 'session must not sit in plain prefs');
      expect(Account.I.stage.value, isNull);
    });

    test('a used puzzle is retried once with a fresh one', () async {
      var challenges = 0, signups = 0;
      Account.fnOverride = (body, bearer) async {
        if (body['action'] == 'challenge') {
          challenges++;
          return (200, {'ok': true, 'salt': '$challenges' * 32, 'difficulty': 4, 'expires': 1, 'sig': 's'});
        }
        signups++;
        return signups == 1 ? (400, {'ok': false, 'error': 'captcha_used'}) : (409, {'ok': false, 'error': 'user_already_exists'});
      };
      await expectLater(Account.I.signUp('x@example.com', 'Good-pass-2026'), throwsA(isA<AuthException>().having((e) => e.key, 'key', 'auth_err_exists')));
      expect(challenges, 2);
      expect(signups, 2);
    });

    test('server error codes map to translated messages', () async {
      for (final (code, status, key) in [
        ('rate_limited', 429, 'auth_err_rate'),
        ('captcha_invalid', 400, 'auth_err_captcha'),
        ('weak_password', 400, 'auth_err_weak'),
        ('email_unavailable', 503, 'auth_err_reset_off'),
      ]) {
        Account.fnOverride = (body, bearer) async => body['action'] == 'challenge'
            ? (200, {'ok': true, 'salt': 'b' * 32, 'difficulty': 2, 'expires': 1, 'sig': 's'})
            : (status, {'ok': false, 'error': code});
        await expectLater(Account.I.requestPasswordReset('x@example.com'), throwsA(isA<AuthException>().having((e) => e.key, 'key', key)));
        expect(tr(key, 'si'), isNot(key));
        expect(tr(key, 'en'), isNot(key));
      }
    });

    test('delete account sends the user token and signs out', () async {
      String? sentBearer;
      Account.fnOverride = (body, bearer) async {
        expect(body, {'action': 'delete', 'confirm': 'DELETE'});
        sentBearer = bearer;
        return (200, {'ok': true});
      };
      expect(Account.I.signedIn, isTrue);
      await Account.I.deleteAccount();
      expect(sentBearer, 'acc');
      expect(Account.I.signedIn, isFalse);
      expect(await SecureStore.read('auth.session'), isNull);
    });
  });

  group('settings sync & alert filters', () {
    test('synced settings round-trip and reject junk', () {
      final s = AppState.I;
      s.setTheme(ThemeMode.dark);
      s.setNotifyCats(['sports', 'tech']);
      final m = s.syncedSettings();
      expect(m['theme'], 'dark');
      expect(m['notifyCats'], ['sports', 'tech']);
      expect(m.containsKey('notify'), isFalse, reason: 'alerts on/off stays per device');

      s.applySyncedSettings({
        'theme': 'light',
        'lang': 'xx',
        'textScale': 9,
        'notifyCats': ['local', 'DROP TABLE', 5],
        'quietFrom': 23,
      }, at: 42);
      expect(s.theme.name, 'light');
      expect(s.lang, 'si');
      expect(s.textScale, isNot(9));
      expect(s.notifyCats, ['local']);
      expect(s.quietFrom, 23);
      expect(s.prefsChangedAt, 42);
    });

    test('category filter', () {
      final s = AppState.I;
      s.setNotifyCats([]);
      expect(s.wantsCategory('sports'), isTrue);
      s.setNotifyCats(['local']);
      expect(s.wantsCategory('local'), isTrue);
      expect(s.wantsCategory('sports'), isFalse);
      expect(s.wantsCategory(''), isTrue, reason: 'uncategorised alerts always pass');
      s.setNotifyCats([]);
    });

    test('notification open-tracking marker is added and stripped', () {
      expect(Native.withAlertMarker('/news/a', 7), '/news/a?ka=7');
      expect(Native.withAlertMarker('/news/a?x=1', 7), '/news/a?x=1&ka=7');
      expect(Native.trackAlertLink('https://kavoranewslk.github.io/news/a?ka=7'), 'https://kavoranewslk.github.io/news/a');
      expect(Native.trackAlertLink('https://kavoranewslk.github.io/news/a?x=1&ka=7'), 'https://kavoranewslk.github.io/news/a?x=1');
      expect(Native.trackAlertLink('https://kavoranewslk.github.io/news/a'), 'https://kavoranewslk.github.io/news/a');
    });
  });

  test('crash reports are redacted and de-duplicated', () async {
    final sent = <Map<String, dynamic>>[];
    CrashReporter.sender = (b) async => sent.add(b);
    CrashReporter.resetForTest();
    final err = StateError('boom for me@example.com with Bearer abc.def token eyJhbGciOi.eyJzdWIi.sig');
    final st = StackTrace.current;
    await CrashReporter.report(err, st, kind: 'dart');
    await CrashReporter.report(err, st, kind: 'dart');
    expect(sent.length, 1);
    final msg = sent.first['p_message'] as String;
    expect(msg, isNot(contains('me@example.com')));
    expect(msg, isNot(contains('abc.def')));
    expect(msg, isNot(contains('eyJhbGciOi')));
    expect(sent.first['p_device'], AppState.I.deviceId);
    expect(sent.first['p_kind'], 'dart');
    CrashReporter.sender = null;
  });

  test('v2.2 strings are bilingual', () {
    for (final k in [
      'captcha_verifying',
      'forgot_password',
      'reset_sent',
      'delete_account',
      'delete_account_body',
      'alert_categories',
      'app_errors',
      'scheduled_alerts',
      'schedule_hint',
      'auth_err_protected',
    ]) {
      expect(tr(k, 'si'), isNot(k), reason: k);
      expect(tr(k, 'en'), isNot(k), reason: k);
      expect(tr(k, 'si'), isNot(tr(k, 'en')), reason: k);
    }
  });
}
