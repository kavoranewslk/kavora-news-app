library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../config.dart';
import '../format.dart';
import '../i18n.dart';
import '../models.dart';
import '../net_image.dart';
import '../state.dart';
import 'actions.dart';
import 'comments.dart';
import 'markdown_view.dart';
import 'video_page.dart';
import 'widgets.dart';

class ArticlePage extends StatefulWidget {
  final String slug;
  final Article? preview;
  final String? heroTag;
  const ArticlePage({super.key, required this.slug, this.preview, this.heroTag});

  static Route<void> route({required String slug, Article? preview, String? heroTag}) => MaterialPageRoute(
        settings: RouteSettings(name: '/news/$slug'),
        builder: (_) => ArticlePage(slug: slug, preview: preview, heroTag: heroTag),
      );

  @override
  State<ArticlePage> createState() => _ArticlePageState();
}

class _ArticlePageState extends State<ArticlePage> {
  Article? a;
  bool loading = true, failed = false;
  List<Article> related = [];
  final scroll = ScrollController();
  final progress = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    a = AppState.I.savedCopy(widget.slug) ?? widget.preview;
    scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    scroll.dispose();
    progress.dispose();
    super.dispose();
  }

  void _onScroll() {
    final m = scroll.position.maxScrollExtent;
    progress.value = m <= 0 ? 0 : (scroll.offset / m).clamp(0, 1);
  }

  Future<void> _load() async {
    try {
      final full = await Api.article(widget.slug);
      if (!mounted) return;
      if (full == null) {
        setState(() {
          loading = false;
          failed = a == null;
        });
        return;
      }
      setState(() {
        a = full;
        loading = false;
      });
      unawaited(AppState.I.addHistory(full));
      final p = AppState.I.prefs;
      if (p.getBool('v-${full.slug}') != true) {
        p.setBool('v-${full.slug}', true);
        unawaited(Api.countView(full.slug));
      }
      final rel = await Api.related(full, AppState.I.newsLang);
      if (mounted) setState(() => related = rel);
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          failed = a == null || a!.body.isEmpty && a!.summary.isEmpty;
        });
      }
    }
  }

  void _textSize() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: AppState.I,
        builder: (ctx, _) {
          final s = AppState.I.textScale;
          return Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 28),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('text_size', L), style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              Row(children: [
                const Text('අ', style: TextStyle(fontSize: 15)),
                Expanded(
                  child: Slider(value: s, min: .85, max: 1.45, divisions: 6, label: '${(s * 100).round()}%', onChanged: AppState.I.setTextScale),
                ),
                const Text('අ', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
              ]),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Theme.of(ctx).colorScheme.surfaceContainer, borderRadius: BorderRadius.circular(12)),
                child: Text(
                  L == 'en' ? 'Kavora News brings you Sri Lanka\'s latest news.' : 'Kavora News ඔබට ශ්‍රී ලංකාවේ නවතම පුවත් ගෙන එයි.',
                  style: TextStyle(fontSize: 17.5 * s, height: 1.7),
                ),
              ),
            ]),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final art = a;
    if (art == null) {
      return Scaffold(
        appBar: AppBar(),
        body: failed
            ? MessageView(icon: Icons.article_outlined, title: tr('not_found', L), body: tr('error_hint', L), action: tr('retry', L), onAction: () {
                setState(() {
                  failed = false;
                  loading = true;
                });
                _load();
              })
            : const Center(child: CircularProgressIndicator()),
      );
    }
    final wide = isWide(context);
    final w = MediaQuery.sizeOf(context).width;
    final heroH = wide ? 0.0 : (w * 9 / 16).clamp(200.0, 420.0);
    final tag = widget.heroTag ?? 'img-${art.slug}-page';

    final actions = <Widget>[
      ListenableBuilder(
        listenable: AppState.I,
        builder: (ctx, _) {
          final saved = AppState.I.isSaved(art.slug);
          return IconButton(
            tooltip: tr('save', L),
            icon: Icon(saved ? Icons.bookmark_rounded : Icons.bookmark_add_outlined),
            onPressed: () async {
              final was = saved;
              await AppState.I.toggleSave(art);
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(content: Text(tr(was ? 'removed' : 'saved_ok', L)), duration: const Duration(seconds: 2)));
              }
            },
          );
        },
      ),
      Builder(builder: (ctx) => IconButton(tooltip: tr('share', L), icon: const Icon(Icons.share_rounded), onPressed: () => shareArticle(ctx, art))),
      PopupMenuButton<String>(
        icon: Icon(Icons.more_vert_rounded, color: (!wide && art.image.isNotEmpty) ? Colors.white : null),
        onSelected: (v) {
          if (v == 'size') _textSize();
          if (v == 'open') openExternal(art.url);
          if (v == 'copy') copyText(context, art.url);
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'size', child: ListTile(leading: const Icon(Icons.format_size_rounded), title: Text(tr('text_size', L)))),
          PopupMenuItem(value: 'copy', child: ListTile(leading: const Icon(Icons.link_rounded), title: Text(tr('copy_link', L)))),
          PopupMenuItem(value: 'open', child: ListTile(leading: const Icon(Icons.open_in_browser_rounded), title: Text(tr('open_browser', L)))),
        ],
      ),
    ];

    final body = _content(context, art, wide, tag);

    return Scaffold(
      body: Stack(children: [
        CustomScrollView(
          controller: scroll,
          slivers: [
            if (!wide)
              SliverAppBar(
                pinned: true,
                expandedHeight: art.image.isEmpty ? null : heroH,
                backgroundColor: cs.surface,
                foregroundColor: cs.onSurface,
                actionsIconTheme: art.image.isEmpty ? null : const IconThemeData(color: Colors.white, size: 21),
                actions: art.image.isEmpty ? actions : [for (final w in actions) _circ(w), const SizedBox(width: 6)],
                leading: art.image.isEmpty ? null : const _CircleBack(),
                flexibleSpace: art.image.isEmpty
                    ? null
                    : FlexibleSpaceBar(
                        collapseMode: CollapseMode.parallax,
                        background: Stack(fit: StackFit.expand, children: [
                          Hero(tag: tag, child: NetImage(art.image, decodeWidth: 1400)),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.center, colors: [Color(0x99000000), Color(0x00000000)]),
                            ),
                          ),
                        ]),
                      ),
              )
            else
              SliverAppBar(pinned: true, title: const KLogo(height: 26), actions: actions),
            SliverToBoxAdapter(child: body),
          ],
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight - 2.5,
          left: 0,
          right: 0,
          child: ValueListenableBuilder<double>(
            valueListenable: progress,
            builder: (_, v, _) => v <= 0.01 ? const SizedBox.shrink() : LinearProgressIndicator(value: v, minHeight: 2.5, backgroundColor: Colors.transparent, color: Brand.red),
          ),
        ),
      ]),
    );
  }

  Widget _content(BuildContext context, Article art, bool wide, String tag) {
    final cs = Theme.of(context).colorScheme;
    final scale = AppState.I.textScale;
    return Constrained(
      max: 760,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, wide ? 24 : 18, 20, 40),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CatTag(art.category),
            if (art.breaking) ...[const SizedBox(width: 8), const BreakingTag()],
          ]),
          const SizedBox(height: 12),
          SelectableText(art.title,
              style: TextStyle(fontFamily: 'NotoSerifSinhala', fontSize: (wide ? 32 : 25) * (0.9 + scale * 0.1), fontWeight: FontWeight.w800, height: 1.42, color: cs.onSurface)),
          if (art.summary.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(art.summary, style: TextStyle(fontSize: 17 * scale, height: 1.7, color: cs.onSurfaceVariant, fontWeight: FontWeight.w500)),
          ],
          const SizedBox(height: 16),
          _byline(context, art),
          if (wide && art.image.isNotEmpty) ...[
            const SizedBox(height: 20),
            ClipRRect(borderRadius: BorderRadius.circular(16), child: AspectRatio(aspectRatio: 16 / 9, child: Hero(tag: tag, child: NetImage(art.image, decodeWidth: 1600)))),
          ],
          if (art.imageCaption.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                Icon(Icons.photo_camera_outlined, size: 15, color: cs.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(child: Text(art.imageCaption, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant, fontStyle: FontStyle.italic))),
              ]),
            ),
          const SizedBox(height: 18),
          const Divider(),
          const SizedBox(height: 18),
          if (art.youtubeId.isNotEmpty) ...[
            _video(context, art),
            const SizedBox(height: 22),
          ],
          if (art.body.isNotEmpty)
            SelectionArea(child: MarkdownView(art.body, scale: scale, onLink: (h) => handleLink(context, h)))
          else if (loading)
            const Column(children: [
              Skeleton(height: 16),
              SizedBox(height: 12),
              Skeleton(height: 16),
              SizedBox(height: 12),
              Skeleton(height: 16, width: 220),
            ])
          else if (art.summary.isNotEmpty)
            Text(art.summary, style: TextStyle(fontSize: 17.5 * scale, height: 1.85)),
          const SizedBox(height: 12),
          _shareBar(context, art),
          if (related.isNotEmpty) ...[
            const SizedBox(height: 26),
            Row(children: [
              Container(width: 4, height: 20, decoration: BoxDecoration(color: Brand.red, borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 10),
              Text(tr('related', L), style: const TextStyle(fontFamily: 'NotoSerifSinhala', fontSize: 19, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 6),
            for (final r in related) _RelatedTile(r),
          ],
          const SizedBox(height: 26),
          CommentsSection(art.slug),
        ]),
      ),
    );
  }

  Widget _byline(BuildContext context, Article art) {
    final cs = Theme.of(context).colorScheme;
    return Row(children: [
      Container(
        width: 40,
        height: 40,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(color: cs.surfaceContainerLow, shape: BoxShape.circle, border: Border.all(color: cs.outlineVariant)),
        child: Image.asset('assets/brand/icon.png'),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(art.author, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          const SizedBox(height: 1),
          Text(
            [longDate(art.published, L), '${art.readMinutes} ${tr('min_read', L)}', if (art.views > 0) '${compactCount(art.views)} ${tr('views', L)}'].join('  ·  '),
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            maxLines: 2,
          ),
        ]),
      ),
    ]);
  }

  Widget _video(BuildContext context, Article art) {
    if (inAppVideo) {
      return ClipRRect(borderRadius: BorderRadius.circular(14), child: _LazyEmbed(art.youtubeId, thumb: 'https://i.ytimg.com/vi/${art.youtubeId}/hqdefault.jpg'));
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Material(
          color: Colors.black,
          child: InkWell(
            onTap: () => playVideo(context, art.youtubeId),
            child: Stack(fit: StackFit.expand, children: [
              NetImage('https://i.ytimg.com/vi/${art.youtubeId}/hqdefault.jpg'),
              Container(color: Colors.black26),
              Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 70,
                    height: 50,
                    decoration: BoxDecoration(color: const Color(0xFFFF0033), borderRadius: BorderRadius.circular(14)),
                    child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 38),
                  ),
                  const SizedBox(height: 10),
                  Text(tr('watch_youtube', L), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 8)])),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _shareBar(BuildContext context, Article art) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: cs.surfaceContainerLow, borderRadius: BorderRadius.circular(16), border: Border.all(color: cs.outlineVariant)),
      child: Row(children: [
        Expanded(
          child: Text(L == 'en' ? 'Found this useful? Share it.' : 'මේ පුවත වැදගත් නම් බෙදාගන්න',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
        ),
        Builder(
          builder: (ctx) => FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
            onPressed: () => shareArticle(ctx, art),
            icon: const Icon(Icons.share_rounded, size: 18),
            label: Text(tr('share', L)),
          ),
        ),
        const SizedBox(width: 6),
        IconButton.outlined(tooltip: tr('copy_link', L), onPressed: () => copyText(context, art.url), icon: const Icon(Icons.link_rounded)),
      ]),
    );
  }
}

