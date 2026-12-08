library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n.dart';
import '../links.dart';
import '../models.dart';
import '../state.dart';
import 'article_page.dart';

/// Set by the shell: switch the bottom tab (and optionally a home category).
void Function(int tab, {String? category})? goToTab;

Future<void> openExternal(String url) async {
  final u = Uri.tryParse(url);
  if (u == null) return;
  try {
    await launchUrl(u, mode: LaunchMode.externalApplication);
  } catch (_) {}
}

Future<void> shareArticle(BuildContext context, Article a) async {
  final box = context.findRenderObject() as RenderBox?;
  try {
    await SharePlus.instance.share(ShareParams(
      text: '${a.title}\n\n${a.url}',
      subject: a.title,
      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
  } catch (_) {
    if (context.mounted) await copyText(context, a.url);
  }
}

Future<void> shareText(BuildContext context, String text) async {
  try {
    await SharePlus.instance.share(ShareParams(text: text));
  } catch (_) {
    if (context.mounted) await copyText(context, text);
  }
}

Future<void> copyText(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('copied', L)), duration: const Duration(seconds: 2)));
  }
}

/// Opens any link found in content: our own stories in-app, everything else outside.
void handleLink(BuildContext context, String href) {
  final d = resolveLink(href);
  switch (d) {
    case ArticleDest(:final slug):
      Navigator.of(context).push(ArticlePage.route(slug: slug));
    case TabDest(:final tab, :final category):
      Navigator.of(context).popUntil((r) => r.isFirst);
      goToTab?.call(tab, category: category);
    case ExternalDest(:final uri):
      openExternal(uri.toString());
    case null:
      break;
  }
}
