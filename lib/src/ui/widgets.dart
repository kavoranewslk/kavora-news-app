library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../format.dart';
import '../i18n.dart';
import '../models.dart';
import '../net_image.dart';
import '../state.dart';
import 'article_page.dart';

const kMaxContent = 1180.0;

bool isWide(BuildContext c) => MediaQuery.sizeOf(c).width >= 840;

class KLogo extends StatelessWidget {
  final double height;
  final bool? onDark;
  const KLogo({super.key, this.height = 30, this.onDark});
  @override
  Widget build(BuildContext context) {
    final dark = onDark ?? Theme.of(context).brightness == Brightness.dark;
    return Image.asset(dark ? 'assets/brand/logo-dark.png' : 'assets/brand/logo-light.png',
        height: height, fit: BoxFit.contain, filterQuality: FilterQuality.medium, semanticLabel: 'Kavora News');
  }
}

/// Centers content and caps its width on large screens.
class Constrained extends StatelessWidget {
  final Widget child;
  final double max;
  const Constrained({super.key, required this.child, this.max = kMaxContent});
  @override
  Widget build(BuildContext context) =>
      Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: max), child: child));
}

void openArticle(BuildContext context, Article a, {String? heroTag}) {
  Navigator.of(context).push(ArticlePage.route(slug: a.slug, preview: a, heroTag: heroTag));
}

class CatTag extends StatelessWidget {
  final String category;
  final bool solid;
  const CatTag(this.category, {super.key, this.solid = false});
  @override
  Widget build(BuildContext context) {
    final c = catOf(category);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = solid ? Colors.white : (dark ? Color.lerp(c.color, Colors.white, .35)! : c.color);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 3),
      decoration: BoxDecoration(
        color: solid ? c.color : c.color.withValues(alpha: dark ? .20 : .10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(c.label(L), style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.35)),
    );
  }
}

class BreakingTag extends StatelessWidget {
  const BreakingTag({super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(7, 2, 8, 3),
        decoration: BoxDecoration(color: Brand.red, borderRadius: BorderRadius.circular(6)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.bolt_rounded, size: 13, color: Brand.gold),
          const SizedBox(width: 2),
          Text(tr('breaking', L), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, height: 1.35)),
        ]),
      );
}

class MetaLine extends StatelessWidget {
  final Article a;
  final bool showCat;
  final Color? color;
  const MetaLine(this.a, {super.key, this.showCat = false, this.color});
  @override
  Widget build(BuildContext context) {
    final st = TextStyle(fontSize: 12, color: color ?? Theme.of(context).colorScheme.onSurfaceVariant, height: 1.3);
    return Row(children: [
      if (showCat) ...[CatTag(a.category), const SizedBox(width: 8)],
      Flexible(child: Text(timeAgo(a.published, L), style: st, maxLines: 1, overflow: TextOverflow.ellipsis)),
      if (a.youtubeId.isNotEmpty) ...[
        const SizedBox(width: 8),
        Icon(Icons.play_circle_fill_rounded, size: 15, color: color ?? Brand.red),
      ],
    ]);
  }
}

/// Compact list row: text left, thumbnail right.
class ArticleTile extends StatelessWidget {
  final Article a;
  final String section;
  final int? rank;
  const ArticleTile(this.a, {super.key, this.section = 'list', this.rank});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tag = 'img-${a.slug}-$section';
    return InkWell(
      onTap: () => openArticle(context, a, heroTag: tag),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (rank != null)
            Padding(
              padding: const EdgeInsets.only(right: 12, top: 2),
              child: Text('$rank',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 30, fontWeight: FontWeight.w900, height: 1, color: Brand.red.withValues(alpha: .85))),
            ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                CatTag(a.category),
                if (a.breaking) ...[const SizedBox(width: 6), const BreakingTag()],
              ]),
              const SizedBox(height: 7),
              Text(a.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: 'NotoSerifSinhala', fontWeight: FontWeight.w700, fontSize: 15.5, height: 1.5, color: cs.onSurface)),
              const SizedBox(height: 6),
              MetaLine(a),
            ]),
          ),
          const SizedBox(width: 14),
          Hero(
            tag: tag,
            child: NetImage(a.image, width: 108, height: 80, radius: BorderRadius.circular(12)),
          ),
        ]),
      ),
    );
  }
}

