import 'package:flutter_test/flutter_test.dart';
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
}
