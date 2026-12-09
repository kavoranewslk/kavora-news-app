/// Kavora Studio inside the app — dashboard, articles, website videos, YouTube.
/// Reachable only for the server-confirmed owner account; every write is
/// re-checked by Postgres RLS and the edge functions.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../config.dart';
import '../format.dart';
import '../state.dart';
import '../ui/actions.dart';
import '../ui/widgets.dart';
import 'articles_page.dart';
import 'common.dart';
import 'editor_page.dart';
import 'media_page.dart';
import 'site_videos_page.dart';
import 'strings.dart';
import 'studio_api.dart';
import 'youtube_page.dart';

class StudioPage extends StatefulWidget {
  final int initialTab;
  const StudioPage({super.key, this.initialTab = 0});
  @override
  State<StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<StudioPage> {
  late int tab = widget.initialTab;
  final _articlesKey = GlobalKey<ArticlesPageState>();
  final _dashKey = GlobalKey<_DashboardState>();

  Future<void> _newArticle() async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const EditorPage()));
    if (saved == true) {
      _articlesKey.currentState?.reload();
      _dashKey.currentState?.load();
    }
  }

  void go(int i) => setState(() => tab = i);

  // The language can change while the Studio is open (e.g. cloud settings arrive
  // right after sign-in): rebuild every tab in the new language.
  late String _lang = L;

  void _onApp() {
    if (_lang != L && mounted) setState(() => _lang = L);
  }

  @override
  void initState() {
    super.initState();
    AppState.I.addListener(_onApp);
  }

  @override
  void dispose() {
    AppState.I.removeListener(_onApp);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!Account.I.isAdmin) {
      return Scaffold(
        appBar: AppBar(),
        body: MessageView(icon: Icons.lock_outline_rounded, title: st('auth_err_forbidden')),
      );
    }
    final pages = [_Dashboard(key: _dashKey, onNew: _newArticle, onTab: go), ArticlesPage(key: _articlesKey), const SiteVideosPage(), const YoutubePage()];
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final dests = [
      (Icons.space_dashboard_outlined, Icons.space_dashboard_rounded, st('st_nav_dash')),
      (Icons.article_outlined, Icons.article_rounded, st('st_articles')),
      (Icons.video_library_outlined, Icons.video_library_rounded, st('st_videos')),
      (Icons.smart_display_outlined, Icons.smart_display_rounded, st('st_youtube')),
    ];
    final body = KeyedSubtree(
      key: ValueKey(_lang),
      child: IndexedStack(index: tab, children: pages),
    );
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 60,
        title: Row(
          children: [
            const Icon(Icons.dashboard_customize_rounded, color: Brand.gold),
            const SizedBox(width: 10),
            Flexible(child: Text(st('studio'), overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: st('st_media'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MediaPage())),
            icon: const Icon(Icons.photo_library_outlined),
          ),
          IconButton(tooltip: st('st_view_site'), onPressed: () => openExternal(K.site), icon: const Icon(Icons.language_rounded)),
        ],
      ),
      floatingActionButton: tab <= 1
          ? FloatingActionButton.extended(
              heroTag: 'studio-new',
              backgroundColor: Brand.red,
              foregroundColor: Colors.white,
              onPressed: _newArticle,
              icon: const Icon(Icons.edit_rounded),
              label: Text(st('st_new_article')),
            )
          : null,
      body: wide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: tab,
                  onDestinationSelected: go,
                  labelType: NavigationRailLabelType.all,
                  destinations: [for (final d in dests) NavigationRailDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: Text(d.$3))],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            )
          : body,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: go,
              destinations: [for (final d in dests) NavigationDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: d.$3)],
            ),
    );
  }
}

// ------------------------------------------------------------------ dashboard

