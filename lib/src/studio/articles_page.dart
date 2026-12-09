/// Studio → Articles: filter, search, edit, unpublish, delete.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../config.dart';
import '../format.dart';
import '../state.dart';
import '../ui/actions.dart';
import '../net_image.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'editor_page.dart';
import 'strings.dart';
import 'studio_api.dart';

class ArticlesPage extends StatefulWidget {
  const ArticlesPage({super.key});
  @override
  State<ArticlesPage> createState() => ArticlesPageState();
}

class ArticlesPageState extends State<ArticlesPage> {
  PubState? filter;
  final _q = TextEditingController();
  Timer? _debounce;
  List<StudioArticle> items = [];
  bool loading = true, more = false, loadingMore = false;
  String? error;
  static const _page = 30;

  /// Only editors and admins may delete (mirrors the RLS policy).
  bool get canDelete => const ['admin', 'editor'].contains(Account.I.role) || Account.I.isAdmin;

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> reload() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await Studio.articles(state: filter, query: _q.text, limit: _page);
      if (!mounted) return;
      setState(() {
        items = r;
        more = r.length == _page;
      });
    } catch (e) {
      if (mounted) setState(() => error = errText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _more() async {
    if (loadingMore) return;
    setState(() => loadingMore = true);
    try {
      final r = await Studio.articles(state: filter, query: _q.text, offset: items.length, limit: _page);
      if (!mounted) return;
      setState(() {
        items.addAll(r);
        more = r.length == _page;
      });
    } catch (e) {
      if (mounted) snack(context, errText(e));
    } finally {
      if (mounted) setState(() => loadingMore = false);
    }
  }

  Future<void> _open(StudioArticle a) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => EditorPage(article: a)));
    if (changed == true) reload();
  }

  Future<void> _unpublish(StudioArticle a) async {
    try {
      await Studio.save(a.copyWith(publishedAt: () => null), publish: false, original: a);
      if (!mounted) return;
      snack(context, st('st_unpublished'));
      reload();
      unawaited(Studio.rebuild().catchError((_) {}));
    } catch (e) {
      if (mounted) snack(context, errText(e));
    }
  }

  Future<void> _delete(StudioArticle a) async {
    if (!canDelete) return snack(context, st('st_delete_role'));
    final ok = await confirm(context, title: st('st_delete_article'), body: '"${a.title}"\n\n${st('st_delete_article_body')}', ok: st('delete'));
    if (!ok || !mounted) return;
    final i = items.indexOf(a);
    setState(() => items.remove(a));
    try {
      await Studio.deleteArticle(a.id);
      if (!mounted) return;
      snack(context, st('st_deleted'));
      if (a.status == 'published') unawaited(Studio.rebuild().catchError((_) {}));
    } catch (e) {
      if (!mounted) return;
      setState(() => items.insert(i < 0 ? 0 : i, a));
      snack(context, errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final filters = <(PubState?, String)>[
      (null, st('st_all')),
      (PubState.draft, st('st_drafts')),
      (PubState.scheduled, st('st_scheduled')),
      (PubState.published, st('st_published')),
    ];
    return Constrained(
      max: 1000,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: TextField(
              controller: _q,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: st('st_search'),
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _q.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _q.clear();
                          reload();
                        },
                      ),
                isDense: true,
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(99), borderSide: BorderSide.none),
              ),
              onChanged: (_) {
                setState(() {});
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 400), reload);
              },
              onSubmitted: (_) => reload(),
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                for (final f in filters)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text(f.$2),
                      selected: filter == f.$1,
                      onSelected: (_) {
                        setState(() => filter = f.$1);
                        reload();
                      },
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: reload,
              child: loading
                  ? ListView(
                      children: const [
                        SizedBox(height: 120),
                        Center(child: CircularProgressIndicator()),
                      ],
                    )
                  : error != null
                  ? ListView(
                      children: [
                        const SizedBox(height: 60),
                        MessageView(icon: Icons.error_outline_rounded, title: error!, action: st('retry'), onAction: reload),
                      ],
                    )
                  : items.isEmpty
                  ? ListView(
                      children: [
                        const SizedBox(height: 60),
                        MessageView(icon: Icons.article_outlined, title: st('st_no_articles')),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 100),
                      itemCount: items.length + (more ? 1 : 0),
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (c, i) {
                        if (i == items.length) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: loadingMore ? const CircularProgressIndicator() : OutlinedButton(onPressed: _more, child: Text(st('load_more'))),
                            ),
                          );
                        }
                        return _tile(items[i], cs);
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(StudioArticle a, ColorScheme cs) {
    final state = a.state;
    final cat = catOf(a.category);
    final when = switch (state) {
      PubState.scheduled => slDateTime(a.publishedAt!),
      PubState.published => timeAgo(a.publishedAt ?? DateTime.now(), L),
      PubState.draft => timeAgo(a.updatedAt ?? DateTime.now(), L),
    };
    return StudioCard(
      child: InkWell(
        onTap: () => _open(a),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 84,
                  height: 60,
                  child: a.imageUrl.isNotEmpty
                      ? NetImage(a.imageUrl, decodeWidth: 200)
                      : Container(
                          color: cat.color.withValues(alpha: .15),
                          child: Icon(cat.icon, color: cat.color),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.title.isEmpty ? '—' : a.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, height: 1.3),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        statePill(state),
                        if (a.breaking) const Pill('BREAKING', Brand.red),
                        if (a.featured) const Pill('★', Brand.gold),
                        if (a.youtubeId != null) const Icon(Icons.smart_display_rounded, size: 15, color: Color(0xFFFF0033)),
                        Text(
                          '${cat.label(L)} · ${a.lang.toUpperCase()} · $when${state == PubState.published ? ' · ${compactCount(a.views)} ${st('views')}' : ''}',
                          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (v) => switch (v) {
                  'edit' => _open(a),
                  'view' => openExternal('${K.site}/news/${a.slug}'),
                  'unpublish' => _unpublish(a),
                  'delete' => _delete(a),
                  _ => null,
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'edit', child: Text(st('st_edit'))),
                  if (state == PubState.published) PopupMenuItem(value: 'view', child: Text(st('st_view_site'))),
                  if (state != PubState.draft) PopupMenuItem(value: 'unpublish', child: Text(st('st_unpublish'))),
                  if (canDelete)
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(st('delete'), style: TextStyle(color: cs.error)),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