/// Vertical card for grids (desktop / tablets) and horizontal strips.
class ArticleCard extends StatelessWidget {
  final Article a;
  final String section;
  final bool large;
  const ArticleCard(this.a, {super.key, this.section = 'grid', this.large = false});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tag = 'img-${a.slug}-$section';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openArticle(context, a, heroTag: tag),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(fit: StackFit.expand, children: [
              Hero(tag: tag, child: NetImage(a.image)),
              if (a.youtubeId.isNotEmpty)
                const Positioned(right: 10, bottom: 10, child: _PlayBadge()),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [CatTag(a.category), if (a.breaking) ...[const SizedBox(width: 6), const BreakingTag()]]),
              const SizedBox(height: 8),
              Text(a.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: 'NotoSerifSinhala', fontWeight: FontWeight.w700, fontSize: large ? 19 : 15.5, height: 1.5, color: cs.onSurface)),
              if (large && a.summary.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(a.summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 14, height: 1.55)),
              ],
              const SizedBox(height: 8),
              MetaLine(a),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _PlayBadge extends StatelessWidget {
  const _PlayBadge();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), shape: BoxShape.circle),
        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20),
      );
}

/// Big image card with headline over a gradient (featured carousel).
class HeroCard extends StatelessWidget {
  final Article a;
  final String section;
  final double titleSize;
  const HeroCard(this.a, {super.key, this.section = 'hero', this.titleSize = 21});
  @override
  Widget build(BuildContext context) {
    final tag = 'img-${a.slug}-$section';
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Material(
        color: Brand.navy,
        child: InkWell(
          onTap: () => openArticle(context, a, heroTag: tag),
          child: Stack(fit: StackFit.expand, children: [
            Hero(tag: tag, child: NetImage(a.image, decodeWidth: 1200)),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, .38, 1],
                  colors: [Color(0x00000000), Color(0x22050B16), Color(0xF2050B16)],
                ),
              ),
            ),
            if (a.youtubeId.isNotEmpty) const Positioned(top: 14, right: 14, child: _PlayBadge()),
            Positioned(
              left: 18,
              right: 18,
              bottom: 18,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [CatTag(a.category, solid: true), if (a.breaking) ...[const SizedBox(width: 6), const BreakingTag()]]),
                const SizedBox(height: 10),
                Text(a.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontFamily: 'NotoSerifSinhala',
                        fontWeight: FontWeight.w700,
                        fontSize: titleSize,
                        height: 1.45,
                        color: Colors.white,
                        shadows: const [Shadow(blurRadius: 12, color: Colors.black54)])),
                const SizedBox(height: 8),
                MetaLine(a, color: Colors.white70),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final IconData? icon;
  const SectionHeader(this.title, {super.key, this.action, this.onAction, this.icon});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 8, 8),
      child: Row(children: [
        Container(width: 4, height: 20, decoration: BoxDecoration(color: Brand.red, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 10),
        if (icon != null) ...[Icon(icon, size: 20, color: cs.onSurface), const SizedBox(width: 6)],
        Expanded(
            child: Text(title,
                style: TextStyle(fontFamily: 'NotoSerifSinhala', fontSize: 18.5, fontWeight: FontWeight.w700, color: cs.onSurface, height: 1.3))),
        if (action != null)
          TextButton(
            onPressed: onAction,
            child: Row(mainAxisSize: MainAxisSize.min, children: [Text(action!), const Icon(Icons.chevron_right_rounded, size: 18)]),
          ),
      ]),
    );
  }
}

/// Cycles breaking headlines with a slide-up animation.
class BreakingTicker extends StatefulWidget {
  final List<Article> items;
  const BreakingTicker(this.items, {super.key});
  @override
  State<BreakingTicker> createState() => _BreakingTickerState();
}

class _BreakingTickerState extends State<BreakingTicker> {
  int i = 0;
  Timer? t;
  @override
  void initState() {
    super.initState();
    t = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && widget.items.length > 1) setState(() => i = (i + 1) % widget.items.length);
    });
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final a = widget.items[i % widget.items.length];
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: dark ? const Color(0xFF2A0B12) : const Color(0xFFFFF1F3),
      child: InkWell(
        onTap: () => openArticle(context, a, heroTag: 'img-${a.slug}-ticker'),
        child: SizedBox(
          height: 44,
          child: Row(children: [
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              color: Brand.red,
              alignment: Alignment.center,
              child: Row(children: [
                const _Pulse(),
                const SizedBox(width: 7),
                Text(tr('breaking', L), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
              ]),
            ),
            CustomPaint(size: const Size(10, 44), painter: _Notch(Brand.red)),
            const SizedBox(width: 6),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 450),
                transitionBuilder: (c, anim) => ClipRect(
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
                    child: FadeTransition(opacity: anim, child: c),
                  ),
                ),
                child: Align(
                  key: ValueKey(a.slug),
                  alignment: Alignment.centerLeft,
                  child: Text(a.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: dark ? const Color(0xFFFFD9DE) : const Color(0xFF7A0A1C))),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: dark ? const Color(0xFFFFB3BE) : Brand.red),
            const SizedBox(width: 6),
          ]),
        ),
      ),
    );
  }
}

