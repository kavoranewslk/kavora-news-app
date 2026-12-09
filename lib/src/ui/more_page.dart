library;

import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../format.dart';
import '../i18n.dart';
import '../native.dart';
import '../state.dart';
import '../storage.dart';
import '../updater.dart';
import 'account_ui.dart';
import 'actions.dart';
import 'update_ui.dart';
import 'widgets.dart';

/// Turns alerts on/off (asks for the OS permission when needed).
Future<void> applyNotify(BuildContext context, bool on, {String? alertLang}) async {
  final s = AppState.I;
  final lang = alertLang ?? s.notifyLang;
  final ok = await Native.setNotify(on, lang);
  if (!ok) {
    s.setNotify(false);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('notify_denied', L)),
          action: SnackBarAction(label: tr('open_settings', L), textColor: Brand.gold, onPressed: Native.openNotificationSettings),
        ),
      );
    }
    return;
  }
  s.setNotify(on, alertLang: lang);
  if (on) {
    await Native.setAlertPrefs();
    Native.pollNow();
  }
}

class MorePage extends StatefulWidget {
  const MorePage({super.key});
  @override
  State<MorePage> createState() => _MorePageState();
}

class _MorePageState extends State<MorePage> {
  bool canPin = false, checking = false;
  String cacheSize = '';

  @override
  void initState() {
    super.initState();
    Native.canPinWidget().then((v) {
      if (mounted) setState(() => canPin = v);
    });
    _size();
  }

  Future<void> _size() async {
    final b = await Disk.cacheSize();
    if (mounted) setState(() => cacheSize = fileSize(b));
  }

