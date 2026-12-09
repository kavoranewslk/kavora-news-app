/// Studio → media library (the `media/uploads/` bucket). With [pick] it returns a URL.
library;

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../state.dart';
import '../ui/actions.dart';
import '../net_image.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'strings.dart';
import 'studio_api.dart';

class MediaPage extends StatefulWidget {
  final bool pick;
  const MediaPage({super.key, this.pick = false});
  @override
  State<MediaPage> createState() => _MediaPageState();
}

class _MediaPageState extends State<MediaPage> {
  List<Map<String, dynamic>> items = [];
  bool loading = true, uploading = false, more = false;
  String? error;
  static const _page = 60;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    if (!append) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      final r = await Studio.media(offset: append ? items.length : 0, limit: _page);
      if (!mounted) return;
      setState(() {
        items = append ? [...items, ...r] : r;
        more = r.length == _page;
      });
    } catch (e) {
      if (mounted) setState(() => error = errText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _upload() async {
    try {
      final files = await ImagePicker().pickMultiImage(maxWidth: 2000, maxHeight: 2000, imageQuality: 86, limit: 10);
      if (files.isEmpty) return;
      setState(() => uploading = true);
      String? last;
      for (final f in files) {
        last = await Studio.uploadImage(await f.readAsBytes(), f.name.contains('.') ? f.name : '${f.name}.jpg');
      }
      if (!mounted) return;
      snack(context, st('st_uploaded'));
      if (widget.pick && files.length == 1 && last != null) return Navigator.of(context).pop(last);
      await _load();
    } catch (e) {
      if (mounted) snack(context, errText(e));
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  Future<void> _details(Map<String, dynamic> m) async {
    final at = DateTime.tryParse('${m['created_at']}');
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (d) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: NetImage('${m['url']}', fit: BoxFit.contain, decodeWidth: 900),
              ),
            ),
            const SizedBox(height: 10),
            Text('${m['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(
              '${fileSize((m['size'] as int?) ?? 0)}${at == null ? '' : ' · ${timeAgo(at, L)}'}',
              style: TextStyle(color: Theme.of(d).colorScheme.onSurfaceVariant, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => copyText(d, '${m['url']}'),
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: Text(st('st_copy_url')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Theme.of(d).colorScheme.error),
                    onPressed: () async {
                      Navigator.pop(d);
                      await _delete(m);
                    },
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: Text(st('delete')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _delete(Map<String, dynamic> m) async {
    final ok = await confirm(context, title: st('st_delete_image_q'), body: st('st_delete_image_body'), ok: st('delete'));
    if (!ok || !mounted) return;
    setState(() => items.remove(m));
    try {
      await Studio.deleteImage('${m['url']}');
      if (mounted) snack(context, st('st_deleted'));
    } catch (e) {
      if (!mounted) return;
      snack(context, errText(e));
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final cols = (w / 130).floor().clamp(3, 8);
    return Scaffold(
      appBar: AppBar(
        title: Text(st('st_media')),
        actions: [IconButton(tooltip: st('refresh'), onPressed: loading ? null : _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'media-upload',
        onPressed: uploading ? null : _upload,
        icon: uploading ? const BusyIcon() : const Icon(Icons.upload_rounded),
        label: Text(uploading ? st('st_uploading') : st('st_upload')),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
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
                  MessageView(icon: Icons.error_outline_rounded, title: error!, action: st('retry'), onAction: _load),
                ],
              )
            : items.isEmpty
            ? ListView(
                children: [
                  const SizedBox(height: 60),
                  MessageView(icon: Icons.photo_library_outlined, title: st('st_no_media'), action: st('st_upload'), onAction: _upload),
                ],
              )
            : GridView.builder(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 100),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 6, crossAxisSpacing: 6),
                itemCount: items.length + (more ? 1 : 0),
                itemBuilder: (c, i) {
                  if (i == items.length) {
                    return Center(
                      child: IconButton.filledTonal(onPressed: () => _load(append: true), icon: const Icon(Icons.expand_more_rounded)),
                    );
                  }
                  final m = items[i];
                  return Material(
                    borderRadius: BorderRadius.circular(10),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: widget.pick ? () => Navigator.of(context).pop('${m['url']}') : () => _details(m),
                      onLongPress: () => _details(m),
                      child: NetImage('${m['url']}', decodeWidth: 300),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