class _Notch extends CustomPainter {
  final Color c;
  _Notch(this.c);
  @override
  void paint(Canvas canvas, Size s) {
    final p = Path()
      ..moveTo(0, 0)
      ..lineTo(s.width, s.height / 2)
      ..lineTo(0, s.height)
      ..close();
    canvas.drawPath(p, Paint()..color = c);
  }

  @override
  bool shouldRepaint(_Notch o) => o.c != c;
}

class _Pulse extends StatefulWidget {
  const _Pulse();
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 12,
        height: 12,
        child: AnimatedBuilder(
          animation: c,
          builder: (_, _) => Stack(alignment: Alignment.center, children: [
            Container(
              width: 6 + 6 * c.value,
              height: 6 + 6 * c.value,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: (1 - c.value) * .6)),
            ),
            Container(width: 6, height: 6, decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white)),
          ]),
        ),
      );
}

/// Animated skeleton block.
class Skeleton extends StatefulWidget {
  final double? width, height;
  final double radius;
  const Skeleton({super.key, this.width, this.height, this.radius = 10});
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? const Color(0xFF182335) : const Color(0xFFE4E8EE);
    final hi = dark ? const Color(0xFF223048) : const Color(0xFFF3F5F8);
    return AnimatedBuilder(
      animation: c,
      builder: (_, _) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          gradient: LinearGradient(
            begin: Alignment(-1.5 + 3 * c.value, 0),
            end: Alignment(-0.5 + 3 * c.value, 0),
            colors: [base, hi, base],
          ),
        ),
      ),
    );
  }
}

class TileSkeleton extends StatelessWidget {
  const TileSkeleton({super.key});
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Skeleton(width: 60, height: 16, radius: 6),
              SizedBox(height: 10),
              Skeleton(height: 14),
              SizedBox(height: 8),
              Skeleton(width: 180, height: 14),
              SizedBox(height: 10),
              Skeleton(width: 90, height: 11),
            ]),
          ),
          SizedBox(width: 14),
          Skeleton(width: 108, height: 80, radius: 12),
        ]),
      );
}

class MessageView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  final String? action;
  final VoidCallback? onAction;
  const MessageView({super.key, required this.icon, required this.title, this.body, this.action, this.onAction});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(color: cs.primary.withValues(alpha: .08), shape: BoxShape.circle),
            child: Icon(icon, size: 40, color: cs.primary),
          ),
          const SizedBox(height: 18),
          Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(body!, textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant, height: 1.55)),
          ],
          if (action != null) ...[
            const SizedBox(height: 18),
            FilledButton.icon(onPressed: onAction, icon: const Icon(Icons.refresh_rounded), label: Text(action!)),
          ],
        ]),
      ),
    );
  }
}

class OfflineBar extends StatelessWidget {
  const OfflineBar({super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        color: const Color(0xFF3A2F00),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          const Icon(Icons.cloud_off_rounded, size: 18, color: Brand.gold),
          const SizedBox(width: 10),
          Expanded(child: Text(tr('offline', L), style: const TextStyle(color: Color(0xFFFFE9A8), fontSize: 13, fontWeight: FontWeight.w600))),
        ]),
      );
}

class VideoCard extends StatelessWidget {
  final Video v;
  final VoidCallback onTap;
  final double? width;
  const VideoCard(this.v, {super.key, required this.onTap, this.width});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(fit: StackFit.expand, children: [
              NetImage(v.thumbnail, radius: BorderRadius.circular(14)),
              Center(
                child: Container(
                  width: 50,
                  height: 36,
                  decoration: BoxDecoration(color: const Color(0xFFFF0033), borderRadius: BorderRadius.circular(10)),
                  child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 8),
          Text(v.cleanTitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, height: 1.5, color: cs.onSurface)),
          const SizedBox(height: 2),
          Text(timeAgo(v.published, L), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        ]),
      ),
    );
  }
}
