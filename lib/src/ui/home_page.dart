library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../config.dart';
import '../format.dart';
import '../i18n.dart';
import '../models.dart';
import '../state.dart';
import 'actions.dart';
import 'alerts_page.dart';
import 'video_page.dart';
import 'widgets.dart';

class HomePage extends StatefulWidget {
  final String? category;
  final ValueChanged<String?> onCategory;
  final VoidCallback onSearch;
  const HomePage({super.key, this.category, required this.onCategory, required this.onSearch});
  @override
  State<HomePage> createState() => HomePageState();
}

class HomePageState extends State<HomePage> {
  final scroll = ScrollController();
  Feed? _feed;
  List<Article> popular = [];
  List<Video> videos = [];
  LankaToday? lanka;

  Feed get feed => _feed!;

  @override
  void initState() {
    super.initState();
    _bind();
    scroll.addListener(() {
      if (scroll.position.pixels > scroll.position.maxScrollExtent - 900) feed.more();
    });
    _extras();
  }

  @override
  void didUpdateWidget(HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category != widget.category) _bind();
  }

  void _bind() {
    final f = Feed.of(AppState.I.newsLang, widget.category);
    if (f != _feed) {
      _feed?.removeListener(_changed);
      _feed = f..addListener(_changed);
      f.load();
    }
  }

  /// Called by the shell when the news language changes.
  void rebind() {
    _bind();
    _extras();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _extras() async {
    unawaited(Api.popular(AppState.I.newsLang).then((v) {
      if (mounted) setState(() => popular = v);
    }).catchError((_) {}));
    unawaited(Api.videos(limit: 12).then((v) {
      if (mounted) setState(() => videos = v.$1);
    }).catchError((_) {}));
    unawaited(Api.lankaToday().then((v) {
      if (mounted) setState(() => lanka = v);
    }));
  }

  Future<void> refresh() async {
    await Future.wait([feed.load(force: true), _extras()]);
  }

  void scrollToTop() {
    if (scroll.hasClients) scroll.animateTo(0, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
  }

  @override
  void dispose() {
    _feed?.removeListener(_changed);
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final items = feed.items;
    final all = widget.category == null;
    final now = DateTime.now().toUtc();
    final breaking = items.where((a) => a.breaking && now.difference(a.published).inDays < 3).take(5).toList();
    final featured = (all ? items.where((a) => a.featured).take(5).toList() : <Article>[]);
    final lead = featured.isNotEmpty ? featured : items.take(wide ? 3 : 1).toList();
    final leadSlugs = lead.map((a) => a.slug).toSet();
    final rest = items.where((a) => !leadSlugs.contains(a.slug)).toList();

    final slivers = <Widget>[
      _appBar(context),
      SliverPersistentHeader(pinned: true, delegate: _ChipsHeader(selected: widget.category, onSelect: widget.onCategory, height: 56)),
      if (feed.offline) const SliverToBoxAdapter(child: OfflineBar()),
    ];

    if (items.isEmpty && feed.loading) {
      slivers.add(SliverList.list(children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8), child: Skeleton(height: wide ? 380 : 260, radius: 20)),
        for (var i = 0; i < 5; i++) const TileSkeleton(),
      ]));
    } else if (items.isEmpty) {
      slivers.add(SliverFillRemaining(
        hasScrollBody: false,
        child: feed.error != null
            ? MessageView(icon: Icons.wifi_off_rounded, title: tr('error_load', L), body: tr('error_hint', L), action: tr('retry', L), onAction: () => feed.load(force: true))
            : MessageView(icon: Icons.inbox_rounded, title: tr('empty', L)),
      ));
    } else {
      if (all && breaking.isNotEmpty) slivers.add(SliverToBoxAdapter(child: BreakingTicker(breaking)));
      slivers.add(SliverToBoxAdapter(child: Constrained(child: wide ? _HeroGrid(lead) : _Carousel(lead))));
      if (all && lanka != null) slivers.add(SliverToBoxAdapter(child: Constrained(child: _LankaStrip(lanka!))));
      slivers.add(SliverToBoxAdapter(child: Constrained(child: SectionHeader(all ? tr('latest', L) : catOf(widget.category!).label(L)))));
      final first = rest.take(6).toList(), later = rest.skip(6).toList();
      slivers.add(_list(context, first, wide));
      if (all && popular.isNotEmpty) {
        slivers.add(SliverToBoxAdapter(child: Constrained(child: _MostRead(popular))));
      }
      if (all && videos.isNotEmpty) {
        slivers.add(SliverToBoxAdapter(child: Constrained(child: _VideoStrip(videos))));
      }
      if (later.isNotEmpty) {
        if (all) slivers.add(SliverToBoxAdapter(child: Constrained(child: SectionHeader(tr('top_stories', L)))));
        slivers.add(_list(context, later, wide));
      }
      slivers.add(SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          child: Center(
            child: feed.loadingMore
                ? const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5))
                : feed.hasMore
                    ? OutlinedButton(onPressed: feed.more, child: Text(tr('load_more', L)))
                    : Opacity(opacity: .5, child: Image.asset('assets/brand/icon.png', width: 28)),
          ),
        ),
      ));
    }

    return RefreshIndicator(
      color: Brand.red,
      edgeOffset: 120,
      onRefresh: refresh,
      child: CustomScrollView(controller: scroll, physics: const AlwaysScrollableScrollPhysics(), slivers: slivers),
    );
  }

  Widget _list(BuildContext context, List<Article> list, bool wide) {
    if (!wide) {
      return SliverList.separated(
        itemCount: list.length,
        itemBuilder: (_, i) => ArticleTile(list[i], section: 'home'),
        separatorBuilder: (_, _) => const Divider(indent: 16, endIndent: 16),
      );
    }
    final w = MediaQuery.sizeOf(context).width.clamp(0, kMaxContent + 0.0);
    final cols = w > 1100 ? 3 : 2;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: ((MediaQuery.sizeOf(context).width - w) / 2).clamp(0, double.infinity) + 16, vertical: 6),
      sliver: SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 16, crossAxisSpacing: 16, mainAxisExtent: 360),
        itemCount: list.length,
        itemBuilder: (_, i) => ArticleCard(list[i], section: 'grid'),
      ),
    );
  }

  Widget _appBar(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SliverAppBar(
      floating: true,
      snap: true,
      toolbarHeight: 62,
      titleSpacing: 16,
      title: Row(children: [
        const KLogo(height: 30),
        const SizedBox(width: 12),
        if (MediaQuery.sizeOf(context).width > 400)
          Flexible(
            child: Text(todayLine(L),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, fontWeight: FontWeight.w500)),
          ),
      ]),
      actions: [
        IconButton(tooltip: tr('explore', L), onPressed: widget.onSearch, icon: const Icon(Icons.search_rounded)),
        IconButton(
          tooltip: tr('alerts', L),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AlertsPage())),
          icon: const Icon(Icons.notifications_none_rounded),
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}

