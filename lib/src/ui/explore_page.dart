library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../config.dart';
import '../i18n.dart';
import '../models.dart';
import '../state.dart';
import 'category_page.dart';
import 'widgets.dart';

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});
  @override
  State<ExplorePage> createState() => ExplorePageState();
}

class ExplorePageState extends State<ExplorePage> {
  final ctrl = TextEditingController();
  final focus = FocusNode();
  Timer? debounce;
  String query = '';
  bool searching = false;
  List<Article>? results;
  List<Article> trending = [];

  @override
  void initState() {
    super.initState();
    Api.popular(AppState.I.newsLang).then((v) {
      if (mounted) setState(() => trending = v);
    }).catchError((_) {});
  }

  void focusSearch() => focus.requestFocus();

  @override
  void dispose() {
    debounce?.cancel();
    ctrl.dispose();
    focus.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 380), () => _search(v));
  }

  Future<void> _search(String v) async {
    final q = v.trim();
    setState(() {
      query = q;
      if (q.length < 2) {
        results = null;
        searching = false;
      } else {
        searching = true;
      }
    });
    if (q.length < 2) return;
    try {
      final r = await Api.search(q, AppState.I.newsLang);
      if (mounted && q == query) {
        setState(() {
          results = r;
          searching = false;
        });
      }
    } catch (_) {
      if (mounted && q == query) {
        setState(() {
          results = const [];
          searching = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final w = MediaQuery.sizeOf(context).width.clamp(0, kMaxContent);
    final cols = w >= 1000 ? 4 : w >= 600 ? 3 : 2;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: Constrained(
          max: 900,
          child: TextField(
            controller: ctrl,
            focusNode: focus,
            onChanged: _onChanged,
            onSubmitted: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: tr('search_hint', L),
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        ctrl.clear();
                        _search('');
                      },
                    ),
              filled: true,
              fillColor: cs.surfaceContainer,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
        ),
      ),
      body: results != null || searching
          ? _results(context)
          : ListView(children: [
              Constrained(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SectionHeader(tr('categories', L)),
                  GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    crossAxisCount: cols,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.9,
                    children: [for (final c in categories) _CatTile(c)],
                  ),
                  if (trending.isNotEmpty) ...[
                    SectionHeader(tr('trending', L), icon: Icons.trending_up_rounded),
                    for (var i = 0; i < trending.length; i++) ArticleTile(trending[i], section: 'trend', rank: i + 1),
                  ],
                  const SizedBox(height: 30),
                ]),
              ),
            ]),
    );
  }

  Widget _results(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (searching) return const Center(child: CircularProgressIndicator());
    final r = results ?? [];
    if (r.isEmpty) return MessageView(icon: Icons.search_off_rounded, title: tr('no_results', L), body: '"$query"');
    return ListView.separated(
      itemCount: r.length + 1,
      separatorBuilder: (_, i) => i == 0 ? const SizedBox.shrink() : const Constrained(max: 860, child: Divider(indent: 16, endIndent: 16)),
      itemBuilder: (_, i) => i == 0
          ? Constrained(
              max: 860,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Text('${r.length} ${tr('results', L)}', style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              ),
            )
          : Constrained(max: 860, child: ArticleTile(r[i - 1], section: 'search')),
    );
  }
}

class _CatTile extends StatelessWidget {
  final Cat c;
  const _CatTile(this.c);
  @override
  Widget build(BuildContext context) => Material(
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [c.color, Color.lerp(c.color, Colors.black, .28)!], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CategoryPage(c.key))),
            child: Stack(children: [
              Positioned(right: -10, bottom: -14, child: Icon(c.icon, size: 74, color: Colors.white.withValues(alpha: .16))),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Icon(c.icon, color: Colors.white, size: 24),
                  Text(c.label(L), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                ]),
              ),
            ]),
          ),
        ),
      );
}
