library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../config.dart';
import '../i18n.dart';
import '../models.dart';
import '../native.dart';
import '../state.dart';
import '../storage.dart';
import '../updater.dart';
import 'actions.dart';
import 'explore_page.dart';
import 'home_page.dart';
import 'more_page.dart';
import 'saved_page.dart';
import 'update_ui.dart';
import 'videos_page.dart';
import 'widgets.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int tab = 0;
  String? category;
  String _newsLang = AppState.I.newsLang;
  final _homeKey = GlobalKey<HomePageState>();
  final _exploreKey = GlobalKey<ExplorePageState>();
  final _navKeys = List.generate(5, (_) => GlobalKey<NavigatorState>());
  final Set<int> _built = {0};
  StreamSubscription<String>? _linkSub;
  StreamSubscription<Alert>? _alertSub;
  Alert? banner;
  Timer? _bannerTimer, _updateTimer;
  DateTime? _lastBack;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    goToTab = _goTo;
    AppState.I.addListener(_stateChanged);
    _linkSub = Native.links.listen(_openLink);
    _alertSub = Native.alerts.listen(_showBanner);
    WidgetsBinding.instance.addPostFrameCallback((_) => _afterFirstFrame());
  }

  Future<void> _afterFirstFrame() async {
    final pending = Native.takePendingLink();
    if (pending != null) _openLink(pending);
    final prev = AppState.I.consumeVersionChange();
    if (prev != null && mounted) unawaited(showWhatsNew(context, AppState.I.version));
    unawaited(AppState.I.pingIfDue());
    unawaited(Disk.trimImages());
    await _checkUpdates();
    _updateTimer = Timer.periodic(const Duration(hours: 6), (_) => _checkUpdates());
  }

  Future<void> _checkUpdates() async {
    final u = Updater.I;
    if (!AppState.I.autoUpdate && !(u.info != null && u.mandatory)) {
      // Still check quietly so mandatory updates are enforced even with auto-check off.
      await u.check();
      if (u.mandatory && mounted) await showUpdatePrompt(context);
      return;
    }
    await u.check();
    if (!mounted) return;
    if (u.hasUpdate && (u.mandatory || u.shouldPrompt())) await showUpdatePrompt(context);
  }

  void _stateChanged() {
    if (AppState.I.newsLang != _newsLang) {
      _newsLang = AppState.I.newsLang;
      _homeKey.currentState?.rebind();
    }
    if (mounted) setState(() {});
  }

  void _goTo(int t, {String? category}) {
    setState(() {
      tab = t;
      _built.add(t);
      if (t == 0) this.category = category;
    });
    if (t == 2) WidgetsBinding.instance.addPostFrameCallback((_) => _exploreKey.currentState?.focusSearch());
  }

  void _openLink(String link) {
    final ctx = _navKeys[tab].currentContext;
    if (ctx == null) return;
    handleLink(ctx, link);
  }

  void _showBanner(Alert a) {
    _bannerTimer?.cancel();
    setState(() => banner = a);
    _bannerTimer = Timer(const Duration(seconds: 9), () {
      if (mounted) setState(() => banner = null);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    final fg = s == AppLifecycleState.resumed;
    Native.setForeground(fg);
    if (fg) {
      final f = Feed.of(AppState.I.newsLang, category);
      if (f.stale) f.load();
      if (Updater.I.info == null || Updater.I.mandatory) _checkUpdates();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppState.I.removeListener(_stateChanged);
    _linkSub?.cancel();
    _alertSub?.cancel();
    _bannerTimer?.cancel();
    _updateTimer?.cancel();
    if (goToTab == _goTo) goToTab = null;
    super.dispose();
  }

  void _select(int i) {
    if (i == tab) {
      final nav = _navKeys[i].currentState;
      if (nav != null && nav.canPop()) {
        nav.popUntil((r) => r.isFirst);
      } else if (i == 0) {
        _homeKey.currentState?.scrollToTop();
      } else if (i == 2) {
        _exploreKey.currentState?.focusSearch();
      }
      return;
    }
    setState(() {
      tab = i;
      _built.add(i);
    });
  }

  Widget _page(int i) => switch (i) {
    0 => HomePage(key: _homeKey, category: category, onCategory: (c) => setState(() => category = c), onSearch: () => _goTo(2)),
    1 => const VideosPage(),
    2 => ExplorePage(key: _exploreKey),
    3 => const SavedPage(),
    _ => const MorePage(),
  };

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final cs = Theme.of(context).colorScheme;
    final u = Updater.I;
    final dests = [
      (Icons.home_outlined, Icons.home_rounded, tr('home', L)),
      (Icons.smart_display_outlined, Icons.smart_display_rounded, tr('videos', L)),
      (Icons.explore_outlined, Icons.explore_rounded, tr('explore', L)),
      (Icons.bookmarks_outlined, Icons.bookmarks_rounded, tr('saved', L)),
      (Icons.menu_rounded, Icons.menu_open_rounded, tr('more', L)),
    ];
    Widget icon(int i, bool sel) {
      final ic = Icon(sel ? dests[i].$2 : dests[i].$1);
      return i == 4 && u.hasUpdate ? Badge(backgroundColor: const Color(0xFF12945F), child: ic) : ic;
    }

    final stack = IndexedStack(
      index: tab,
      children: [
        for (var i = 0; i < 5; i++)
          _built.contains(i)
              ? HeroControllerScope(
                  controller: MaterialApp.createMaterialHeroController(),
                  child: Navigator(
                    key: _navKeys[i],
                    onGenerateRoute: (s) => MaterialPageRoute(settings: s, builder: (_) => _page(i)),
                  ),
                )
              : const SizedBox.shrink(),
      ],
    );

    final body = Stack(
      children: [
        stack,
        AnimatedPositioned(
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          left: 12,
          right: 12,
          top: banner == null ? -160 : MediaQuery.paddingOf(context).top + 8,
          child: banner == null
              ? const SizedBox.shrink()
              : _AlertBanner(
                  banner!,
                  onClose: () => setState(() => banner = null),
                  onOpen: () {
                    final a = banner!;
                    setState(() => banner = null);
                    unawaited(Api.alertOpened(a.id));
                    _openLink(a.url);
                  },
                ),
        ),
      ],
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final nav = _navKeys[tab].currentState;
        if (nav != null && nav.canPop()) {
          nav.pop();
          return;
        }
        if (tab != 0) {
          setState(() => tab = 0);
          return;
        }
        if (category != null) {
          setState(() => category = null);
          return;
        }
        final now = DateTime.now();
        if (_lastBack == null || now.difference(_lastBack!) > const Duration(seconds: 2)) {
          _lastBack = now;
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('press_back_exit', L)), duration: const Duration(seconds: 2)));
          return;
        }
        Navigator.of(context).maybePop().then((popped) {
          if (!popped) SystemNavigator.pop();
        });
      },
      child: wide
          ? Scaffold(
              body: Row(
                children: [
                  NavigationRail(
                    selectedIndex: tab,
                    onDestinationSelected: _select,
                    labelType: NavigationRailLabelType.all,
                    backgroundColor: cs.surfaceContainerLow,
                    indicatorColor: Brand.red.withValues(alpha: .14),
                    selectedIconTheme: const IconThemeData(color: Brand.red),
                    leading: Padding(padding: const EdgeInsets.fromLTRB(0, 18, 0, 22), child: Image.asset('assets/brand/icon.png', width: 40)),
                    groupAlignment: -0.9,
                    destinations: [
                      for (var i = 0; i < 5; i++) NavigationRailDestination(icon: icon(i, false), selectedIcon: icon(i, true), label: Text(dests[i].$3)),
                    ],
                  ),
                  VerticalDivider(width: 1, color: cs.outlineVariant),
                  Expanded(child: body),
                ],
              ),
            )
          : Scaffold(
              body: body,
              bottomNavigationBar: NavigationBar(
                selectedIndex: tab,
                onDestinationSelected: _select,
                height: 66,
                indicatorColor: Brand.red.withValues(alpha: .14),
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                destinations: [for (var i = 0; i < 5; i++) NavigationDestination(icon: icon(i, false), selectedIcon: icon(i, true), label: dests[i].$3)],
              ),
            ),
    );
  }
}

class _AlertBanner extends StatelessWidget {
  final Alert a;
  final VoidCallback onClose, onOpen;
  const _AlertBanner(this.a, {required this.onClose, required this.onOpen});
  @override
  Widget build(BuildContext context) => Dismissible(
    key: ValueKey('alert-${a.id}'),
    direction: DismissDirection.up,
    onDismissed: (_) => onClose(),
    child: Material(
      color: Brand.red,
      elevation: 10,
      shadowColor: Colors.black54,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: const BoxDecoration(color: Colors.white24, shape: BoxShape.circle),
                child: const Icon(Icons.bolt_rounded, color: Brand.gold, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr('breaking', L).toUpperCase(),
                      style: const TextStyle(color: Brand.gold, fontWeight: FontWeight.w900, fontSize: 11, letterSpacing: .8),
                    ),
                    Text(
                      a.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, height: 1.45),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