class _ChipsHeader extends SliverPersistentHeaderDelegate {
  final String? selected;
  final ValueChanged<String?> onSelect;
  final double height;
  _ChipsHeader({required this.selected, required this.onSelect, required this.height});
  final String _lang = L;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  bool shouldRebuild(_ChipsHeader o) => o.selected != selected || o._lang != _lang;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final items = <(String?, String)>[(null, tr('all', L)), for (final c in categories) (c.key, c.label(L))];
    return Material(
      color: dark ? const Color(0xFF0D1420) : Colors.white,
      elevation: overlapsContent || shrinkOffset > 0 ? 1 : 0,
      shadowColor: Colors.black26,
      child: Column(children: [
        Expanded(
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final (key, label) = items[i];
              final sel = key == selected;
              return ChoiceChip(
                label: Text(label),
                selected: sel,
                onSelected: (_) => onSelect(key),
                labelStyle: TextStyle(color: sel ? Colors.white : cs.onSurface, fontWeight: sel ? FontWeight.w700 : FontWeight.w600),
                selectedColor: key == null ? Brand.navy : catOf(key).color,
                side: BorderSide(color: sel ? Colors.transparent : cs.outlineVariant),
              );
            },
          ),
        ),
        Divider(height: 1, color: cs.outlineVariant),
      ]),
    );
  }
}

class _Carousel extends StatefulWidget {
  final List<Article> items;
  const _Carousel(this.items);
  @override
  State<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends State<_Carousel> {
  final pc = PageController(viewportFraction: .92);
  int page = 0;
  Timer? t;
  @override
  void initState() {
    super.initState();
    t = Timer.periodic(const Duration(seconds: 7), (_) {
      if (!mounted || widget.items.length < 2 || !pc.hasClients) return;
      pc.animateToPage((page + 1) % widget.items.length, duration: const Duration(milliseconds: 600), curve: Curves.easeInOutCubic);
    });
  }

  @override
  void dispose() {
    t?.cancel();
    pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = (MediaQuery.sizeOf(context).width * .92 * 0.78).clamp(260.0, 420.0);
    return Column(children: [
      const SizedBox(height: 14),
      SizedBox(
        height: h,
        child: PageView.builder(
          controller: pc,
          itemCount: widget.items.length,
          onPageChanged: (i) => setState(() => page = i),
          itemBuilder: (_, i) => Padding(padding: const EdgeInsets.symmetric(horizontal: 5), child: HeroCard(widget.items[i], section: 'carousel')),
        ),
      ),
      if (widget.items.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < widget.items.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == page ? 22 : 7,
                height: 7,
                decoration: BoxDecoration(color: i == page ? Brand.red : Theme.of(context).colorScheme.outline, borderRadius: BorderRadius.circular(4)),
              ),
          ]),
        ),
    ]);
  }
}

