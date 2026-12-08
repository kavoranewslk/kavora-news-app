library;

import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../i18n.dart';
import '../state.dart';
import 'widgets.dart';

class CategoryPage extends StatefulWidget {
  final String category;
  const CategoryPage(this.category, {super.key});
  @override
  State<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<CategoryPage> {
  late final Feed feed = Feed.of(AppState.I.newsLang, widget.category)..load();
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      if (scroll.position.pixels > scroll.position.maxScrollExtent - 800) feed.more();
    });
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = catOf(widget.category);
    return Scaffold(
      body: ListenableBuilder(
        listenable: feed,
        builder: (context, _) => RefreshIndicator(
          color: Brand.red,
          onRefresh: () => feed.load(force: true),
          child: CustomScrollView(controller: scroll, slivers: [
            SliverAppBar.large(
              pinned: true,
              title: Row(children: [Icon(c.icon, color: c.color), const SizedBox(width: 10), Text(c.label(L))]),
            ),
            if (feed.offline) const SliverToBoxAdapter(child: OfflineBar()),
            if (feed.items.isEmpty && feed.loading)
              SliverList.list(children: [for (var i = 0; i < 6; i++) const TileSkeleton()])
            else if (feed.items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: feed.error != null
                    ? MessageView(icon: Icons.wifi_off_rounded, title: tr('error_load', L), action: tr('retry', L), onAction: () => feed.load(force: true))
                    : MessageView(icon: c.icon, title: tr('empty', L)),
              )
            else
              SliverList.separated(
                itemCount: feed.items.length,
                itemBuilder: (_, i) => Constrained(max: 860, child: ArticleTile(feed.items[i], section: 'cat')),
                separatorBuilder: (_, _) => const Constrained(max: 860, child: Divider(indent: 16, endIndent: 16)),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Center(child: feed.loadingMore ? const CircularProgressIndicator(strokeWidth: 2.5) : const SizedBox.shrink()),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
