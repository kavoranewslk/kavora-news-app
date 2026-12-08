/// Admin panel — only reachable when the server confirms the owner account.
/// Every action here is re-checked by the database (RLS / RPC guards).
library;

import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api.dart';
import '../config.dart';
import '../format.dart';
import '../i18n.dart';
import '../models.dart';
import '../state.dart';
import 'actions.dart';
import 'widgets.dart';

class AdminPage extends StatefulWidget {
  const AdminPage({super.key});
  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  Map<String, dynamic>? stats;
  List<Map<String, dynamic>> pending = [];
  bool loading = true;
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
      final r = await Future.wait([Account.I.adminStats(), Account.I.pendingComments()]);
      if (!mounted) return;
      setState(() {
        stats = r[0] as Map<String, dynamic>;
        pending = r[1] as List<Map<String, dynamic>>;
      });
    } on AuthException catch (e) {
      if (mounted) setState(() => error = tr(e.key, L));
    } catch (_) {
      if (mounted) setState(() => error = tr('error_load', L));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void _snack(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _moderate(Map<String, dynamic> c, bool approve) async {
    final id = '${c['id']}';
    setState(() => pending.removeWhere((x) => x['id'] == c['id']));
    try {
      await Account.I.moderateComment(id, approve: approve);
      _snack(tr(approve ? 'comment_approved' : 'comment_deleted', L));
      if (stats != null) setState(() => stats!['pending_comments'] = pending.length);
    } catch (_) {
      if (mounted) setState(() => pending.insert(0, c));
      _snack(tr('action_failed', L));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (!Account.I.isAdmin) {
      return Scaffold(
        appBar: AppBar(),
        body: MessageView(icon: Icons.lock_outline_rounded, title: tr('auth_err_forbidden', L)),
      );
    }
    final s = stats;
    final w = MediaQuery.sizeOf(context).width;
    final cols = w >= 900
        ? 4
        : w >= 560
        ? 3
        : 2;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 60,
        title: Row(
          children: [
            const Icon(Icons.admin_panel_settings_rounded, color: Brand.gold),
            const SizedBox(width: 10),
            Flexible(child: Text(tr('admin_panel', L), overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          IconButton(tooltip: tr('refresh', L), onPressed: loading ? null : _load, icon: const Icon(Icons.refresh_rounded)),
          IconButton(tooltip: 'Kavora Studio', onPressed: () => openExternal('${K.site}/studio/'), icon: const Icon(Icons.open_in_new_rounded)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Brand.red,
        foregroundColor: Colors.white,
        onPressed: () async {
          final sent = await showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            showDragHandle: true,
            builder: (_) => _AlertComposer(devices: (s?['notify_on'] as num?)?.toInt()),
          );
          if (sent == true) {
            _snack(tr('alert_sent', L));
            _load();
          }
        },
        icon: const Icon(Icons.campaign_rounded),
        label: Text(tr('send_alert', L)),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Constrained(
          max: 900,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
            children: [
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: MessageView(icon: Icons.error_outline_rounded, title: error!, action: tr('retry', L), onAction: _load),
                )
              else if (s == null)
                const Padding(
                  padding: EdgeInsets.only(top: 80),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                _title(tr('overview', L)),
                GridView(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 10, crossAxisSpacing: 10, mainAxisExtent: 124),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _stat(Icons.visibility_rounded, tr('views_today', L), s['views_today'], const Color(0xFF1D5FBF)),
                    _stat(Icons.insights_rounded, tr('views_7d', L), s['views_7d'], const Color(0xFF6D3FD1)),
                    _stat(Icons.article_rounded, tr('published_today', L), s['articles_today'], Brand.red, sub: '${s['articles']} ${tr('total', L)}'),
                    _stat(Icons.edit_note_rounded, tr('drafts', L), s['drafts'], const Color(0xFF7A7F87)),
                    _stat(
                      Icons.phone_android_rounded,
                      tr('app_installs', L),
                      s['installs'],
                      const Color(0xFF0E8A5F),
                      sub: '${s['active_7d']} ${tr('active_7d', L)}',
                    ),
                    _stat(
                      Icons.notifications_active_rounded,
                      tr('alerts_on', L),
                      s['notify_on'],
                      const Color(0xFFE07A10),
                      sub: '${s['alerts_7d']} ${tr('sent_7d', L)}',
                    ),
                    _stat(Icons.people_alt_rounded, tr('accounts', L), s['users'], const Color(0xFF0E9AA7)),
                    _stat(Icons.forum_rounded, tr('pending_comments', L), s['pending_comments'], const Color(0xFFD1347A)),
                  ],
                ),
                if ((s['top'] as List?)?.isNotEmpty ?? false) ...[
                  _title(tr('top_this_week', L)),
                  _card([
                    for (final (i, t) in (s['top'] as List).whereType<Map>().indexed)
                      ListTile(
                        dense: true,
                        leading: CircleAvatar(
                          radius: 14,
                          backgroundColor: cs.primary.withValues(alpha: .1),
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(color: cs.primary, fontWeight: FontWeight.w800),
                          ),
                        ),
                        title: Text('${t['title']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                        trailing: Text(
                          compactCount((t['views'] as num?)?.toInt() ?? 0),
                          style: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w800),
                        ),
                        onTap: () => openExternal('${K.site}/news/${t['slug']}'),
                      ),
                  ]),
                ],
                _title('${tr('pending_comments', L)} (${pending.length})'),
                if (pending.isEmpty)
                  _card([
                    ListTile(
                      leading: const Icon(Icons.check_circle_outline_rounded, color: Color(0xFF0E8A5F)),
                      title: Text(tr('no_pending', L)),
                    ),
                  ])
                else
                  _card([
                    for (final c in pending)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 8, 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text('${c['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                                ),
                                Text(
                                  timeAgo(DateTime.tryParse('${c['created_at']}') ?? DateTime.now(), L),
                                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text('${c['body']}', style: const TextStyle(height: 1.5)),
                            const SizedBox(height: 4),
                            Text(
                              '${c['article_slug']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5),
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                TextButton.icon(
                                  onPressed: () => _moderate(c, false),
                                  icon: Icon(Icons.delete_outline_rounded, color: cs.error),
                                  label: Text(tr('delete', L), style: TextStyle(color: cs.error)),
                                ),
                                const SizedBox(width: 4),
                                FilledButton.tonalIcon(
                                  onPressed: () => _moderate(c, true),
                                  icon: const Icon(Icons.check_rounded),
                                  label: Text(tr('approve', L)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ]),
                _title(tr('more_tools', L)),
                _card([
                  ListTile(
                    leading: const Icon(Icons.dashboard_customize_outlined),
                    title: const Text('Kavora Studio'),
                    subtitle: Text(tr('studio_hint', L)),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => openExternal('${K.site}/studio/'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.smart_display_outlined, color: Color(0xFFFF0033)),
                    title: const Text('YouTube Studio'),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => openExternal('https://studio.youtube.com/'),
                  ),
                ]),
                const SizedBox(height: 12),
                Text(
                  tr('admin_security_note', L),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12, height: 1.5),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _title(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Text(
      t.toUpperCase(),
      style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w800, fontSize: 12.5, letterSpacing: .6),
    ),
  );

  Widget _card(List<Widget> children) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: cs.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) Divider(height: 1, color: cs.outlineVariant), children[i]],
        ],
      ),
    );
  }

  Widget _stat(IconData icon, String label, Object? value, Color color, {String? sub}) {
    final cs = Theme.of(context).colorScheme;
    final n = (value as num?)?.toInt() ?? 0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 18, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12, height: 1.2),
                ),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              compactCount(n),
              style: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w800, fontSize: 24, height: 1.1),
            ),
          ),
          if (sub != null)
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11),
            ),
        ],
      ),
    );
  }
}

