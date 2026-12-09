/// Studio → YouTube: connection, channel videos, analytics, automation, activity.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../config.dart';
import '../format.dart';
import '../state.dart';
import '../ui/actions.dart';
import '../net_image.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'strings.dart';
import 'studio_api.dart';
import 'yt_video_page.dart';

const ytRed = Color(0xFFFF0033);

class YoutubePage extends StatefulWidget {
  const YoutubePage({super.key});
  @override
  State<YoutubePage> createState() => _YoutubePageState();
}

class _YoutubePageState extends State<YoutubePage> with SingleTickerProviderStateMixin {
  Map<String, dynamic>? status;
  String? error;
  bool loading = true;
  late final tabs = TabController(length: 4, vsync: this);
  final _videosKey = GlobalKey<_VideosTabState>();
  final _rulesKey = GlobalKey<_RulesTabState>();

  bool get isAdminRole => Account.I.role == 'admin';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final s = await Studio.ytStatus();
      if (mounted) setState(() => status = s);
    } catch (e) {
      if (mounted) setState(() => error = errText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _connect() async {
    if (!isAdminRole) return snack(context, st('yt_admin_only'));
    try {
      final url = await Studio.ytConnectUrl();
      await openExternal(url);
      if (mounted) {
        snack(
          context,
          st('yt_connect_opened'),
          action: SnackBarAction(label: st('refresh'), onPressed: _load),
        );
      }
    } catch (e) {
      if (mounted) snack(context, errText(e));
    }
  }

  Future<void> _disconnect() async {
    if (!isAdminRole) return snack(context, st('yt_admin_only'));
    final ok = await confirm(context, title: st('yt_disconnect_q'), body: st('yt_disconnect_body'), ok: st('yt_disconnect'));
    if (!ok) return;
    try {
      await Studio.ytDisconnect();
      await _load();
    } catch (e) {
      if (mounted) snack(context, errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (loading && status == null) return const Center(child: CircularProgressIndicator());
    if (error != null && status == null) {
      return MessageView(icon: Icons.error_outline_rounded, title: error!, action: st('retry'), onAction: _load);
    }
    final s = status!;
    final conn = (s['connection'] as Map?)?.cast<String, dynamic>();
    if (s['connected'] != true || conn == null) {
      return ListView(
        children: [
          const SizedBox(height: 40),
          MessageView(
            icon: Icons.link_off_rounded,
            title: st('yt_not_connected'),
            body: s['configured'] == false ? 'Server: Google client not configured' : st('yt_not_connected_body'),
            action: isAdminRole && s['configured'] != false ? st('yt_connect') : st('refresh'),
            onAction: isAdminRole && s['configured'] != false ? _connect : _load,
          ),
        ],
      );
    }
    final lastErr = '${conn['last_error'] ?? ''}';
    return Column(
      children: [
        Material(
          color: cs.surfaceContainerLow,
          child: Constrained(
            max: 1000,
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: ytRed,
                foregroundImage: '${conn['channel_thumb'] ?? ''}'.isEmpty ? null : NetworkImage('${conn['channel_thumb']}'),
                child: const Icon(Icons.smart_display_rounded, color: Colors.white),
              ),
              title: Text('${conn['channel_title'] ?? 'YouTube'}', style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(
                lastErr.isNotEmpty ? '⚠ $lastErr' : '${st('yt_connected_as')} · ${conn['channel_handle'] ?? ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: lastErr.isNotEmpty ? cs.error : cPublished, fontSize: 12.5),
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (v) => switch (v) {
                  'studio' => openExternal('https://studio.youtube.com/channel/${conn['channel_id']}'),
                  'channel' => openExternal('https://www.youtube.com/channel/${conn['channel_id']}'),
                  'reconnect' => _connect(),
                  'disconnect' => _disconnect(),
                  _ => null,
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'studio', child: Text('YouTube Studio')),
                  PopupMenuItem(value: 'channel', child: Text(st('yt_channel'))),
                  if (isAdminRole) PopupMenuItem(value: 'reconnect', child: Text(st('yt_connect'))),
                  if (isAdminRole)
                    PopupMenuItem(
                      value: 'disconnect',
                      child: Text(st('yt_disconnect'), style: TextStyle(color: cs.error)),
                    ),
                ],
              ),
            ),
          ),
        ),
        TabBar(
          controller: tabs,
          isScrollable: MediaQuery.sizeOf(context).width < 420,
          tabAlignment: MediaQuery.sizeOf(context).width < 420 ? TabAlignment.start : null,
          tabs: [
            Tab(text: st('yt_videos')),
            Tab(text: st('yt_analytics')),
            Tab(text: st('yt_automation')),
            Tab(text: st('yt_activity')),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: tabs,
            children: [
              _VideosTab(key: _videosKey, onRule: _newRule),
              const _AnalyticsTab(),
              _RulesTab(key: _rulesKey, videos: () => _videosKey.currentState?.items ?? const [], onNew: () => _newRule(null)),
              const _ActivityTab(),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _newRule(YtVideo? v) async {
    final videos = _videosKey.currentState?.items ?? const <YtVideo>[];
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => RuleComposer(videos: videos, video: v),
    );
    if (ok == true && mounted) {
      snack(context, st('yt_rule_created'));
      tabs.animateTo(2);
      _rulesKey.currentState?.load();
    }
  }
}

// ---------------------------------------------------------------- videos tab

class _VideosTab extends StatefulWidget {
  final void Function(YtVideo) onRule;
  const _VideosTab({super.key, required this.onRule});
  @override
  State<_VideosTab> createState() => _VideosTabState();
}

class _VideosTabState extends State<_VideosTab> with AutomaticKeepAliveClientMixin {
  List<YtVideo> items = [];
  String? next, error;
  bool loading = true, loadingMore = false;
  ChannelInfo? channel;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final ch = await Studio.channel(refresh: true);
      final (v, n) = await Studio.channelVideos();
      if (!mounted) return;
      setState(() {
        channel = ch;
        items = v;
        next = n;
      });
    } catch (e) {
      if (mounted) setState(() => error = errText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _more() async {
    if (next == null || loadingMore) return;
    setState(() => loadingMore = true);
    try {
      final (v, n) = await Studio.channelVideos(pageToken: next);
      if (!mounted) return;
      setState(() {
        items.addAll(v);
        next = n;
      });
    } catch (e) {
      if (mounted) snack(context, errText(e));
    } finally {
      if (mounted) setState(() => loadingMore = false);
    }
  }

  Future<void> _open(YtVideo v) async {
    final changed = await Navigator.of(context).push<YtVideo>(
      MaterialPageRoute(
        builder: (_) => YtVideoPage(video: v, onRule: widget.onRule),
      ),
    );
    if (changed != null && mounted) {
      setState(() {
        final i = items.indexWhere((x) => x.id == v.id);
        if (i >= 0) items[i] = changed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cs = Theme.of(context).colorScheme;
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) return MessageView(icon: Icons.error_outline_rounded, title: error!, action: st('retry'), onAction: load);
    final ch = channel;
    return RefreshIndicator(
      onRefresh: load,
      child: Constrained(
        max: 1000,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 100),
          itemCount: items.length + 2,
          itemBuilder: (c, i) {
            if (i == 0) {
              if (ch == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(child: _mini(Icons.people_alt_rounded, compactCount(ch.subscribers), st('yt_subs'), ytRed, cs)),
                    const SizedBox(width: 8),
                    Expanded(child: _mini(Icons.visibility_rounded, compactCount(ch.views), st('st_views'), Brand.gold, cs)),
                    const SizedBox(width: 8),
                    Expanded(child: _mini(Icons.video_library_rounded, compactCount(ch.videos), st('yt_videos'), cScheduled, cs)),
                  ],
                ),
              );
            }
            if (i == items.length + 1) {
              if (next == null) return const SizedBox(height: 8);
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: loadingMore ? const CircularProgressIndicator() : OutlinedButton(onPressed: _more, child: Text(st('load_more'))),
                ),
              );
            }
            final v = items[i - 1];
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: StudioCard(
                child: InkWell(
                  onTap: () => _open(v),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 120,
                            height: 68,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                NetImage(v.thumb, decodeWidth: 260),
                                if (v.seconds > 0)
                                  Positioned(
                                    right: 4,
                                    bottom: 4,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                      decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(4)),
                                      child: Text(
                                        _dur(v.seconds),
                                        style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                v.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, height: 1.3),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (v.isScheduled) Pill(slDateTime(v.publishAt!), cScheduled, icon: Icons.schedule_rounded) else privacyPill(v.privacy),
                                  if (v.isShort) Pill(st('yt_short'), ytRed),
                                  Text(
                                    '${compactCount(v.views)} ${st('views')} · ${timeAgo(v.publishedAt ?? DateTime.now(), L)}',
                                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _mini(IconData icon, String value, String label, Color color, ColorScheme cs) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    decoration: BoxDecoration(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: cs.outlineVariant),
    ),
    child: Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

String _dur(int s) {
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, x = s % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(x)}' : '$m:${two(x)}';
}

// ------------------------------------------------------------- analytics tab

class _AnalyticsTab extends StatefulWidget {
  const _AnalyticsTab();
  @override
  State<_AnalyticsTab> createState() => _AnalyticsTabState();
}

class _AnalyticsTabState extends State<_AnalyticsTab> with AutomaticKeepAliveClientMixin {
  int days = 28;
  Map<String, dynamic>? data;
  String? error;
  bool loading = true;

  @override
  bool get wantKeepAlive => true;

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
      final d = await Studio.ytAnalytics(days);
      if (mounted) setState(() => data = d);
    } catch (e) {
      if (mounted) setState(() => error = errText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cs = Theme.of(context).colorScheme;
    final daily = ((data?['daily'] as List?) ?? const []).whereType<Map>().toList();
    final top = ((data?['top'] as List?) ?? const []).whereType<Map>().toList();
    num sum(String k) => daily.fold<num>(0, (a, r) => a + ((r[k] as num?) ?? 0));
    final w = MediaQuery.sizeOf(context).width;
    return RefreshIndicator(
      onRefresh: _load,
      child: Constrained(
        max: 1000,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 100),
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final d in const [7, 28, 90, 365])
                  ChoiceChip(
                    label: Text('$d ${st('yt_days')}'),
                    selected: days == d,
                    onSelected: loading
                        ? null
                        : (_) {
                            setState(() => days = d);
                            _load();
                          },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (loading)
              const Padding(
                padding: EdgeInsets.only(top: 60),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (error != null)
              MessageView(icon: Icons.error_outline_rounded, title: error!, action: st('retry'), onAction: _load)
            else ...[
              GridView(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: w >= 700 ? 4 : 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  mainAxisExtent: 100,
                ),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  StatTile(icon: Icons.visibility_rounded, label: st('st_views'), value: compactCount(sum('views').toInt()), color: Brand.gold),
                  StatTile(icon: Icons.schedule_rounded, label: st('yt_watch_hours'), value: (sum('minutes') / 60).toStringAsFixed(1), color: cScheduled),
                  StatTile(
                    icon: Icons.person_add_alt_1_rounded,
                    label: st('yt_new_subs'),
                    value: '${sum('subs') >= 0 ? '+' : ''}${sum('subs').toInt()}',
                    color: ytRed,
                  ),
                  StatTile(icon: Icons.thumb_up_alt_rounded, label: st('yt_likes'), value: compactCount(sum('likes').toInt()), color: cPublished),
                ],
              ),
              SectionTitle(st('yt_daily_views')),
              StudioCard(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 10),
                child: sum('views') == 0
                    ? SizedBox(
                        height: 120,
                        child: Center(
                          child: Text(
                            st('yt_no_data'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: cs.onSurfaceVariant),
                          ),
                        ),
                      )
                    : Column(
                        children: [
                          SizedBox(
                            height: 160,
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _BarsPainter([for (final r in daily) ((r['views'] as num?) ?? 0).toDouble()], ytRed, cs.outlineVariant),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Text('${daily.first['day']}', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                              const Spacer(),
                              Text('${daily.last['day']}', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                            ],
                          ),
                        ],
                      ),
              ),
              if (top.isNotEmpty) ...[
                SectionTitle(st('yt_top_videos')),
                StudioCard(
                  child: Column(
                    children: [
                      for (final (i, t) in top.indexed) ...[
                        if (i > 0) const Divider(height: 1, indent: 16),
                        ListTile(
                          dense: true,
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(width: 64, height: 36, child: NetImage(ytThumb('${t['id']}'), decodeWidth: 140)),
                          ),
                          title: Text(
                            '${t['title']}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${compactCount(((t['views'] as num?) ?? 0).toInt())} ${st('views')} · ${st('yt_avg')} ${_dur(((t['avg'] as num?) ?? 0).toInt())}',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          onTap: () => openExternal('https://youtu.be/${t['id']}'),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  final List<double> values;
  final Color color, grid;
  _BarsPainter(this.values, this.color, this.grid);

  @override
  void paint(Canvas canvas, Size size) {
    final maxV = values.fold<double>(0, math.max);
    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = size.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), g);
    }
    if (values.isEmpty || maxV <= 0) return;
    final n = values.length;
    final slot = size.width / n;
    final bw = math.max(1.0, slot * .7);
    final p = Paint()..color = color;
    for (var i = 0; i < n; i++) {
      final h = size.height * (values[i] / maxV);
      final x = i * slot + (slot - bw) / 2;
      canvas.drawRRect(
        RRect.fromRectAndCorners(Rect.fromLTWH(x, size.height - h, bw, h), topLeft: const Radius.circular(3), topRight: const Radius.circular(3)),
        p,
      );
    }
    final tp = TextPainter(
      text: TextSpan(
        text: compactCount(maxV.round()),
        style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.w700),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, const Offset(2, 2));
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.values != values || old.color != color;
}

// --------------------------------------------------------------- rules tab

class _RulesTab extends StatefulWidget {
  final List<YtVideo> Function() videos;
  final VoidCallback onNew;
  const _RulesTab({super.key, required this.videos, required this.onNew});
  @override
  State<_RulesTab> createState() => _RulesTabState();
}

class _RulesTabState extends State<_RulesTab> with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> rules = [];
  String? error;
  bool loading = true;
  final Set<String> _running = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await Studio.rules();
      if (mounted) setState(() => rules = r);
    } catch (e) {
      if (mounted) setState(() => error = errText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _toggle(Map<String, dynamic> r, bool v) async {
    setState(() => r['enabled'] = v);
    try {
      await Studio.setRuleEnabled('${r['id']}', v);
    } catch (e) {
      if (!mounted) return;
      setState(() => r['enabled'] = !v);
      snack(context, errText(e));
    }
  }

  Future<void> _run(Map<String, dynamic> r) async {
    final id = '${r['id']}';
    setState(() => _running.add(id));
    try {
      final res = await Studio.runRule(id);
      final first = ((res['results'] as List?) ?? const []).whereType<Map>().firstOrNull;
      if (!mounted) return;
      snack(context, first == null || first['ok'] == true ? '${st('yt_ran')} ✓' : '${first['error']}');
      await load();
    } catch (e) {
      if (mounted) snack(context, errText(e));
    } finally {
      if (mounted) setState(() => _running.remove(id));
    }
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final ok = await confirm(context, title: '${st('delete')}?', body: '${r['name']}', ok: st('delete'));
    if (!ok || !mounted) return;
    setState(() => rules.remove(r));
    try {
      await Studio.deleteRule('${r['id']}');
    } catch (e) {
      if (!mounted) return;
      snack(context, errText(e));
      load();
    }
  }

  String _actionLabel(String a) => switch (a) {
    'publish' => st('yt_act_publish'),
    'privacy' => st('yt_act_privacy'),
    'update' => st('yt_act_update'),
    'thumbnail' => st('yt_thumbnail'),
    _ => a,
  };

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cs = Theme.of(context).colorScheme;
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) return MessageView(icon: Icons.error_outline_rounded, title: error!, action: st('retry'), onAction: load);
    return RefreshIndicator(
      onRefresh: load,
      child: Constrained(
        max: 1000,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 100),
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const ValueKey('yt-new-rule'),
                onPressed: widget.onNew,
                icon: const Icon(Icons.add_rounded),
                label: Text(st('yt_add_rule')),
              ),
            ),
            const SizedBox(height: 8),
            if (rules.isEmpty)
              MessageView(icon: Icons.auto_mode_rounded, title: st('yt_no_rules'), body: st('yt_no_rules_body'))
            else
              for (final r in rules)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: StudioCard(
                    child: Column(
                      children: [
                        SwitchListTile(
                          value: r['enabled'] == true,
                          onChanged: (v) => _toggle(r, v),
                          title: Text(
                            '${r['name']}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                          subtitle: Text(
                            [
                              _actionLabel('${r['action']}'),
                              if (r['repeat_minutes'] != null) '↻ ${_repeatLabel((r['repeat_minutes'] as num).toInt())}',
                              '${st('yt_next')}: ${slDateTime(DateTime.tryParse('${r['run_at']}') ?? DateTime.now())}',
                            ].join(' · '),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 4, 6),
                          child: Row(
                            children: [
                              if (r['last_status'] != null)
                                Pill(
                                  '${r['last_status']} · ${r['runs'] ?? 0} ${st('yt_runs')}',
                                  r['last_status'] == 'ok' ? cPublished : cs.error,
                                  icon: r['last_status'] == 'ok' ? Icons.check_rounded : Icons.error_outline_rounded,
                                ),
                              const Spacer(),
                              IconButton(
                                tooltip: st('yt_run_now'),
                                onPressed: _running.contains('${r['id']}') ? null : () => _run(r),
                                icon: _running.contains('${r['id']}') ? const BusyIcon() : const Icon(Icons.play_arrow_rounded),
                              ),
                              IconButton(
                                tooltip: st('delete'),
                                onPressed: () => _delete(r),
                                icon: Icon(Icons.delete_outline_rounded, color: cs.error),
                              ),
                            ],
                          ),
                        ),
                        if ('${r['last_error'] ?? ''}'.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                            child: Text('${r['last_error']}', style: TextStyle(color: cs.error, fontSize: 12)),
                          ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

String _repeatLabel(int m) => m == 1440
    ? st('yt_repeat_daily')
    : m == 10080
    ? st('yt_repeat_weekly')
    : '${m}m';

/// Bottom sheet that creates a `yt_rules` row.
class RuleComposer extends StatefulWidget {
  final List<YtVideo> videos;
  final YtVideo? video;
  const RuleComposer({super.key, required this.videos, this.video});
  @override
  State<RuleComposer> createState() => _RuleComposerState();
}

class _RuleComposerState extends State<RuleComposer> {
  late YtVideo? video = widget.video ?? (widget.videos.isEmpty ? null : widget.videos.first);
  String action = 'publish', privacy = 'unlisted', descMode = 'append';
  int? repeat;
  late DateTime runAt = _nextSlot();
  final name = TextEditingController(), newTitle = TextEditingController(), desc = TextEditingController();
  bool saving = false;
  String? error;

  static DateTime _nextSlot() {
    final sl = DateTime.now().toUtc().add(slOffset);
    final next = DateTime.utc(sl.year, sl.month, sl.day, 17).subtract(slOffset);
    return next.isAfter(DateTime.now()) ? next : next.add(const Duration(days: 1));
  }

  @override
  void dispose() {
    name.dispose();
    newTitle.dispose();
    desc.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _patch() => switch (action) {
    'publish' => <String, dynamic>{},
    'privacy' => {'privacyStatus': privacy},
    'update' =>
      newTitle.text.trim().isEmpty && desc.text.trim().isEmpty
          ? null
          : {
              if (newTitle.text.trim().isNotEmpty) 'title': newTitle.text.trim(),
              if (desc.text.trim().isNotEmpty) ...{'description': desc.text, 'description_mode': descMode},
            },
    _ => null,
  };

  Future<void> _create() async {
    final p = _patch();
    if (video == null || p == null) return setState(() => error = st('yt_rule_need'));
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await Studio.createRule(name: name.text, video: video!, action: action, patch: p, runAt: runAt, repeatMinutes: repeat);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = errText(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final vids = {
      for (final v in [?widget.video, ...widget.videos]) v.id: v,
    }.values.toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(st('yt_add_rule'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            if (vids.isEmpty)
              Text(st('st_no_videos'), style: TextStyle(color: cs.error))
            else
              DropdownButtonFormField<String>(
                initialValue: video?.id,
                isExpanded: true,
                decoration: InputDecoration(labelText: st('yt_rule_video'), border: const OutlineInputBorder()),
                items: [
                  for (final v in vids)
                    DropdownMenuItem(
                      value: v.id,
                      child: Text(v.title, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (id) => setState(() => video = vids.firstWhere((v) => v.id == id)),
              ),
            const SizedBox(height: 14),
            Text(st('yt_rule_action'), style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'publish', label: Text(st('yt_act_publish')), icon: const Icon(Icons.public_rounded)),
                ButtonSegment(value: 'privacy', label: Text(st('yt_visibility')), icon: const Icon(Icons.lock_open_rounded)),
                ButtonSegment(value: 'update', label: Text(st('yt_details')), icon: const Icon(Icons.edit_rounded)),
              ],
              selected: {action},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => action = s.first),
            ),
            const SizedBox(height: 12),
            if (action == 'privacy')
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'public', label: Text(st('yt_public'))),
                  ButtonSegment(value: 'unlisted', label: Text(st('yt_unlisted'))),
                  ButtonSegment(value: 'private', label: Text(st('yt_private'))),
                ],
                selected: {privacy},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => privacy = s.first),
              ),
            if (action == 'update') ...[
              TextField(
                controller: newTitle,
                maxLength: 100,
                decoration: InputDecoration(labelText: st('yt_rule_new_title'), border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: desc,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(labelText: st('yt_rule_desc'), border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'append', label: Text(st('yt_desc_append'))),
                  ButtonSegment(value: 'prepend', label: Text(st('yt_desc_prepend'))),
                  ButtonSegment(value: 'replace', label: Text(st('yt_desc_replace'))),
                ],
                selected: {descMode},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => descMode = s.first),
              ),
            ],
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_rounded),
              title: Text(st('yt_rule_when')),
              subtitle: Text(slDateTime(runAt)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                final t = await pickSlDateTime(context, initial: runAt);
                if (t != null) setState(() => runAt = t);
              },
            ),
            Text(st('yt_rule_repeat'), style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final (m, l) in [(null, st('yt_repeat_none')), (1440, st('yt_repeat_daily')), (10080, st('yt_repeat_weekly'))])
                  ChoiceChip(label: Text(l), selected: repeat == m, onSelected: (_) => setState(() => repeat = m)),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: name,
              decoration: InputDecoration(labelText: st('yt_rule_name'), border: const OutlineInputBorder(), isDense: true),
            ),
            if (error != null) ...[const SizedBox(height: 10), Text(error!, style: TextStyle(color: cs.error))],
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: saving || vids.isEmpty ? null : _create,
              icon: saving ? const BusyIcon(color: Colors.white) : const Icon(Icons.auto_mode_rounded),
              label: Text(st('yt_create')),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ activity tab

class _ActivityTab extends StatefulWidget {
  const _ActivityTab();
  @override
  State<_ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends State<_ActivityTab> with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> items = [];
  String? error;
  bool loading = true;

  @override
  bool get wantKeepAlive => true;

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
      final r = await Studio.activity();
      if (mounted) setState(() => items = r);
    } catch (e) {
      if (mounted) setState(() => error = errText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cs = Theme.of(context).colorScheme;
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) return MessageView(icon: Icons.error_outline_rounded, title: error!, action: st('retry'), onAction: _load);
    if (items.isEmpty) return MessageView(icon: Icons.history_rounded, title: st('yt_no_activity'));
    return RefreshIndicator(
      onRefresh: _load,
      child: Constrained(
        max: 1000,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 60),
          itemCount: items.length,
          separatorBuilder: (_, _) => const Divider(height: 1, indent: 56),
          itemBuilder: (c, i) {
            final a = items[i];
            final ok = a['ok'] != false;
            final details = a['details'];
            final d = details is Map && details.isNotEmpty ? details.entries.take(2).map((e) => '${e.key}: ${e.value}').join(' · ') : '';
            return ListTile(
              leading: Icon(ok ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded, color: ok ? cPublished : cs.error),
              title: Text('${a['action']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
              subtitle: Text(
                [
                  timeAgo(DateTime.tryParse('${a['at']}') ?? DateTime.now(), L),
                  if ('${a['actor'] ?? ''}'.isNotEmpty) '${a['actor']}',
                  if (a['video_id'] != null) '${a['video_id']}',
                  if (d.isNotEmpty) d,
                ].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
              onTap: a['video_id'] == null ? null : () => openExternal('https://youtu.be/${a['video_id']}'),
            );
          },
        ),
      ),
    );
  }
}
