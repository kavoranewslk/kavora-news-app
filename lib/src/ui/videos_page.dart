library;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../config.dart';
import '../i18n.dart';
import '../models.dart';
import '../state.dart';
import 'actions.dart';
import 'video_page.dart';
import 'widgets.dart';

class VideosPage extends StatefulWidget {
  const VideosPage({super.key});
  @override
  State<VideosPage> createState() => _VideosPageState();
}

class _VideosPageState extends State<VideosPage> {
  List<Video>? items;
  bool offline = false, failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await Api.peekCache('videos');
    if (c != null && items == null && mounted) {
      setState(() => items = (c as List).whereType<Map<String, dynamic>>().map(Video.fromRow).toList());
    }
    try {
      final (v, cached) = await Api.videos();
      if (mounted) {
        setState(() {
          items = v;
          offline = cached;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = items == null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final cols = w >= 1200 ? 4 : w >= 840 ? 3 : w >= 560 ? 2 : 1;
    final list = items ?? [];
    return Scaffold(
      appBar: AppBar(title: Text(tr('videos', L)), toolbarHeight: 60),
      body: RefreshIndicator(
        color: Brand.red,
        onRefresh: _load,
        child: CustomScrollView(slivers: [
          if (offline) const SliverToBoxAdapter(child: OfflineBar()),
          SliverToBoxAdapter(child: Constrained(child: _ChannelCard())),
          if (items == null && !failed)
            SliverPadding(
              padding: const EdgeInsets.all(16),
              sliver: SliverList.list(children: [for (var i = 0; i < 3; i++) const Padding(padding: EdgeInsets.only(bottom: 16), child: Skeleton(height: 200, radius: 14))]),
            )
          else if (failed)
            SliverFillRemaining(
              hasScrollBody: false,
              child: MessageView(icon: Icons.wifi_off_rounded, title: tr('error_load', L), body: tr('error_hint', L), action: tr('retry', L), onAction: _load),
            )
          else
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: ((w - kMaxContent) / 2).clamp(0, double.infinity) + 16, vertical: 8),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 18,
                  mainAxisExtent: ((w.clamp(0, kMaxContent) - 32 - (cols - 1) * 16) / cols) * 9 / 16 + 82,
                ),
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final v = list[i];
                  return VideoCard(v, onTap: () => playVideo(context, v.id, title: v.cleanTitle, description: v.description, date: v.published));
                },
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 30)),
        ]),
      ),
    );
  }
}

class _ChannelCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(colors: [Brand.navy, Color(0xFF1B3D6E)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: Row(children: [
          Container(
            width: 52,
            height: 52,
            padding: const EdgeInsets.all(6),
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            child: Image.asset('assets/brand/icon.png'),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Kavora News TV', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16.5)),
              Text('@kavoranewstv · ${tr('yt_channel', L)}', style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
            ]),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF0033), minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 14)),
            onPressed: () => openExternal(K.youtubeSubscribe),
            child: Text(tr('subscribe', L)),
          ),
        ]),
      );
}
