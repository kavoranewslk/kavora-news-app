/// Maps website / deep-link / notification URLs to in-app destinations.
library;

import 'config.dart';

sealed class Dest {
  const Dest();
}

class ArticleDest extends Dest {
  final String slug;
  const ArticleDest(this.slug);
  @override
  bool operator ==(Object other) => other is ArticleDest && other.slug == slug;
  @override
  int get hashCode => slug.hashCode;
  @override
  String toString() => 'ArticleDest($slug)';
}

class TabDest extends Dest {
  final int tab; // 0 home, 1 videos, 2 explore, 3 saved, 4 more
  final String? category;
  const TabDest(this.tab, {this.category});
  @override
  bool operator ==(Object other) => other is TabDest && other.tab == tab && other.category == category;
  @override
  int get hashCode => Object.hash(tab, category);
  @override
  String toString() => 'TabDest($tab, $category)';
}

class ExternalDest extends Dest {
  final Uri uri;
  const ExternalDest(this.uri);
  @override
  bool operator ==(Object other) => other is ExternalDest && other.uri == uri;
  @override
  int get hashCode => uri.hashCode;
}

Uri? _parse(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  if (s.startsWith('/')) return Uri.tryParse('${K.site}$s');
  return Uri.tryParse(s);
}

/// `null` = not a link we understand.
Dest? resolveLink(String raw) {
  var u = _parse(raw);
  if (u == null) return null;
  if (u.scheme == 'kavoranews') {
    // kavoranews://news/<slug>, kavoranews://read?s=<slug>, kavoranews://open, kavoranews://videos …
    final parts = [if (u.host.isNotEmpty && u.host != 'open') u.host, ...u.pathSegments.where((p) => p.isNotEmpty)];
    u = Uri.parse('${K.site}/${parts.join('/')}${u.hasQuery ? '?${u.query}' : ''}');
  }
  if ((u.scheme != 'https' && u.scheme != 'http') || u.host != K.siteHost) {
    return u.hasScheme ? ExternalDest(u) : null;
  }
  final seg = u.pathSegments.where((p) => p.isNotEmpty).toList();
  if (seg.isEmpty || seg.first == 'index.html') {
    final cat = u.queryParameters['cat'];
    return TabDest(0, category: (cat != null && cat.isNotEmpty) ? cat : null);
  }
  final first = seg.first.replaceAll('.html', '');
  if (first == 'news' && seg.length >= 2) return ArticleDest(Uri.decodeComponent(seg[1].replaceAll(RegExp(r'\.html$'), '')));
  if (first == 'read') {
    final s = u.queryParameters['s'] ?? (seg.length >= 2 ? seg[1] : null);
    if (s != null && s.isNotEmpty) return ArticleDest(s);
    return const TabDest(0);
  }
  if (first == 'videos' || first == 'video') return const TabDest(1);
  if (first == 'search' || first == 'explore') return const TabDest(2);
  if (first == 'saved') return const TabDest(3);
  if (first == 'settings' || first == 'app') return const TabDest(4);
  if (first == 'category' && seg.length >= 2) return TabDest(0, category: seg[1].replaceAll('.html', ''));
  return ExternalDest(u);
}