  Future<void> _check() async {
    setState(() => checking = true);
    final found = await Updater.I.check(manual: true);
    if (!mounted) return;
    setState(() => checking = false);
    if (found && Updater.I.hasUpdate) {
      await showUpdatePrompt(context);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(Updater.I.phase == UpdatePhase.error ? tr('update_check_failed', L) : tr('up_to_date', L))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('more', L)), toolbarHeight: 60),
      body: ListenableBuilder(
        listenable: Listenable.merge([AppState.I, Updater.I]),
        builder: (context, _) {
          final s = AppState.I;
          final u = Updater.I;
          return Constrained(
            max: 760,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
              children: [
                _brandCard(context),
                const AccountCard(),
                if (u.hasUpdate) ...[
                  const SizedBox(height: 12),
                  Material(
                    color: const Color(0xFF12945F),
                    borderRadius: BorderRadius.circular(16),
                    child: ListTile(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      leading: const Icon(Icons.system_update_rounded, color: Colors.white),
                      title: Text(
                        '${tr('update_available', L)} · v${u.info!.version}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(tr('tap_to_update', L), style: const TextStyle(color: Colors.white70)),
                      trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white),
                      onTap: () => showUpdatePrompt(context),
                    ),
                  ),
                ],
                _group(tr('language', L), [
                  _seg<String>(
                    context,
                    icon: Icons.translate_rounded,
                    title: tr('app_language', L),
                    value: s.lang,
                    options: const [('si', 'සිංහල'), ('en', 'English')],
                    onChanged: (v) {
                      s.setLang(v);
                      Native.setWidgetLang(s.newsLang);
                    },
                  ),
                  _seg<String>(
                    context,
                    icon: Icons.newspaper_rounded,
                    title: tr('news_language', L),
                    value: s.newsLang,
                    options: [('si', 'සිංහල'), ('en', 'English'), ('all', tr('both', L))],
                    onChanged: (v) {
                      s.setNewsLang(v);
                      Native.setWidgetLang(v);
                    },
                  ),
                ]),
                _group(tr('notifications', L), [
                  SwitchListTile(
                    secondary: const Icon(Icons.notifications_active_outlined),
                    title: Text(tr('breaking_alerts', L)),
                    subtitle: Text(tr('breaking_alerts_hint', L)),
                    value: s.notify,
                    onChanged: (v) => applyNotify(context, v),
                  ),
                  if (s.notify)
                    _seg<String>(
                      context,
                      icon: Icons.filter_list_rounded,
                      title: tr('alert_language', L),
                      value: s.notifyLang,
                      options: [('si', 'සිංහල'), ('en', 'English'), ('all', tr('both', L))],
                      onChanged: (v) => applyNotify(context, true, alertLang: v),
                    ),
                  if (s.notify)
                    _seg<String>(
                      context,
                      icon: Icons.bolt_rounded,
                      title: tr('alert_type', L),
                      value: s.notifyKind,
                      options: [('all', tr('alert_type_all', L)), ('breaking', tr('alert_type_breaking', L))],
                      onChanged: (v) {
                        s.setAlertPrefs(kind: v);
                        Native.setAlertPrefs();
                      },
                    ),
                  if (s.notify) const _AlertCategories(),
                  if (s.notify)
                    SwitchListTile(
                      secondary: const Icon(Icons.bedtime_outlined),
                      title: Text(tr('quiet_hours', L)),
                      subtitle: Text(s.quiet ? '${_hh(s.quietFrom)} – ${_hh(s.quietTo)} · ${tr('quiet_hours_hint', L)}' : tr('quiet_hours_hint', L)),
                      value: s.quiet,
                      onChanged: (v) {
                        s.setAlertPrefs(quiet: v);
                        Native.setAlertPrefs();
                      },
                    ),
                  if (s.notify && s.quiet)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: _hourButton(context, tr('quiet_from', L), s.quietFrom, (h) {
                              s.setAlertPrefs(from: h);
                              Native.setAlertPrefs();
                            }),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _hourButton(context, tr('quiet_to', L), s.quietTo, (h) {
                              s.setAlertPrefs(to: h);
                              Native.setAlertPrefs();
                            }),
                          ),
                        ],
                      ),
                    ),
                ]),
                _group(tr('appearance', L), [
                  _seg<ThemeMode>(
                    context,
                    icon: Icons.contrast_rounded,
                    title: tr('theme', L),
                    value: s.theme,
                    options: [(ThemeMode.system, tr('system', L)), (ThemeMode.light, tr('light', L)), (ThemeMode.dark, tr('dark', L))],
                    onChanged: s.setTheme,
                  ),
                  ListTile(
                    leading: const Icon(Icons.format_size_rounded),
                    title: Text(tr('text_size', L)),
                    subtitle: Slider(
                      value: s.textScale,
                      min: .85,
                      max: 1.45,
                      divisions: 6,
                      label: '${(s.textScale * 100).round()}%',
                      onChanged: s.setTextScale,
                    ),
                  ),
                  if (canPin)
                    ListTile(
                      leading: const Icon(Icons.widgets_outlined),
                      title: Text(tr('add_widget', L)),
                      subtitle: Text(tr('add_widget_hint', L)),
                      onTap: Native.pinWidget,
                    ),
                ]),
                _group(tr('app_updates', L), [
                  ListTile(
                    leading: const Icon(Icons.info_outline_rounded),
                    title: Text('${tr('version', L)} ${s.version}'),
                    subtitle: Text(Native.platformName),
                    trailing: checking
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                        : TextButton(onPressed: _check, child: Text(tr('check_updates', L))),
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.update_rounded),
                    title: Text(tr('auto_check', L)),
                    value: s.autoUpdate,
                    onChanged: s.setAutoUpdate,
                  ),
                ]),
                _group(tr('storage', L), [
                  ListTile(
                    leading: const Icon(Icons.cleaning_services_outlined),
                    title: Text(tr('clear_cache', L)),
                    subtitle: Text(cacheSize),
                    onTap: () async {
                      await Disk.clearCache();
                      await _size();
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('cache_cleared', L))));
                    },
                  ),
                ]),
                _group(tr('about', L), [
                  ListTile(
                    leading: const Icon(Icons.language_rounded),
                    title: Text(tr('website', L)),
                    subtitle: const Text(K.siteHost),
                    onTap: () => openExternal(K.site),
                  ),
                  ListTile(
                    leading: const Icon(Icons.smart_display_outlined, color: Color(0xFFFF0033)),
                    title: const Text('YouTube'),
                    subtitle: const Text('@kavoranewstv'),
                    onTap: () => openExternal(K.youtubeSubscribe),
                  ),
                  ListTile(
                    leading: const Icon(Icons.mail_outline_rounded),
                    title: Text(tr('contact', L)),
                    subtitle: const Text(K.email),
                    onTap: () => openExternal('mailto:${K.email}?subject=Kavora%20News%20App%20v${AppState.I.version}'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.share_outlined),
                    title: Text(tr('share_app', L)),
                    onTap: () => shareText(context, '${tr('share_app_text', L)}\n${K.appPage}'),
                  ),
                  ListTile(leading: const Icon(Icons.privacy_tip_outlined), title: Text(tr('privacy', L)), onTap: () => openExternal('${K.site}/privacy.html')),
                  ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: Text(tr('licenses', L)),
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: 'Kavora News',
                      applicationVersion: s.version,
                      applicationIcon: Padding(padding: const EdgeInsets.all(12), child: Image.asset('assets/brand/icon.png', width: 56)),
                    ),
                  ),
                ]),
                const SizedBox(height: 20),
                Center(
                  child: Text('© ${DateTime.now().year} Kavora News · ${tr('made_in_lk', L)}', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  static String _hh(int h) => '${h.toString().padLeft(2, '0')}:00';

  Widget _hourButton(BuildContext context, String label, int hour, ValueChanged<int> onPicked) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    onPressed: () async {
      final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: hour, minute: 0),
        helpText: label,
        initialEntryMode: TimePickerEntryMode.dial,
      );
      if (t != null) {
        onPicked(t.hour);
        await Native.setAlertPrefs();
      }
    },
    child: Column(
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 2),
        Text(
          _hh(hour),
          style: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w800, fontSize: 18),
        ),
      ],
    ),
  );

  Widget _brandCard(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      gradient: const LinearGradient(colors: [Brand.navy, Brand.navy2], begin: Alignment.topLeft, end: Alignment.bottomRight),
    ),
    child: Row(
      children: [
        const KLogo(height: 34, onDark: true),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(20)),
          child: Text(
            'v${AppState.I.version}',
            style: const TextStyle(color: Colors.white, fontFamily: 'Inter', fontWeight: FontWeight.w700, fontSize: 12.5),
          ),
        ),
      ],
    ),
  );

  Widget _group(String title, List<Widget> children) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 22, 6, 8),
          child: Text(
            title.toUpperCase(),
            style: TextStyle(color: cs.primary, fontWeight: FontWeight.w800, fontSize: 12.5, letterSpacing: .6),
          ),
        ),
        Card(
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
              for (var i = 0; i < children.length; i++) ...[if (i > 0) Divider(height: 1, indent: 56, color: cs.outlineVariant), children[i]],
            ],
          ),
        ),
      ],
    );
  }

  Widget _seg<T>(
    BuildContext context, {
    required IconData icon,
    required String title,
    required T value,
    required List<(T, String)> options,
    required ValueChanged<T> onChanged,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 22),
            const SizedBox(width: 16),
            Text(title, style: Theme.of(context).textTheme.bodyLarge),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<T>(
            showSelectedIcon: false,
            segments: [
              for (final (v, l) in options)
                ButtonSegment(
                  value: v,
                  label: Text(l, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
            ],
            selected: {value},
            onSelectionChanged: (x) => onChanged(x.first),
          ),
        ),
      ],
    ),
  );
}

