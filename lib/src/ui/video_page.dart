/// In-app YouTube player (Android WebView). Desktop opens YouTube in the browser.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../config.dart';
import '../format.dart';
import '../i18n.dart';
import '../state.dart';
import 'actions.dart';

bool get inAppVideo => !kIsWeb && Platform.isAndroid;

void playVideo(BuildContext context, String id, {String title = '', String description = '', DateTime? date, bool short = false}) {
  if (!inAppVideo) {
    openExternal(short ? 'https://www.youtube.com/shorts/$id' : 'https://www.youtube.com/watch?v=$id');
    return;
  }
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => VideoPage(id: id, title: title, description: description, date: date)));
}

String _embedHtml(String id) => '''<!doctype html><html><head>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{position:absolute;inset:0;width:100%;height:100%;border:0}</style>
</head><body>
<iframe src="https://www.youtube-nocookie.com/embed/$id?autoplay=1&playsinline=1&rel=0&modestbranding=1&hl=si"
 allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe>
</body></html>''';

/// The inline 16:9 player used by the video page and articles.
class YouTubeEmbed extends StatefulWidget {
  final String id;
  const YouTubeEmbed(this.id, {super.key});
  @override
  State<YouTubeEmbed> createState() => _YouTubeEmbedState();
}

class _YouTubeEmbedState extends State<YouTubeEmbed> {
  late final WebViewController c;
  bool fullscreen = false;

  @override
  void initState() {
    super.initState();
    c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setNavigationDelegate(NavigationDelegate(onNavigationRequest: (r) {
        final u = r.url;
        if (u.startsWith('about:') || u.startsWith('data:') || u.contains('youtube-nocookie.com/embed') || u.contains('youtube.com/embed') || u.startsWith('${K.site}/')) {
          return NavigationDecision.navigate;
        }
        openExternal(u); // "Watch on YouTube", channel links …
        return NavigationDecision.prevent;
      }));
    final p = c.platform;
    if (p is AndroidWebViewController) {
      p.setMediaPlaybackRequiresUserGesture(false);
      p.setCustomWidgetCallbacks(
        onShowCustomWidget: (w, hide) {
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
          SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
          Navigator.of(context).push(PageRouteBuilder(
            opaque: true,
            pageBuilder: (_, _, _) => PopScope(
              onPopInvokedWithResult: (didPop, _) => hide(),
              child: Scaffold(backgroundColor: Colors.black, body: SizedBox.expand(child: w)),
            ),
          ));
          fullscreen = true;
        },
        onHideCustomWidget: () {
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
          SystemChrome.setPreferredOrientations([]);
          if (fullscreen && mounted) Navigator.of(context).maybePop();
          fullscreen = false;
        },
      );
    }
    // The base URL gives YouTube a proper referrer (required for embeds).
    c.loadHtmlString(_embedHtml(widget.id), baseUrl: '${K.site}/');
  }

  @override
  Widget build(BuildContext context) => AspectRatio(aspectRatio: 16 / 9, child: ColoredBox(color: Colors.black, child: WebViewWidget(controller: c)));
}

class VideoPage extends StatelessWidget {
  final String id, title, description;
  final DateTime? date;
  const VideoPage({super.key, required this.id, this.title = '', this.description = '', this.date});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(tr('videos', L))),
      body: SafeArea(
        top: false,
        child: Column(children: [
          YouTubeEmbed(id),
          Expanded(
            child: Container(
              color: cs.surface,
              width: double.infinity,
              child: ListView(padding: const EdgeInsets.fromLTRB(18, 18, 18, 30), children: [
                if (title.isNotEmpty)
                  Text(title, style: const TextStyle(fontFamily: 'NotoSerifSinhala', fontSize: 19, fontWeight: FontWeight.w700, height: 1.5)),
                if (date != null) ...[
                  const SizedBox(height: 6),
                  Text(timeAgo(date!, L), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
                ],
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF0033)),
                      onPressed: () => openExternal(K.youtubeSubscribe),
                      icon: const Icon(Icons.notifications_active_rounded, size: 20),
                      label: Text(tr('subscribe', L)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => openExternal('https://www.youtube.com/watch?v=$id'),
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: const Text('YouTube'),
                    ),
                  ),
                ]),
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  SelectableText(description, style: TextStyle(color: cs.onSurfaceVariant, height: 1.65, fontSize: 14.5)),
                ],
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
