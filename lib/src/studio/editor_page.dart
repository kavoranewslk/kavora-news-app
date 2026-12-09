/// Studio → article editor (create / edit / schedule / publish).
library;

import 'dart:async';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../config.dart';
import '../state.dart';
import '../ui/actions.dart';
import '../ui/markdown_view.dart';
import '../net_image.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'media_page.dart';
import 'strings.dart';
import 'studio_api.dart';

class EditorPage extends StatefulWidget {
  final StudioArticle? article;
  const EditorPage({super.key, this.article});
  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> with SingleTickerProviderStateMixin {
  late StudioArticle orig = widget.article ?? StudioArticle(lang: L == 'en' ? 'en' : 'si');
  late final title = TextEditingController(text: orig.title);
  late final summary = TextEditingController(text: orig.summary);
  late final body = TextEditingController(text: orig.body);
  late final slug = TextEditingController(text: orig.slug);
  late final caption = TextEditingController(text: orig.imageCaption);
  late final youtube = TextEditingController(text: orig.youtubeId ?? '');
  late final author = TextEditingController(text: orig.authorName);
  late String lang = orig.lang, category = orig.category, imageUrl = orig.imageUrl;
  late bool featured = orig.featured, breaking = orig.breaking;

  /// null → "now" when publishing. Only future times are kept for new schedules.
  late DateTime? publishAt = orig.state == PubState.published
      ? orig.publishedAt
      : (orig.publishedAt?.isAfter(DateTime.now()) == true ? orig.publishedAt : null);
  late final tabs = TabController(length: 2, vsync: this);
  bool saving = false, uploading = false, advanced = false;
  String? error;
  late String _snapshot = _sig();

  bool get isLive => orig.state == PubState.published;
  bool get dirty => _sig() != _snapshot;
  bool get scheduling => publishAt != null && publishAt!.isAfter(DateTime.now());

  String _sig() => [
    title.text,
    summary.text,
    body.text,
    slug.text,
    caption.text,
    youtube.text,
    author.text,
    lang,
    category,
    imageUrl,
    featured,
    breaking,
    publishAt?.millisecondsSinceEpoch,
  ].join('\u0001');

  @override
  void initState() {
    super.initState();
    for (final c in [title, body, youtube]) {
      c.addListener(_onText);
    }
  }

  void _onText() => setState(() {});

  @override
  void dispose() {
    for (final c in [title, summary, body, slug, caption, youtube, author]) {
      c.dispose();
    }
    tabs.dispose();
    super.dispose();
  }

  StudioArticle _current() => orig.copyWith(
    title: title.text,
    summary: summary.text,
    body: body.text,
    slug: slug.text.trim(),
    imageCaption: caption.text,
    authorName: author.text,
    lang: lang,
    category: category,
    imageUrl: imageUrl,
    featured: featured,
    breaking: breaking,
    youtubeId: () => ytId(youtube.text),
    publishedAt: () => publishAt,
  );

  Future<void> _save({required bool publish}) async {
    FocusScope.of(context).unfocus();
    if (youtube.text.trim().isNotEmpty && ytId(youtube.text) == null) {
      setState(() => error = st('st_youtube_bad'));
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final saved = await Studio.save(_current(), publish: publish, original: widget.article == null ? null : orig);
      if (!mounted) return;
      final wentLive = publish && saved.state == PubState.published;
      final wasLive = isLive;
      setState(() {
        orig = saved;
        slug.text = saved.slug;
        summary.text = saved.summary;
        publishAt = saved.publishedAt;
        _snapshot = _sig();
      });
      if (publish || wasLive) unawaited(Studio.rebuild().catchError((_) {}));
      if (!publish) {
        snack(context, st('st_saved_draft'));
        return;
      }
      if (wentLive && !wasLive) {
        setState(() => saving = false);
        await _offerAlert(saved);
      }
      if (!mounted) return;
      snack(context, st(saved.state == PubState.scheduled ? 'st_scheduled_ok' : 'st_published_ok'));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => error = errText(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  /// Right after a story goes live: optionally push it to app users.
  Future<void> _offerAlert(StudioArticle a) async {
    var asBreaking = a.breaking;
    final send = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) => AlertDialog(
          icon: const Icon(Icons.campaign_rounded, color: Brand.red),
          title: Text(st('st_published_ok')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(a.title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: asBreaking,
                onChanged: (v) => set(() => asBreaking = v ?? false),
                title: Text(st('mark_breaking')),
                subtitle: Text(st('mark_breaking_hint'), style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(st('close'))),
            FilledButton.icon(onPressed: () => Navigator.pop(d, true), icon: const Icon(Icons.send_rounded, size: 18), label: Text(st('st_send_alert_q'))),
          ],
        ),
      ),
    );
    if (send != true) return;
    try {
      await Account.I.sendAlert(
        title: a.title,
        body: a.summary,
        url: '/news/${a.slug}',
        lang: a.lang,
        breaking: asBreaking,
        articleSlug: a.slug,
        image: a.imageUrl.isEmpty ? null : a.imageUrl,
      );
      if (mounted) snack(context, st('alert_sent'));
    } catch (e) {
      if (mounted) snack(context, errText(e));
    }
  }

  // ------------------------------------------------------------- cover image

  Future<void> _pick(ImageSource src) async {
    try {
      final f = await ImagePicker().pickImage(source: src, maxWidth: 2000, maxHeight: 2000, imageQuality: 86);
      if (f == null) return;
      setState(() => uploading = true);
      final bytes = await f.readAsBytes();
      final name = f.name.contains('.') ? f.name : '${f.name}.jpg';
      final url = await Studio.uploadImage(bytes, name);
      if (!mounted) return;
      setState(() => imageUrl = url);
      snack(context, st('st_uploaded'));
    } catch (e) {
      if (mounted) snack(context, errText(e));
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  Future<void> _fromLibrary() async {
    final url = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const MediaPage(pick: true)));
    if (url != null && mounted) setState(() => imageUrl = url);
  }

  Future<void> _fromUrl() async {
    final c = TextEditingController(text: imageUrl);
    final url = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(st('st_cover_url')),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(st('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
    c.dispose();
    if (url == null || !mounted) return;
    if (url.isNotEmpty && !RegExp(r'^https://').hasMatch(url)) return snack(context, st('st_url_bad'));
    setState(() => imageUrl = url);
  }

  // ----------------------------------------------------------- markdown tools

  void _wrap(String before, [String after = '', String placeholder = '']) {
    final t = body.text;
    final sel = body.selection.isValid ? body.selection : TextSelection.collapsed(offset: t.length);
    final picked = sel.textInside(t);
    final inner = picked.isEmpty ? placeholder : picked;
    final rep = '$before$inner$after';
    body.value = TextEditingValue(
      text: t.replaceRange(sel.start, sel.end, rep),
      selection: picked.isEmpty
          ? TextSelection(baseOffset: sel.start + before.length, extentOffset: sel.start + before.length + inner.length)
          : TextSelection.collapsed(offset: sel.start + rep.length),
    );
  }

  void _linePrefix(String prefix) {
    final t = body.text;
    final sel = body.selection.isValid ? body.selection : TextSelection.collapsed(offset: t.length);
    final start = sel.start == 0 ? 0 : t.lastIndexOf('\n', sel.start - 1) + 1;
    body.value = TextEditingValue(
      text: t.replaceRange(start, start, prefix),
      selection: TextSelection.collapsed(offset: sel.end + prefix.length),
    );
  }

  int get words => body.text.trim().isEmpty ? 0 : body.text.trim().split(RegExp(r'\s+')).length;

  // -------------------------------------------------------------------- UI

  Future<void> _maybeLeave() async {
    if (!dirty) return Navigator.of(context).pop(false);
    final leave = await confirm(context, title: st('st_discard_q'), body: st('st_discard_body'), ok: st('st_discard'));
    if (leave && mounted) Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mobile = const [TargetPlatform.android, TargetPlatform.iOS].contains(Theme.of(context).platform);
    final yt = ytId(youtube.text);
    final publishLabel = scheduling
        ? st('st_schedule_btn')
        : isLive
        ? st('st_update')
        : st('st_publish');
    return PopScope(
      canPop: !dirty && !saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !saving) _maybeLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.article == null && orig.isNew ? st('st_new_article') : st('st_edit_article')),
          actions: [
            if (!orig.isNew && isLive)
              IconButton(
                tooltip: st('st_view_site'),
                onPressed: () => openExternal('${K.site}/news/${orig.slug}'),
                icon: const Icon(Icons.open_in_new_rounded),
              ),
            if (!isLive) TextButton(onPressed: saving ? null : () => _save(publish: false), child: Text(st('st_save_draft'))),
            const SizedBox(width: 4),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text('$words ${st('st_words')}${dirty ? ' · ●' : ''}', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5)),
                ),
                FilledButton.icon(
                  key: const ValueKey('studio-publish'),
                  style: FilledButton.styleFrom(
                    backgroundColor: scheduling ? cScheduled : Brand.red,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(150, 48),
                  ),
                  onPressed: saving || uploading ? null : () => _save(publish: true),
                  icon: saving ? const BusyIcon(color: Colors.white) : Icon(scheduling ? Icons.schedule_send_rounded : Icons.publish_rounded),
                  label: Text(publishLabel),
                ),
              ],
            ),
          ),
        ),
        body: Constrained(
          max: 820,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (error != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline_rounded, color: cs.onErrorContainer),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(error!, style: TextStyle(color: cs.onErrorContainer)),
                      ),
                    ],
                  ),
                ),
              if (!orig.isNew)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      statePill(orig.state),
                      if (orig.state == PubState.scheduled) ...[
                        const SizedBox(width: 8),
                        Text(slDateTime(orig.publishedAt!), style: const TextStyle(fontSize: 12.5)),
                      ],
                    ],
                  ),
                ),
              TextField(
                key: const ValueKey('studio-title'),
                controller: title,
                maxLines: null,
                maxLength: 200,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.3),
                decoration: InputDecoration(labelText: st('st_title'), border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'si', label: Text('සිං')),
                      ButtonSegment(value: 'en', label: Text('EN')),
                    ],
                    selected: {lang},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => setState(() => lang = s.first),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: categories.any((c) => c.key == category) ? category : null,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: st('st_category'), border: const OutlineInputBorder(), isDense: true),
                      items: [
                        for (final c in categories)
                          DropdownMenuItem(
                            value: c.key,
                            child: Row(
                              children: [
                                Icon(c.icon, size: 18, color: c.color),
                                const SizedBox(width: 8),
                                Flexible(child: Text(c.label(L), overflow: TextOverflow.ellipsis)),
                              ],
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => category = v ?? category),
                    ),
                  ),
                ],
              ),
              SectionTitle(st('st_cover')),
              _cover(cs, mobile),
              if (imageUrl.isNotEmpty) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: caption,
                  decoration: InputDecoration(labelText: st('st_caption'), border: const OutlineInputBorder(), isDense: true),
                ),
              ],
              SectionTitle(st('st_summary')),
              TextField(
                controller: summary,
                maxLines: 3,
                minLines: 2,
                maxLength: 300,
                decoration: InputDecoration(hintText: st('st_summary_hint'), border: const OutlineInputBorder()),
              ),
              SectionTitle(st('st_body')),
              StudioCard(
                child: Column(
                  children: [
                    TabBar(
                      controller: tabs,
                      tabs: [
                        Tab(text: st('st_write')),
                        Tab(text: st('st_preview')),
                      ],
                      onTap: (_) => setState(() {}),
                    ),
                    if (tabs.index == 0) ...[
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          children: [
                            IconButton(tooltip: st('st_md_heading'), onPressed: () => _linePrefix('## '), icon: const Icon(Icons.title_rounded)),
                            IconButton(tooltip: st('st_md_bold'), onPressed: () => _wrap('**', '**', 'text'), icon: const Icon(Icons.format_bold_rounded)),
                            IconButton(tooltip: st('st_md_list'), onPressed: () => _linePrefix('- '), icon: const Icon(Icons.format_list_bulleted_rounded)),
                            IconButton(tooltip: st('st_md_quote'), onPressed: () => _linePrefix('> '), icon: const Icon(Icons.format_quote_rounded)),
                            IconButton(tooltip: st('st_md_link'), onPressed: () => _wrap('[', '](https://)', 'link'), icon: const Icon(Icons.link_rounded)),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      TextField(
                        key: const ValueKey('studio-body'),
                        controller: body,
                        minLines: 12,
                        maxLines: null,
                        keyboardType: TextInputType.multiline,
                        style: const TextStyle(fontSize: 15.5, height: 1.6),
                        decoration: const InputDecoration(border: InputBorder.none, contentPadding: EdgeInsets.all(14)),
                      ),
                    ] else
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: body.text.trim().isEmpty
                            ? Text(st('st_nothing_preview'), style: TextStyle(color: cs.onSurfaceVariant))
                            : MarkdownView(body.text, onLink: openExternal),
                      ),
                  ],
                ),
              ),
              SectionTitle(st('st_youtube')),
              TextField(
                key: const ValueKey('studio-youtube'),
                controller: youtube,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: st('st_youtube_link'),
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.smart_display_outlined),
                  errorText: youtube.text.trim().isNotEmpty && yt == null ? st('st_youtube_bad') : null,
                ),
              ),
              if (yt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: AspectRatio(aspectRatio: 16 / 9, child: NetImage(ytThumb(yt))),
                  ),
                ),
              SectionTitle(st('st_schedule')),
              StudioCard(
                child: Column(
                  children: [
                    SwitchListTile(
                      value: featured,
                      onChanged: (v) => setState(() => featured = v),
                      secondary: const Icon(Icons.star_rounded, color: Brand.gold),
                      title: Text(st('st_featured')),
                      subtitle: Text(st('st_featured_hint')),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      value: breaking,
                      onChanged: (v) => setState(() => breaking = v),
                      secondary: const Icon(Icons.bolt_rounded, color: Brand.red),
                      title: Text(st('mark_breaking')),
                      subtitle: Text(st('st_breaking_hint')),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(Icons.event_rounded, color: scheduling ? cScheduled : null),
                      title: Text(st('st_schedule')),
                      subtitle: Text(publishAt == null ? '${st('st_schedule_now')} · ${st('st_schedule_hint')}' : slDateTime(publishAt!)),
                      trailing: publishAt == null
                          ? const Icon(Icons.chevron_right_rounded)
                          : IconButton(
                              tooltip: st('st_schedule_now'),
                              onPressed: () => setState(() => publishAt = null),
                              icon: const Icon(Icons.close_rounded),
                            ),
                      onTap: () async {
                        final t = await pickSlDateTime(context, initial: publishAt, futureOnly: !isLive);
                        if (t != null) setState(() => publishAt = t);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(horizontal: 4),
                title: Text(st('st_advanced'), style: const TextStyle(fontWeight: FontWeight.w700)),
                childrenPadding: const EdgeInsets.only(bottom: 8),
                children: [
                  TextField(
                    controller: slug,
                    decoration: InputDecoration(
                      labelText: st('st_slug'),
                      helperText: slug.text.isEmpty ? '${st('st_slug_hint')}: ${autoSlug(title.text)}' : '${K.siteHost}/news/${slugify(slug.text)}',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: author,
                    decoration: InputDecoration(labelText: st('st_author'), border: const OutlineInputBorder(), isDense: true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cover(ColorScheme cs, bool mobile) {
    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.tonalIcon(
          onPressed: uploading ? null : () => _pick(ImageSource.gallery),
          icon: const Icon(Icons.photo_rounded, size: 18),
          label: Text(st('st_cover_gallery')),
        ),
        if (mobile)
          FilledButton.tonalIcon(
            onPressed: uploading ? null : () => _pick(ImageSource.camera),
            icon: const Icon(Icons.photo_camera_rounded, size: 18),
            label: Text(st('st_cover_camera')),
          ),
        OutlinedButton.icon(
          onPressed: uploading ? null : _fromLibrary,
          icon: const Icon(Icons.photo_library_outlined, size: 18),
          label: Text(st('st_cover_library')),
        ),
        OutlinedButton.icon(onPressed: uploading ? null : _fromUrl, icon: const Icon(Icons.link_rounded, size: 18), label: Text(st('st_cover_url'))),
      ],
    );
    if (uploading) {
      return StudioCard(
        child: SizedBox(
          height: 120,
          child: Center(
            child: Row(mainAxisSize: MainAxisSize.min, children: [const BusyIcon(), const SizedBox(width: 12), Text(st('st_uploading'))]),
          ),
        ),
      );
    }
    if (imageUrl.isEmpty) {
      return StudioCard(padding: const EdgeInsets.all(12), child: actions);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: AspectRatio(aspectRatio: 16 / 9, child: NetImage(imageUrl, decodeWidth: 900)),
            ),
            Positioned(
              right: 8,
              top: 8,
              child: IconButton.filled(
                tooltip: st('st_cover_remove'),
                style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                onPressed: () => setState(() => imageUrl = ''),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        actions,
      ],
    );
  }
}