class _Dashboard extends StatefulWidget {
  final VoidCallback onNew;
  final void Function(int) onTab;
  const _Dashboard({super.key, required this.onNew, required this.onTab});
  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  Map<String, dynamic>? stats, run;
  String? error;
  bool loading = true, rebuilding = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await Future.wait([Studio.stats(), Studio.buildStatus().catchError((_) => null)]);
      if (!mounted) return;
      setState(() {
        stats = r[0];
        run = r[1];
      });
      _schedulePoll();
    } catch (e) {
      if (mounted) setState(() => error = errText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void _schedulePoll() {
    _poll?.cancel();
    if (run?['status'] != 'completed' && run != null) {
      _poll = Timer(const Duration(seconds: 15), () async {
        try {
          final b = await Studio.buildStatus();
          if (mounted) setState(() => run = b);
          _schedulePoll();
        } catch (_) {}
      });
    }
  }

  Future<void> _rebuild() async {
    setState(() => rebuilding = true);
    try {
      await Studio.rebuild();
      if (!mounted) return;
      snack(context, st('st_rebuild_started'));
      await Future<void>.delayed(const Duration(seconds: 4));
      final b = await Studio.buildStatus();
      if (mounted) setState(() => run = b);
      _schedulePoll();
    } catch (e) {
      if (mounted) snack(context, errText(e));
    } finally {
      if (mounted) setState(() => rebuilding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = stats;
    final w = MediaQuery.sizeOf(context).width;
    final cols = w >= 1000
        ? 5
        : w >= 600
        ? 3
        : 2;
    int n(String k) => (s?[k] as num?)?.toInt() ?? 0;
    return RefreshIndicator(
      onRefresh: load,
      child: Constrained(
        max: 1000,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          children: [
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 40),
                child: MessageView(icon: Icons.error_outline_rounded, title: error!, action: st('retry'), onAction: load),
              )
            else if (s == null)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              SectionTitle(st('st_dashboard')),
              GridView(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 10, crossAxisSpacing: 10, mainAxisExtent: 100),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  StatTile(
                    icon: Icons.check_circle_rounded,
                    label: st('st_published'),
                    value: compactCount(n('published')),
                    color: cPublished,
                    onTap: () => widget.onTab(1),
                  ),
                  StatTile(
                    icon: Icons.schedule_rounded,
                    label: st('st_scheduled'),
                    value: compactCount(n('scheduled')),
                    color: cScheduled,
                    onTap: () => widget.onTab(1),
                  ),
                  StatTile(
                    icon: Icons.edit_note_rounded,
                    label: st('st_drafts'),
                    value: compactCount(n('drafts')),
                    color: cDraft,
                    onTap: () => widget.onTab(1),
                  ),
                  StatTile(icon: Icons.visibility_rounded, label: st('st_views'), value: compactCount(n('views')), color: Brand.gold),
                  StatTile(
                    icon: Icons.video_library_rounded,
                    label: st('st_videos'),
                    value: compactCount(n('videos')),
                    color: Brand.red,
                    onTap: () => widget.onTab(2),
                  ),
                ],
              ),
              SectionTitle(st('st_site')),
              StudioCard(
                child: Column(
                  children: [
                    _buildTile(cs),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.photo_library_outlined),
                      title: Text(st('st_media')),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MediaPage())),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.smart_display_outlined, color: Color(0xFFFF0033)),
                      title: Text(st('st_youtube')),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => widget.onTab(3),
                    ),
                  ],
                ),
              ),
              if ((s['top'] as List?)?.isNotEmpty == true) ...[
                SectionTitle(st('st_top')),
                StudioCard(
                  child: Column(
                    children: [
                      for (final (i, t) in (s['top'] as List).whereType<Map>().indexed) ...[
                        if (i > 0) const Divider(height: 1, indent: 56),
                        ListTile(
                          leading: CircleAvatar(
                            radius: 15,
                            backgroundColor: i == 0 ? Brand.gold : cs.surfaceContainerHighest,
                            foregroundColor: i == 0 ? Brand.ink : cs.onSurface,
                            child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                          ),
                          title: Text(
                            '${t['title']}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                          trailing: Text(
                            compactCount((t['views'] as num?)?.toInt() ?? 0),
                            style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w700),
                          ),
                          onTap: () => openExternal('${K.site}/news/${t['slug']}'),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (s['me'] is Map) ...[
                const SizedBox(height: 16),
                Text(
                  '${(s['me'] as Map)['email'] ?? ''} · ${(s['me'] as Map)['role'] ?? ''}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTile(ColorScheme cs) {
    final b = run;
    final running = b != null && b['status'] != 'completed';
    final ok = b?['conclusion'] == 'success';
    final (IconData icon, Color color, String label) = b == null
        ? (Icons.help_outline_rounded, cDraft, '—')
        : running
        ? (Icons.autorenew_rounded, cScheduled, st('st_build_running'))
        : ok
        ? (Icons.check_circle_rounded, cPublished, st('st_build_ok'))
        : (Icons.error_rounded, cs.error, st('st_build_fail'));
    final at = DateTime.tryParse('${b?['created_at'] ?? ''}');
    return ListTile(
      leading: running ? BusyIcon(size: 22, color: color) : Icon(icon, color: color),
      title: Text(st('st_build')),
      subtitle: Text('$label${at == null ? '' : ' · ${timeAgo(at, L)}'}'),
      onTap: b?['url'] == null ? null : () => openExternal('${b!['url']}'),
      trailing: FilledButton.tonalIcon(
        onPressed: rebuilding || running ? null : _rebuild,
        icon: rebuilding ? const BusyIcon(size: 16) : const Icon(Icons.rocket_launch_rounded, size: 18),
        label: Text(st('st_rebuild_short')),
      ),
    );
  }
}
