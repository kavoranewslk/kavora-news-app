/// Global app state: preferences, saved stories and reading history.
library;

import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'format.dart';
import 'models.dart';
import 'storage.dart';

class AppState extends ChangeNotifier {
  AppState._();
  static final AppState I = AppState._();

  late SharedPreferences _p;
  String version = '0.0.0';
  String platform = 'unknown';

  String lang = 'si';
  String newsLang = 'si';
  ThemeMode theme = ThemeMode.system;
  double textScale = 1.0;
  bool notify = false;
  String notifyLang = 'all';
  String notifyKind = 'all'; // 'all' | 'breaking'
  bool quiet = false;
  int quietFrom = 22, quietTo = 6; // hours, device local time
  List<String> recentSearches = [];
  bool autoUpdate = true;
  bool onboarded = false;
  String deviceId = '';
  String lastVersion = '';
  List<Article> saved = [];
  List<Article> history = [];

  Future<void> init({required String version, required String platform}) async {
    this.version = version;
    this.platform = platform;
    _p = await SharedPreferences.getInstance();
    lang = _p.getString('lang') ?? 'si';
    newsLang = _p.getString('newsLang') ?? (lang == 'en' ? 'all' : 'si');
    theme = ThemeMode.values.firstWhere((t) => t.name == _p.getString('theme'), orElse: () => ThemeMode.system);
    textScale = _p.getDouble('textScale') ?? 1.0;
    notify = _p.getBool('notify') ?? false;
    notifyLang = _p.getString('notifyLang') ?? 'all';
    notifyKind = _p.getString('notifyKind') == 'breaking' ? 'breaking' : 'all';
    quiet = _p.getBool('quiet') ?? false;
    quietFrom = (_p.getInt('quietFrom') ?? 22).clamp(0, 23);
    quietTo = (_p.getInt('quietTo') ?? 6).clamp(0, 23);
    recentSearches = _p.getStringList('recentSearches') ?? [];
    autoUpdate = _p.getBool('autoUpdate') ?? true;
    onboarded = _p.getBool('onboarded') ?? false;
    lastVersion = _p.getString('lastVersion') ?? '';
    deviceId = _p.getString('deviceId') ?? '';
    if (deviceId.isEmpty) {
      final r = Random.secure();
      final b = List<int>.generate(16, (_) => r.nextInt(256));
      b[6] = (b[6] & 0x0f) | 0x40;
      b[8] = (b[8] & 0x3f) | 0x80;
      final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
      deviceId = '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
      await _p.setString('deviceId', deviceId);
    }
    final s = await Disk.readData('saved.json');
    if (s is List) saved = s.whereType<Map<String, dynamic>>().map(Article.fromRow).toList();
    final h = await Disk.readData('history.json');
    if (h is List) history = h.whereType<Map<String, dynamic>>().map(Article.fromRow).toList();
  }

  SharedPreferences get prefs => _p;

  void setLang(String v) {
    if (v == lang) return;
    final followed = newsLang == (lang == 'en' ? 'all' : 'si');
    lang = v;
    _p.setString('lang', v);
    if (followed) setNewsLang(v == 'en' ? 'all' : 'si', silent: true);
    notifyListeners();
  }

  void setNewsLang(String v, {bool silent = false}) {
    newsLang = v;
    _p.setString('newsLang', v);
    if (!silent) notifyListeners();
  }

  void setTheme(ThemeMode m) {
    theme = m;
    _p.setString('theme', m.name);
    notifyListeners();
  }

  void setTextScale(double v) {
    textScale = v;
    _p.setDouble('textScale', v);
    notifyListeners();
  }

  void setNotify(bool v, {String? alertLang}) {
    notify = v;
    if (alertLang != null) notifyLang = alertLang;
    _p.setBool('notify', v);
    _p.setString('notifyLang', notifyLang);
    _p.remove('lastPing');
    notifyListeners();
  }

  /// Alert filters: which alerts to show, and quiet hours (silent delivery).
  void setAlertPrefs({String? kind, bool? quiet, int? from, int? to}) {
    if (kind != null) notifyKind = kind == 'breaking' ? 'breaking' : 'all';
    if (quiet != null) this.quiet = quiet;
    if (from != null) quietFrom = from.clamp(0, 23);
    if (to != null) quietTo = to.clamp(0, 23);
    _p.setString('notifyKind', notifyKind);
    _p.setBool('quiet', this.quiet);
    _p.setInt('quietFrom', quietFrom);
    _p.setInt('quietTo', quietTo);
    notifyListeners();
  }

  /// True while quiet hours are active (device local time).
  bool get inQuietHours {
    return quiet && isQuietHour(DateTime.now().hour, quietFrom, quietTo);
  }

  void addRecentSearch(String q) {
    final t = q.trim();
    if (t.length < 2) return;
    recentSearches = [t, ...recentSearches.where((x) => x.toLowerCase() != t.toLowerCase())].take(8).toList();
    _p.setStringList('recentSearches', recentSearches);
    notifyListeners();
  }

