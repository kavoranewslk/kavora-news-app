library;

const _siMonths = ['ජනවාරි', 'පෙබරවාරි', 'මාර්තු', 'අප්‍රේල්', 'මැයි', 'ජූනි', 'ජූලි', 'අගෝස්තු', 'සැප්තැම්බර්', 'ඔක්තෝබර්', 'නොවැම්බර්', 'දෙසැම්බර්'];
const _enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _siDays = ['සඳුදා', 'අඟහරුවාදා', 'බදාදා', 'බ්‍රහස්පතින්දා', 'සිකුරාදා', 'සෙනසුරාදා', 'ඉරිදා'];
const _enDays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// Sri Lanka time (UTC+5:30) — the newsroom's clock, regardless of the device zone.
DateTime slTime(DateTime utc) => utc.toUtc().add(const Duration(hours: 5, minutes: 30));

String timeAgo(DateTime t, String lang, {DateTime? now}) {
  final n = (now ?? DateTime.now()).toUtc();
  final d = n.difference(t.toUtc());
  final si = lang != 'en';
  if (d.inSeconds < 60) return si ? 'දැන්' : 'just now';
  if (d.inMinutes < 60) return si ? 'මිනිත්තු ${d.inMinutes}කට පෙර' : '${d.inMinutes} min ago';
  if (d.inHours < 24) return si ? 'පැය ${d.inHours}කට පෙර' : '${d.inHours} h ago';
  if (d.inDays < 7) return si ? 'දින ${d.inDays}කට පෙර' : '${d.inDays} d ago';
  return shortDate(t, lang);
}

String shortDate(DateTime t, String lang) {
  final s = slTime(t);
  return lang == 'en' ? '${_enMonths[s.month - 1]} ${s.day}, ${s.year}' : '${s.year} ${_siMonths[s.month - 1]} ${s.day}';
}

String longDate(DateTime t, String lang) {
  final s = slTime(t);
  final hh = s.hour % 12 == 0 ? 12 : s.hour % 12;
  final mm = s.minute.toString().padLeft(2, '0');
  if (lang == 'en') return '${_enDays[s.weekday - 1]}, ${_enMonths[s.month - 1]} ${s.day}, ${s.year} · $hh:$mm ${s.hour < 12 ? 'AM' : 'PM'}';
  return '${s.year} ${_siMonths[s.month - 1]} ${s.day} · ${_siDays[s.weekday - 1]} · ${s.hour < 12 ? 'පෙ.ව.' : 'ප.ව.'} $hh.$mm';
}

String todayLine(String lang) {
  final s = slTime(DateTime.now().toUtc());
  return lang == 'en' ? '${_enDays[s.weekday - 1]}, ${_enMonths[s.month - 1]} ${s.day}' : '${_siMonths[s.month - 1]} ${s.day} · ${_siDays[s.weekday - 1]}';
}

String compactCount(int n) {
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(n >= 10000000 ? 0 : 1)}M';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(n >= 10000 ? 0 : 1)}K';
  return '$n';
}

String fileSize(int bytes) {
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
  if (bytes >= 1 << 10) return '${(bytes / (1 << 10)).toStringAsFixed(0)} KB';
  return '$bytes B';
}

/// Semantic version compare: returns <0, 0, >0.
int compareVersions(String a, String b) {
  List<int> p(String v) => v.replaceFirst(RegExp(r'^v'), '').split(RegExp(r'[.+-]')).take(3).map((e) => int.tryParse(e) ?? 0).toList()
    ..addAll(const [0, 0, 0]);
  final x = p(a), y = p(b);
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i].compareTo(y[i]);
  }
  return 0;
}

/// Quiet-hours check (hours 0–23, device local time). Wraps past midnight when from > to.
bool isQuietHour(int hour, int from, int to) {
  if (from == to) return false;
  return from < to ? (hour >= from && hour < to) : (hour >= from || hour < to);
}
