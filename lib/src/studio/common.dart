/// Small shared pieces for the Mobile Studio screens.
library;

import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../i18n.dart';
import '../state.dart';
import 'strings.dart';
import 'studio_api.dart';

/// Human message for any Studio/Auth error.
String errText(Object e) {
  if (e is StudioException) {
    final base = st(e.key);
    return e.key == 'err_server' && e.detail.isNotEmpty ? '$base: ${e.detail}' : base;
  }
  if (e is AuthException) return tr(e.key, L);
  return tr('action_failed', L);
}

void snack(BuildContext context, String m, {SnackBarAction? action}) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m), action: action));

Future<bool> confirm(BuildContext context, {required String title, String? body, required String ok, bool danger = true}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: body == null ? null : Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('cancel', L))),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(d).colorScheme.error) : null,
          onPressed: () => Navigator.pop(d, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r == true;
}

/// Section header (matches the admin panel style).
class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text.toUpperCase(),
            style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w800, fontSize: 12.5, letterSpacing: .6),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Outlined rounded card used across the Studio.
class StudioCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const StudioCard({super.key, required this.child, this.padding = EdgeInsets.zero});
  @override
  Widget build(BuildContext context) {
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
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Number tile for dashboards.
class StatTile extends StatelessWidget {
  final IconData icon;
  final String label, value;
  final Color color;
  final VoidCallback? onTap;
  const StatTile({super.key, required this.icon, required this.label, required this.value, required this.color, this.onTap});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 20),
              const Spacer(),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, height: 1.1)),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12, height: 1.2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Coloured pill: draft / scheduled / published / privacy.
class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const Pill(this.text, this.color, {super.key, this.icon});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: color.withValues(alpha: .14), borderRadius: BorderRadius.circular(99)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 12, color: color), const SizedBox(width: 4)],
        Text(
          text,
          style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
        ),
      ],
    ),
  );
}

const cDraft = Color(0xFF7A8699);
const cScheduled = Color(0xFF1D5FBF);
const cPublished = Color(0xFF0E8A5F);

Pill statePill(PubState s) => switch (s) {
  PubState.draft => Pill(st('st_draft'), cDraft, icon: Icons.edit_note_rounded),
  PubState.scheduled => Pill(st('st_scheduled'), cScheduled, icon: Icons.schedule_rounded),
  PubState.published => Pill(st('st_published'), cPublished, icon: Icons.check_circle_rounded),
};

Pill privacyPill(String p) => switch (p) {
  'public' => Pill(st('yt_public'), cPublished, icon: Icons.public_rounded),
  'unlisted' => Pill(st('yt_unlisted'), const Color(0xFFE07A10), icon: Icons.link_rounded),
  _ => Pill(st('yt_private'), cDraft, icon: Icons.lock_rounded),
};

/// "12 Dec, 5:00 pm" in Sri Lanka time (the newsroom's clock, whatever the phone says).
String slDateTime(DateTime t) {
  final d = t.toUtc().add(slOffset);
  const mSi = ['ජන', 'පෙබ', 'මාර්', 'අප්‍රේ', 'මැයි', 'ජූනි', 'ජූලි', 'අගෝ', 'සැප්', 'ඔක්', 'නොවැ', 'දෙසැ'];
  const mEn = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final mm = d.minute.toString().padLeft(2, '0');
  final ap = d.hour < 12 ? (L == 'en' ? 'am' : 'පෙ.ව.') : (L == 'en' ? 'pm' : 'ප.ව.');
  return L == 'en' ? '${d.day} ${mEn[d.month - 1]}, $h:$mm $ap' : '${mSi[d.month - 1]} ${d.day}, $ap $h:$mm';
}

/// Date + time picker that works in Sri Lanka time. Returns a UTC instant.
Future<DateTime?> pickSlDateTime(BuildContext context, {DateTime? initial, bool futureOnly = true}) async {
  final nowSl = DateTime.now().toUtc().add(slOffset);
  final initSl = (initial ?? DateTime.now().add(const Duration(hours: 1))).toUtc().add(slOffset);
  final day = await showDatePicker(
    context: context,
    initialDate: initSl.isBefore(nowSl) && futureOnly ? nowSl : initSl,
    firstDate: futureOnly ? DateTime(nowSl.year, nowSl.month, nowSl.day) : DateTime(2024),
    lastDate: DateTime(nowSl.year + 1, 12, 31),
  );
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: initSl.hour, minute: initSl.minute),
  );
  if (time == null) return null;
  // Treat the picked wall-clock as Sri Lanka time.
  return DateTime.utc(day.year, day.month, day.day, time.hour, time.minute).subtract(slOffset);
}

/// Busy overlay button helper.
class BusyIcon extends StatelessWidget {
  final double size;
  final Color? color;
  const BusyIcon({super.key, this.size = 18, this.color});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CircularProgressIndicator(strokeWidth: 2.2, color: color),
  );
}