  void clearRecentSearches() {
    recentSearches = [];
    _p.remove('recentSearches');
    notifyListeners();
  }

  void setAutoUpdate(bool v) {
    autoUpdate = v;
    _p.setBool('autoUpdate', v);
    notifyListeners();
  }

  void finishOnboarding() {
    onboarded = true;
    _p.setBool('onboarded', true);
    notifyListeners();
  }

  /// Returns the previous version if the app was just updated (for "What's new").
  String? consumeVersionChange() {
    final prev = lastVersion;
    _p.setString('lastVersion', version);
    lastVersion = version;
    return prev.isNotEmpty && prev != version ? prev : null;
  }

  bool isSaved(String slug) => saved.any((a) => a.slug == slug);

  /// Set by the account layer to mirror bookmark changes to the cloud.
  void Function(Article a, bool saved)? onSaveChanged;

  Future<void> toggleSave(Article a) async {
    if (isSaved(a.slug)) {
      saved.removeWhere((x) => x.slug == a.slug);
      onSaveChanged?.call(a, false);
    } else {
      var full = a;
      if (full.body.isEmpty) {
        try {
          full = await Api.article(a.slug) ?? a;
        } catch (_) {}
      }
      saved.insert(0, full);
      onSaveChanged?.call(full, true);
    }
    notifyListeners();
    await Disk.writeData('saved.json', saved.map((e) => e.toJson()).toList());
  }

  Future<void> restoreSaved(Article a, int index) async {
    if (isSaved(a.slug)) return;
    saved.insert(index.clamp(0, saved.length), a);
    onSaveChanged?.call(a, true);
    notifyListeners();
    await Disk.writeData('saved.json', saved.map((e) => e.toJson()).toList());
  }

  /// Adds bookmarks that came from the cloud (no cloud echo).
  Future<void> mergeSaved(List<Article> items) async {
    final have = saved.map((a) => a.slug).toSet();
    final fresh = items.where((a) => a.slug.isNotEmpty && !have.contains(a.slug)).toList();
    if (fresh.isEmpty) return;
    saved = [...saved, ...fresh]..sort((a, b) => b.published.compareTo(a.published));
    notifyListeners();
    await Disk.writeData('saved.json', saved.map((e) => e.toJson()).toList());
  }

  Article? savedCopy(String slug) {
    for (final a in saved) {
      if (a.slug == slug && a.body.isNotEmpty) return a;
    }
    return null;
  }

  Future<void> addHistory(Article a) async {
    history.removeWhere((x) => x.slug == a.slug);
    history.insert(0, a.withBody(''));
    if (history.length > 100) history = history.sublist(0, 100);
    notifyListeners();
    await Disk.writeData('history.json', history.map((e) => e.toJson()).toList());
  }

  Future<void> clearHistory() async {
    history = [];
    notifyListeners();
    await Disk.writeData('history.json', <Object>[]);
  }

  /// Anonymous install statistics for Kavora Studio (once per 6 h).
  Future<void> pingIfDue() async {
    final last = _p.getInt('lastPing') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - last < 6 * 3600 * 1000) return;
    try {
      await Api.ping(device: deviceId, platform: platform, version: version, lang: lang, notify: notify);
      await _p.setInt('lastPing', DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }
}

String get L => AppState.I.lang;

/// A paged article list (one per news-language + category).
class Feed extends ChangeNotifier {
  final String lang;
  final String? cat;
  Feed(this.lang, this.cat);

  static final Map<String, Feed> _all = {};
  static Feed of(String lang, String? cat) => _all.putIfAbsent('$lang|${cat ?? ''}', () => Feed(lang, cat));

  List<Article> items = [];
  bool loading = false, loadingMore = false, hasMore = true, offline = false;
  Object? error;
  DateTime? loadedAt;

  bool get stale => loadedAt == null || DateTime.now().difference(loadedAt!).inMinutes >= 3;

  Future<void> load({bool force = false}) async {
    if (loading) return;
    if (!force && items.isNotEmpty && !stale) return;
    loading = true;
    error = null;
    if (items.isEmpty) {
      final c = await Api.peekCache(Api.feedKey(lang, cat, 0));
      if (c != null) items = Api.parseArticles(c);
    }
    notifyListeners();
    try {
      final (list, fromCache) = await Api.feed(lang, cat: cat);
      items = list;
      offline = fromCache;
      hasMore = list.length >= 20;
      loadedAt = fromCache ? null : DateTime.now();
    } catch (e) {
      error = e;
      offline = items.isNotEmpty;
    }
    loading = false;
    notifyListeners();
  }

  Future<void> more() async {
    if (loadingMore || !hasMore || loading) return;
    loadingMore = true;
    notifyListeners();
    try {
      final (list, _) = await Api.feed(lang, cat: cat, offset: items.length);
      final seen = items.map((a) => a.slug).toSet();
      items = [...items, ...list.where((a) => !seen.contains(a.slug))];
      hasMore = list.length >= 20;
    } catch (_) {}
    loadingMore = false;
    notifyListeners();
  }
}
