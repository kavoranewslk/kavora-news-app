/// Studio → YouTube → one video: details, visibility/schedule, thumbnail, links.
library;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../ui/actions.dart';
import '../net_image.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'site_videos_page.dart';
import 'strings.dart';
import 'studio_api.dart';

class YtVideoPage extends StatefulWidget {
  final YtVideo video;
  final void Function(YtVideo)? onRule;
  const YtVideoPage({super.key, required this.video, this.onRule});
  @override
  State<YtVideoPage> createState() => _YtVideoPageState();
}

class _YtVideoPageState extends State<YtVideoPage> {
  late YtVideo v = widget.video;
  late final title = TextEditingController(text: v.title);
  late final desc = TextEditingController(text: v.description);
  late final tags = TextEditingController(text: v.tags.join(', '));
  late String privacy = v.isScheduled ? 'private' : v.privacy;
  late DateTime? publishAt = v.isScheduled ? v.publishAt : null;
  bool savingDetails = false, savingPrivacy = false, uploadingThumb = false, changed = false;
  int _thumbBust = 0;

  @override
  void initState() {
    super.initState();
    for (final c in [title, desc, tags]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    title.dispose();
    desc.dispose();
    tags.dispose();
    super.dispose();
  }

  List<String> get _tagList => tags.text.split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).toList();

  bool get detailsDirty => title.text != v.title || desc.text != v.description || _tagList.join(',') != v.tags.join(',');
  bool get privacyDirty =>
      privacy != (v.isScheduled ? 'private' : v.privacy) || publishAt?.millisecondsSinceEpoch != (v.isScheduled ? v.publishAt?.millisecondsSinceEpoch : null);

  YtVideo _copy({String? title, String? description, List<String>? tags, String? privacy, DateTime? Function()? publishAt, String? thumb}) => YtVideo(
    id: v.id,
    title: title ?? v.title,
    description: description ?? v.description,
    tags: tags ?? v.tags,
    privacy: privacy ?? v.privacy,
    publishAt: publishAt != null ? publishAt() : v.publishAt,
    thumb: thumb ?? v.thumb,
    duration: v.duration,
    categoryId: v.categoryId,
    defaultLanguage: v.defaultLanguage,
    publishedAt: v.publishedAt,
    views: v.views,
    likes: v.likes,
    comments: v.comments,
    syntheticMedia: v.syntheticMedia,
  );

  Future<void> _saveDetails() async {
    if (title.text.trim().isEmpty) return snack(context, st('err_title'));
    FocusScope.of(context).unfocus();
    setState(() => savingDetails = true);
    try {
      await Studio.updateVideoDetails(v.id, title: title.text, description: desc.text, tags: _tagList);
      if (!mounted) return;
      setState(() {
        v = _copy(title: title.text.trim(), description: desc.text, tags: _tagList);
        changed = true;
      });
      snack(context, st('yt_saved'));
    } catch (e) {
      if (mounted) snack(context, errText(e));
    } finally {
      if (mounted) setState(() => savingDetails = false);
    }
  }

  Future<void> _savePrivacy() async {
    setState(() => savingPrivacy = true);
    try {
      final at = privacy == 'private' ? publishAt : null;
      await Studio.setPrivacy(v.id, privacy, publishAt: at);
      if (!mounted) return;
      setState(() {
        v = _copy(privacy: privacy, publishAt: () => at);
        changed = true;
      });
      snack(context, st('yt_saved'));
    } catch (e) {
      if (mounted) snack(context, errText(e));
    } finally {
      if (mounted) setState(() => savingPrivacy = false);
    }
  }