class _RelatedTile extends StatelessWidget {
  final Article a;
  const _RelatedTile(this.a);
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => Navigator.of(context).pushReplacement(ArticlePage.route(slug: a.slug, preview: a, heroTag: 'img-${a.slug}-related')),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Hero(tag: 'img-${a.slug}-related', child: NetImage(a.image, width: 92, height: 66, radius: BorderRadius.circular(10))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, height: 1.5, color: cs.onSurface)),
              const SizedBox(height: 4),
              MetaLine(a),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Shows the thumbnail first; the WebView player loads only when tapped.
class _LazyEmbed extends StatefulWidget {
  final String id, thumb;
  const _LazyEmbed(this.id, {required this.thumb});
  @override
  State<_LazyEmbed> createState() => _LazyEmbedState();
}

class _LazyEmbedState extends State<_LazyEmbed> {
  bool play = false;
  @override
  Widget build(BuildContext context) {
    if (play) return YouTubeEmbed(widget.id);
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Material(
        color: Colors.black,
        child: InkWell(
          onTap: () => setState(() => play = true),
          child: Stack(fit: StackFit.expand, children: [
            NetImage(widget.thumb),
            Container(color: Colors.black26),
            Center(
              child: Container(
                width: 70,
                height: 50,
                decoration: BoxDecoration(color: const Color(0xFFFF0033), borderRadius: BorderRadius.circular(14)),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 38),
              ),
            ),
            Positioned(
              left: 12,
              bottom: 10,
              child: Text(tr('watch_video', L), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 8)])),
            ),
          ]),
        ),
      ),
    );
  }
}

Widget _circ(Widget w) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
      child: DecoratedBox(
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), shape: BoxShape.circle),
        child: IconButtonTheme(
          data: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(40, 40), padding: EdgeInsets.zero)),
          child: w,
        ),
      ),
    );

class _CircleBack extends StatelessWidget {
  const _CircleBack();
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(8),
        child: Material(
          color: Colors.black.withValues(alpha: .35),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => Navigator.of(context).maybePop(),
            child: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 22),
          ),
        ),
      );
}