class _HeroGrid extends StatelessWidget {
  final List<Article> items;
  const _HeroGrid(this.items);
  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final side = items.skip(1).take(2).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
      child: SizedBox(
        height: 440,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(flex: 3, child: HeroCard(items.first, section: 'herogrid', titleSize: 28)),
          if (side.isNotEmpty) ...[
            const SizedBox(width: 16),
            Expanded(
              flex: 2,
              child: Column(children: [
                for (var i = 0; i < side.length; i++) ...[
                  if (i > 0) const SizedBox(height: 16),
                  Expanded(child: HeroCard(side[i], section: 'herogrid', titleSize: 18)),
                ],
              ]),
            ),
          ],
        ]),
      ),
    );
  }
}

class _MostRead extends StatelessWidget {
  final List<Article> items;
  const _MostRead(this.items);
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      decoration: BoxDecoration(color: cs.surfaceContainerLow, borderRadius: BorderRadius.circular(20), border: Border.all(color: cs.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Row(children: [
            const Icon(Icons.local_fire_department_rounded, color: Brand.red),
            const SizedBox(width: 8),
            Text(tr('most_read', L), style: const TextStyle(fontFamily: 'NotoSerifSinhala', fontSize: 18, fontWeight: FontWeight.w700)),
            const Spacer(),
            Text(tr('this_week', L), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5)),
          ]),
        ),
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const Divider(indent: 16, endIndent: 16),
          _RankRow(items[i], i + 1),
        ],
        const SizedBox(height: 6),
      ]),
    );
  }
}

class _RankRow extends StatelessWidget {
  final Article a;
  final int rank;
  const _RankRow(this.a, this.rank);
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => openArticle(context, a, heroTag: 'img-${a.slug}-rank'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 34,
            child: Text('$rank', style: TextStyle(fontFamily: 'Inter', fontSize: 28, fontWeight: FontWeight.w900, height: 1.1, color: rank <= 3 ? Brand.red : cs.outline)),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, height: 1.5, color: cs.onSurface)),
              const SizedBox(height: 3),
              MetaLine(a, showCat: true),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _VideoStrip extends StatelessWidget {
  final List<Video> items;
  const _VideoStrip(this.items);
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark ? const [Color(0xFF0B1F3A), Color(0xFF071324)] : const [Brand.navy, Color(0xFF14325C)],
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 10),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(color: const Color(0xFFFF0033), borderRadius: BorderRadius.circular(6)),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(tr('latest_videos', L), style: const TextStyle(fontFamily: 'NotoSerifSinhala', fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white))),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Brand.gold),
              onPressed: () => goToTab?.call(1),
              child: Row(mainAxisSize: MainAxisSize.min, children: [Text(tr('see_all', L)), const Icon(Icons.chevron_right_rounded, size: 18)]),
            ),
          ]),
        ),
        SizedBox(
          height: 206,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (_, i) {
              final v = items[i];
              return Theme(
                data: Theme.of(context).copyWith(colorScheme: Theme.of(context).colorScheme.copyWith(onSurface: Colors.white, onSurfaceVariant: Colors.white60)),
                child: VideoCard(v, width: 240, onTap: () => playVideo(context, v.id, title: v.cleanTitle, description: v.description, date: v.published)),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _LankaStrip extends StatelessWidget {
  final LankaToday d;
  const _LankaStrip(this.d);
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget cell(IconData icon, Color color, String label, String value) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: cs.surfaceContainerLow, borderRadius: BorderRadius.circular(14), border: Border.all(color: cs.outlineVariant)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(label, style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant, height: 1.2)),
              Text(value, style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w800, fontSize: 15, color: cs.onSurface, height: 1.25)),
            ]),
          ]),
        );
    final cells = <Widget>[
      for (final (key, t) in d.temps)
        cell(Icons.thermostat_rounded, const Color(0xFFE07A10), () {
          final c = Api.cities.firstWhere((x) => x.$1 == key);
          return L == 'en' ? c.$3 : c.$2;
        }(), '${t.round()}°C'),
      if (d.usd != null) cell(Icons.currency_exchange_rounded, const Color(0xFF0E8A5F), tr('usd_rate', L), 'Rs. ${d.usd!.toStringAsFixed(2)}'),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(tr('lanka_today', L), icon: Icons.wb_sunny_outlined),
      SizedBox(
        height: 58,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: cells.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, i) => cells[i],
        ),
      ),
    ]);
  }
}
