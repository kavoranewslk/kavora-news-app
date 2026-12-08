library;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../config.dart';
import '../format.dart';
import '../i18n.dart';
import '../models.dart';
import '../state.dart';

class CommentsSection extends StatefulWidget {
  final String slug;
  const CommentsSection(this.slug, {super.key});
  @override
  State<CommentsSection> createState() => _CommentsSectionState();
}

class _CommentsSectionState extends State<CommentsSection> {
  bool loading = true, enabled = true, posting = false;
  List<Comment> list = [];
  String? note;
  bool noteOk = true;
  Comment? replyTo;
  final name = TextEditingController(text: AppState.I.prefs.getString('commentName') ?? '');
  final body = TextEditingController();
  final focus = FocusNode();
  final openedAt = DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    name.dispose();
    body.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final (en, l) = await Api.comments(widget.slug);
      if (!mounted) return;
      setState(() {
        enabled = en;
        list = l;
        loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _post() async {
    final n = name.text.trim(), b = body.text.trim();
    if (n.length < 2 || b.length < 2) return;
    setState(() {
      posting = true;
      note = null;
    });
    AppState.I.prefs.setString('commentName', n);
    try {
      final status = await Api.postComment(slug: widget.slug, name: n, body: b, parentId: replyTo?.id, openedAt: openedAt);
      body.clear();
      replyTo = null;
      noteOk = true;
      note = tr(status == 'approved' ? 'comment_ok' : 'comment_pending', L);
      if (status == 'approved') await _load();
    } catch (e) {
      noteOk = false;
      note = '$e';
    }
    if (mounted) setState(() => posting = false);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final top = list.where((c) => c.parentId == null).toList()..sort((a, b) => a.created.compareTo(b.created));
    List<Comment> replies(Comment p) => list.where((c) => c.parentId == p.id).toList()..sort((a, b) => a.created.compareTo(b.created));

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Icon(Icons.forum_rounded, color: cs.primary, size: 22),
        const SizedBox(width: 8),
        Text('${tr('comments', L)}${list.isEmpty ? '' : ' (${list.length})'}',
            style: const TextStyle(fontFamily: 'NotoSerifSinhala', fontSize: 19, fontWeight: FontWeight.w700)),
      ]),
      const SizedBox(height: 12),
      if (loading)
        const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)))
      else ...[
        if (top.isEmpty && enabled)
          Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(tr('no_comments', L), style: TextStyle(color: cs.onSurfaceVariant))),
        for (final c in top) ...[
          _bubble(c),
          for (final r in replies(c)) Padding(padding: const EdgeInsets.only(left: 34), child: _bubble(r, reply: true)),
        ],
        const SizedBox(height: 10),
        if (!enabled)
          Text(tr('comments_off', L), style: TextStyle(color: cs.onSurfaceVariant))
        else
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: cs.surfaceContainerLow, borderRadius: BorderRadius.circular(16), border: Border.all(color: cs.outlineVariant)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (replyTo != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    Icon(Icons.reply_rounded, size: 18, color: cs.primary),
                    const SizedBox(width: 6),
                    Expanded(child: Text(replyTo!.name, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700))),
                    IconButton(visualDensity: VisualDensity.compact, onPressed: () => setState(() => replyTo = null), icon: const Icon(Icons.close_rounded, size: 18)),
                  ]),
                ),
              TextField(
                controller: name,
                maxLength: 60,
                textInputAction: TextInputAction.next,
                decoration: _dec(context, tr('your_name', L), Icons.person_rounded).copyWith(counterText: ''),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: body,
                focusNode: focus,
                minLines: 3,
                maxLines: 6,
                maxLength: 1500,
                decoration: _dec(context, tr('your_comment', L), null),
              ),
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(note!, style: TextStyle(color: noteOk ? const Color(0xFF12945F) : cs.error, fontWeight: FontWeight.w600)),
                ),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: posting ? null : _post,
                  icon: posting
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.send_rounded, size: 18),
                  label: Text(tr('post', L)),
                ),
              ),
            ]),
          ),
      ],
    ]);
  }

  InputDecoration _dec(BuildContext c, String hint, IconData? icon) {
    final cs = Theme.of(c).colorScheme;
    return InputDecoration(
      hintText: hint,
      prefixIcon: icon == null ? null : Icon(icon, size: 20),
      filled: true,
      fillColor: cs.surface,
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: cs.outlineVariant)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: cs.outlineVariant)),
    );
  }

  Widget _bubble(Comment c, {bool reply = false}) {
    final cs = Theme.of(context).colorScheme;
    final initial = c.name.isEmpty ? '?' : c.name.characters.first.toUpperCase();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CircleAvatar(
          radius: reply ? 14 : 17,
          backgroundColor: c.staff ? Brand.red : cs.surfaceContainerHighest,
          child: c.staff
              ? const Icon(Icons.verified_rounded, size: 16, color: Colors.white)
              : Text(initial, style: TextStyle(fontWeight: FontWeight.w800, color: cs.onSurface, fontSize: reply ? 12 : 14)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
            decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5), overflow: TextOverflow.ellipsis)),
                if (c.staff) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: Brand.red, borderRadius: BorderRadius.circular(5)),
                    child: Text(tr('staff', L), style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700)),
                  ),
                ],
                const Spacer(),
                Text(timeAgo(c.created, L), style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
              ]),
              const SizedBox(height: 4),
              SelectableText(c.body, style: const TextStyle(height: 1.6, fontSize: 14.5)),
              if (!reply && enabled)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero, minimumSize: const Size(0, 30)),
                    onPressed: () {
                      setState(() => replyTo = c);
                      focus.requestFocus();
                    },
                    child: Text(tr('reply', L), style: const TextStyle(fontSize: 13)),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
