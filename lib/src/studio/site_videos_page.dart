/// Studio → videos shown on the website/app (the `videos` table).
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../format.dart';
import '../state.dart';
import '../ui/actions.dart';
import '../net_image.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'strings.dart';
import 'studio_api.dart';

class SiteVideosPage extends StatefulWidget {
  const SiteVideosPage({super.key});
  @override
  State<SiteVideosPage> createState() => _SiteVideosPageState();
}

class _SiteVideosPageState extends State<SiteVideosPage> {
  List<Map<String, dynamic>> items = [];
  bool loading = true, importing = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await Studio.siteVideos();
      if (mounted) setState(() => items = r);
    } catch (e) {
      if (mounted) setState(() => error = errText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _import() async {
    setState(() => importing = true);
    try {
      final r = await Studio.importChannelVideos();
      if (!mounted) return;
      snack(context, '${r['added'] ?? 0} ${st('st_imported')} (${r['found'] ?? 0})');
      await _load();
    } catch (e) {
      if (mounted) snack(context, errText(e));
    } finally {
      if (mounted) setState(() => importing = false);
    }
  }

  Future<void> _toggle(Map<String, dynamic> v, String field) async {
    final old = v[field] == true;
    setState(() => v[field] = !old);
    try {
      await Studio.setSiteVideo('${v['id']}', visible: field == 'visible' ? !old : null, featured: field == 'featured' ? !old : null);
    } catch (e) {
      if (!mounted) return;
      setState(() => v[field] = old);
      snack(context, errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: _load,
      child: Constrained(
        max: 1000,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
          children: [
            SectionTitle(
              st('st_site_videos'),
              trailing: FilledButton.tonalIcon(
                onPressed: importing ? null : _import,
                icon: importing ? const BusyIcon(size: 16) : const Icon(Icons.download_rounded, size: 18),
                label: Text(st('st_import')),
              ),
            ),
            if (loading)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (error != null)
              MessageView(icon: Icons.error_outline_rounded, title: error!, action: st('retry'), onAction: _load)
            else if (items.isEmpty)
              MessageView(icon: Icons.video_library_outlined, title: st('st_no_videos'))
            else
              for (final v in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: StudioCard(
                    child: Opacity(
                      opacity: v['visible'] == false ? .55 : 1,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox(
                                width: 112,
                                height: 63,
                                child: NetImage(
                                  '${(v['thumbnail'] ?? '').toString().isEmpty ? ytThumb('${v['youtube_id']}') : v['thumbnail']}',
                                  decodeWidth: 240,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${v['title']}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, height: 1.3),
                                  ),
                                  const SizedBox(height: 5),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      if (v['visible'] == false) Pill(st('st_hidden'), cDraft, icon: Icons.visibility_off_rounded),
                                      if (v['featured'] == true) const Pill('★', Brand.gold),
                                      Text(
                                        timeAgo(DateTime.tryParse('${v['published_at']}') ?? DateTime.now(), L),
                                        style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            PopupMenuButton<String>(
                              onSelected: (a) async {
                                switch (a) {
                                  case 'visible':
                                  case 'featured':
                                    await _toggle(v, a);
                                  case 'link':
                                    await linkVideoToArticle(context, '${v['youtube_id']}');
                                  case 'open':
                                    await openExternal('https://youtu.be/${v['youtube_id']}');
                                }
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(value: 'visible', child: Text(st(v['visible'] == false ? 'st_show' : 'st_hide'))),
                                PopupMenuItem(value: 'featured', child: Text(st(v['featured'] == true ? 'st_unfeature' : 'st_feature'))),
                                PopupMenuItem(value: 'link', child: Text(st('st_link_article'))),
                                PopupMenuItem(value: 'open', child: Text(st('yt_open'))),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Picks a published article and sets its `youtube_id` to [youtubeId].
Future<void> linkVideoToArticle(BuildContext context, String youtubeId) async {
  final a = await showModalBottomSheet<StudioArticle>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => const _ArticlePicker(),
  );
  if (a == null || !context.mounted) return;
  try {
    await Studio.linkVideo(a.id, youtubeId);
    if (context.mounted) snack(context, st('st_linked'));
    unawaited(Studio.rebuild().catchError((_) {}));
  } catch (e) {
    if (context.mounted) snack(context, errText(e));
  }
}

class _ArticlePicker extends StatefulWidget {
  const _ArticlePicker();
  @override
  State<_ArticlePicker> createState() => _ArticlePickerState();
}

class _ArticlePickerState extends State<_ArticlePicker> {
  List<StudioArticle>? items;
  Timer? _t;
  String? error;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _search(String q) async {
    try {
      final r = await Studio.linkCandidates(query: q);
      if (mounted) setState(() => items = r);
    } catch (e) {
      if (mounted) setState(() => error = errText(e));
    }
  }

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: .75,
    builder: (c, sc) => Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            autofocus: false,
            decoration: InputDecoration(
              hintText: st('st_search'),
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              border: const OutlineInputBorder(),
            ),
            onChanged: (q) {
              _t?.cancel();
              _t = Timer(const Duration(milliseconds: 350), () => _search(q));
            },
          ),
        ),
        Expanded(
          child: error != null
              ? MessageView(icon: Icons.error_outline_rounded, title: error!)
              : items == null
              ? const Center(child: CircularProgressIndicator())
              : ListView.builder(
                  controller: sc,
                  itemCount: items!.length,
                  itemBuilder: (c, i) {
                    final a = items![i];
                    return ListTile(
                      leading: a.youtubeId != null ? const Icon(Icons.smart_display_rounded, color: Color(0xFFFF0033)) : const Icon(Icons.article_outlined),
                      title: Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${a.lang.toUpperCase()} · ${timeAgo(a.publishedAt ?? DateTime.now(), L)}'),
                      onTap: () => Navigator.pop(context, a),
                    );
                  },
                ),
        ),
      ],
    ),
  );
}