/// Compose and send a push alert.
class _AlertComposer extends StatefulWidget {
  final int? devices;
  const _AlertComposer({this.devices});
  @override
  State<_AlertComposer> createState() => _AlertComposerState();
}

class _AlertComposerState extends State<_AlertComposer> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController(), body = TextEditingController();
  List<Article> recent = [];
  Article? article;
  String lang = 'si'; // 'si' | 'en' | 'all'
  bool breaking = true, busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    Api.feed('all', limit: 20)
        .then((v) {
          if (mounted) setState(() => recent = v.$1);
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    title.dispose();
    body.dispose();
    super.dispose();
  }

  void _pick(Article? a) {
    setState(() {
      article = a;
      if (a != null) {
        lang = a.lang == 'en' ? 'en' : 'si';
        if (title.text.trim().isEmpty) title.text = a.title.length > 160 ? a.title.substring(0, 160) : a.title;
        if (body.text.trim().isEmpty) body.text = a.summary.length > 400 ? a.summary.substring(0, 400) : a.summary;
      }
    });
  }

  Future<void> _send() async {
    if (!(form.currentState?.validate() ?? false)) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('send_alert', L)),
        content: Text(widget.devices == null ? tr('send_alert_confirm', L) : '${tr('send_alert_confirm', L)}\n(${widget.devices} ${tr('devices', L)})'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel', L))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('send', L))),
        ],
      ),
    );
    if (yes != true) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final a = article;
      await Account.I.sendAlert(
        title: title.text,
        body: body.text,
        url: a == null ? '/' : '/news/${a.slug}',
        lang: lang == 'all' ? null : lang,
        breaking: breaking,
        articleSlug: a?.slug,
        image: a?.image,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on AuthException catch (e) {
      if (mounted) setState(() => error = tr(e.key, L));
    } catch (_) {
      if (mounted) setState(() => error = tr('action_failed', L));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Form(
            key: form,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr('send_alert', L), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<Article?>(
                    initialValue: article,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: tr('link_article', L),
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.link_rounded),
                    ),
                    items: [
                      DropdownMenuItem<Article?>(value: null, child: Text(tr('no_article', L))),
                      for (final a in recent)
                        DropdownMenuItem<Article?>(
                          value: a,
                          child: Text(a.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: busy ? null : _pick,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: title,
                    enabled: !busy,
                    maxLength: 160,
                    decoration: InputDecoration(labelText: tr('alert_title', L), border: const OutlineInputBorder()),
                    validator: (v) => (v ?? '').trim().length < 3 ? tr('alert_title_short', L) : null,
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: body,
                    enabled: !busy,
                    maxLength: 400,
                    minLines: 2,
                    maxLines: 5,
                    decoration: InputDecoration(labelText: tr('alert_body', L), border: const OutlineInputBorder()),
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      const ButtonSegment(value: 'si', label: Text('සිංහල')),
                      const ButtonSegment(value: 'en', label: Text('English')),
                      ButtonSegment(value: 'all', label: Text(tr('everyone', L))),
                    ],
                    selected: {lang},
                    onSelectionChanged: busy ? null : (x) => setState(() => lang = x.first),
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: breaking,
                    onChanged: busy ? null : (v) => setState(() => breaking = v),
                    title: Text(tr('mark_breaking', L)),
                    subtitle: Text(tr('mark_breaking_hint', L)),
                    secondary: const Icon(Icons.bolt_rounded, color: Brand.red),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        error!,
                        style: TextStyle(color: cs.error, fontWeight: FontWeight.w600),
                      ),
                    ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Brand.red, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(50)),
                    onPressed: busy ? null : _send,
                    icon: busy
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                        : const Icon(Icons.send_rounded),
                    label: Text(tr('send', L), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${tr('signed_in_as', L)} ${Account.I.email}',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