  Future<void> _thumb() async {
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1280, maxHeight: 720, imageQuality: 90);
      if (f == null) return;
      setState(() => uploadingThumb = true);
      final name = f.name.toLowerCase().endsWith('.png') ? f.name : 'thumb.jpg';
      await Studio.setThumbnail(v.id, await f.readAsBytes(), name);
      if (!mounted) return;
      setState(() {
        _thumbBust = DateTime.now().millisecondsSinceEpoch;
        v = _copy(thumb: '${ytThumb(v.id).replaceFirst('hqdefault', 'mqdefault')}?v=$_thumbBust');
        changed = true;
      });
      snack(context, st('yt_thumb_ok'));
    } catch (e) {
      if (mounted) snack(context, errText(e));
    } finally {
      if (mounted) setState(() => uploadingThumb = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(changed ? v : null);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(st('yt_details')),
          actions: [
            IconButton(tooltip: st('yt_open'), onPressed: () => openExternal('https://youtu.be/${v.id}'), icon: const Icon(Icons.open_in_new_rounded)),
            PopupMenuButton<String>(
              onSelected: (a) async {
                switch (a) {
                  case 'link':
                    await linkVideoToArticle(context, v.id);
                  case 'rule':
                    Navigator.of(context).pop(changed ? v : null);
                    widget.onRule?.call(v);
                  case 'studio':
                    await openExternal('https://studio.youtube.com/video/${v.id}/edit');
                  case 'copy':
                    await copyText(context, 'https://youtu.be/${v.id}');
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'link', child: Text(st('st_link_article'))),
                if (widget.onRule != null) PopupMenuItem(value: 'rule', child: Text(st('yt_add_rule'))),
                const PopupMenuItem(value: 'studio', child: Text('YouTube Studio')),
                PopupMenuItem(value: 'copy', child: Text(st('copy_link'))),
              ],
            ),
          ],
        ),
        body: Constrained(
          max: 820,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: AspectRatio(aspectRatio: 16 / 9, child: NetImage(v.thumb, decodeWidth: 900)),
                  ),
                  if (uploadingThumb)
                    const Positioned.fill(
                      child: ColoredBox(
                        color: Colors.black45,
                        child: Center(child: CircularProgressIndicator(color: Colors.white)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${compactCount(v.views)} ${st('views')} · ${compactCount(v.likes)} likes · ${compactCount(v.comments)} ${st('comments')}',
                      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: uploadingThumb ? null : _thumb,
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: Text(st('yt_thumb_change')),
                  ),
                ],
              ),
              Text(st('yt_thumb_hint'), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5)),
              SectionTitle(st('yt_details')),
              TextField(
                controller: title,
                maxLength: 100,
                maxLines: null,
                decoration: InputDecoration(labelText: st('st_title'), border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: desc,
                maxLength: 5000,
                minLines: 5,
                maxLines: 14,
                decoration: InputDecoration(labelText: st('yt_description'), border: const OutlineInputBorder(), alignLabelWithHint: true),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: tags,
                maxLines: 3,
                minLines: 1,
                decoration: InputDecoration(labelText: st('yt_tags'), border: const OutlineInputBorder(), helperText: '${_tagList.length} tags'),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: !detailsDirty || savingDetails ? null : _saveDetails,
                icon: savingDetails ? const BusyIcon(color: Colors.white) : const Icon(Icons.save_rounded),
                label: Text(st('yt_save_details')),
              ),
              SectionTitle(st('yt_visibility')),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'public', label: Text(st('yt_public')), icon: const Icon(Icons.public_rounded)),
                  ButtonSegment(value: 'unlisted', label: Text(st('yt_unlisted')), icon: const Icon(Icons.link_rounded)),
                  ButtonSegment(value: 'private', label: Text(st('yt_private')), icon: const Icon(Icons.lock_rounded)),
                ],
                selected: {privacy},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() {
                  privacy = s.first;
                  if (privacy != 'private') publishAt = null;
                }),
              ),
              if (privacy == 'private')
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: publishAt != null,
                  title: Text(st('yt_schedule_publish')),
                  subtitle: Text(publishAt == null ? st('st_schedule_hint') : '${st('yt_scheduled_for')}: ${slDateTime(publishAt!)}'),
                  onChanged: (on) async {
                    if (!on) return setState(() => publishAt = null);
                    final t = await pickSlDateTime(context, initial: publishAt);
                    if (t != null) setState(() => publishAt = t);
                  },
                ),
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                onPressed: !privacyDirty || savingPrivacy ? null : _savePrivacy,
                icon: savingPrivacy ? const BusyIcon() : const Icon(Icons.visibility_rounded),
                label: Text(st('yt_save_visibility')),
              ),
              const SizedBox(height: 16),
              Text(
                st('yt_quota_note'),
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