/// Which news categories may send alerts (none selected = all).
class _AlertCategories extends StatelessWidget {
  const _AlertCategories();

  @override
  Widget build(BuildContext context) {
    final s = AppState.I;
    final cs = Theme.of(context).colorScheme;
    void toggle(String key) {
      final next = [...s.notifyCats];
      next.contains(key) ? next.remove(key) : next.add(key);
      // Selecting every category is the same as "all".
      s.setNotifyCats(next.length == categories.length ? [] : next);
      Native.setAlertPrefs();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.category_outlined, color: cs.onSurfaceVariant),
              const SizedBox(width: 16),
              Expanded(child: Text(tr('alert_categories', L), style: Theme.of(context).textTheme.bodyLarge)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 40, top: 2, bottom: 8),
            child: Text(
              s.notifyCats.isEmpty ? tr('alert_categories_all', L) : tr('alert_categories_some', L),
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 40),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: Text(tr('all', L)),
                  selected: s.notifyCats.isEmpty,
                  onSelected: (_) {
                    s.setNotifyCats([]);
                    Native.setAlertPrefs();
                  },
                ),
                for (final c in categories)
                  FilterChip(
                    avatar: Icon(c.icon, size: 16, color: s.notifyCats.contains(c.key) ? Colors.white : c.color),
                    label: Text(c.label(L)),
                    selected: s.notifyCats.contains(c.key),
                    onSelected: (_) => toggle(c.key),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
