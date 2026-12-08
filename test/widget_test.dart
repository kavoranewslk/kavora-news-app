import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kavora_news/src/account.dart';
import 'package:kavora_news/src/i18n.dart';
import 'package:kavora_news/src/net_image.dart';
import 'package:kavora_news/src/format.dart';
import 'package:kavora_news/src/links.dart';

void main() {
  group('resolveLink', () {
    test('article URLs', () {
      expect(resolveLink('https://kavoranewslk.github.io/news/abc-123'), const ArticleDest('abc-123'));
      expect(resolveLink('https://kavoranewslk.github.io/news/abc-123/'), const ArticleDest('abc-123'));
      expect(resolveLink('https://kavoranewslk.github.io/news/abc-123.html'), const ArticleDest('abc-123'));
      expect(resolveLink('/read.html?s=my-slug'), const ArticleDest('my-slug'));
      expect(resolveLink('kavoranews://news/x-y'), const ArticleDest('x-y'));
      expect(resolveLink('kavoranews://read?s=z'), const ArticleDest('z'));
    });
    test('tabs', () {
      expect(resolveLink('https://kavoranewslk.github.io/'), const TabDest(0));
      expect(resolveLink('/?cat=sports'), const TabDest(0, category: 'sports'));
      expect(resolveLink('/videos/'), const TabDest(1));
      expect(resolveLink('kavoranews://open'), const TabDest(0));
      expect(resolveLink('kavoranews://videos'), const TabDest(1));
      expect(resolveLink('/category/tech'), const TabDest(0, category: 'tech'));
    });
    test('external', () {
      expect(resolveLink('https://example.com/a'), isA<ExternalDest>());
      expect(resolveLink('mailto:a@b.c'), isA<ExternalDest>());
      expect(resolveLink(''), isNull);
    });
  });

  group('format', () {
    test('compareVersions', () {
      expect(compareVersions('2.0.0', '1.1.0'), greaterThan(0));
      expect(compareVersions('1.10.0', '1.9.9'), greaterThan(0));
      expect(compareVersions('v2.0.0', '2.0.0'), 0);
      expect(compareVersions('2.0', '2.0.1'), lessThan(0));
      expect(compareVersions('2.0.0+5', '2.0.0'), 0);
    });
    test('fileSize / compactCount', () {
      expect(fileSize(512), '512 B');
      expect(fileSize(5 * 1024 * 1024), '5.0 MB');
      expect(compactCount(950), '950');
      expect(compactCount(1500), '1.5K');
    });
    test('timeAgo', () {
      final now = DateTime.utc(2026, 12, 8, 12);
      expect(timeAgo(now.subtract(const Duration(minutes: 5)), 'en', now: now), contains('5'));
      expect(timeAgo(now.subtract(const Duration(hours: 3)), 'si', now: now), contains('3'));
    });
  });

  test('ImageStore completes loads and de-duplicates in-flight requests', () async {
    var calls = 0;
    ImageStore.loader = (url) async {
      calls++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return Uint8List.fromList([1, 2, 3]);
    };
    addTearDown(() => ImageStore.loader = null);
    final a = ImageStore.get('https://x/a.jpg');
    final b = ImageStore.get('https://x/a.jpg');
    final r = await Future.wait([a, b]).timeout(const Duration(seconds: 2));
    expect(r[0], [1, 2, 3]);
    expect(r[1], [1, 2, 3]);
    expect(calls, 1);
    expect(ImageStore.inflightCount, 0);
    await ImageStore.get('https://x/a.jpg').timeout(const Duration(seconds: 2));
    expect(calls, 2);
  });

  test('i18n keys used in onboarding/settings are translated', () {
    for (final k in ['continue', 'breaking_alerts', 'enable_alerts', 'not_now', 'app_updates', 'press_back_exit']) {
      expect(tr(k, 'si'), isNot(k));
      expect(tr(k, 'en'), isNot(k));
    }
  });

  group('v2.1', () {
    test('quiet hours wrap past midnight', () {
      expect(isQuietHour(23, 22, 6), isTrue);
      expect(isQuietHour(2, 22, 6), isTrue);
      expect(isQuietHour(6, 22, 6), isFalse);
      expect(isQuietHour(12, 22, 6), isFalse);
      expect(isQuietHour(14, 13, 15), isTrue);
      expect(isQuietHour(15, 13, 15), isFalse);
      expect(isQuietHour(5, 5, 5), isFalse);
    });
    test('email validation', () {
      expect(Account.validEmail('reader@example.com'), isTrue);
      expect(Account.validEmail(' a.b+c@mail.lk '), isTrue);
      expect(Account.validEmail('no-at-sign'), isFalse);
      expect(Account.validEmail('a@b'), isFalse);
      expect(Account.validEmail('a b@c.com'), isFalse);
    });
    test('account strings are bilingual', () {
      for (final k in ['sign_in', 'create_account', 'auth_err_credentials', 'auth_err_session', 'admin_panel', 'quiet_hours', 'alert_type_breaking', 'recent_searches', 'send_alert']) {
        expect(tr(k, 'si'), isNot(k));
        expect(tr(k, 'en'), isNot(k));
        expect(tr(k, 'si'), isNot(tr(k, 'en')));
      }
    });
  });
}
