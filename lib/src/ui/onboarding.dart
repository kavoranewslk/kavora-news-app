library;

import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../i18n.dart';
import '../native.dart';
import '../state.dart';
import 'more_page.dart';

class Onboarding extends StatefulWidget {
  const Onboarding({super.key});
  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  int step = 0;
  String lang = AppState.I.lang;
  bool notify = true;

  Future<void> _finish() async {
    final s = AppState.I;
    s.setLang(lang);
    s.setNewsLang(lang == 'en' ? 'all' : 'si');
    Native.setWidgetLang(s.newsLang);
    if (notify) await applyNotify(context, true, alertLang: lang == 'en' ? 'all' : 'si');
    s.finishOnboarding();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Brand.navy, Color(0xFF07152A)]),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: const EdgeInsets.all(26),
                child: AnimatedSwitcher(duration: const Duration(milliseconds: 350), child: step == 0 ? _langStep() : _notifyStep()),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _langStep() => Column(key: const ValueKey(0), children: [
        const Spacer(),
        Image.asset('assets/brand/logo-dark.png', height: 64),
        const SizedBox(height: 26),
        const Text('ශ්‍රී ලංකාවේ විශ්වාසනීය පුවත්', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700, fontFamily: 'NotoSerifSinhala')),
        const SizedBox(height: 4),
        const Text("Sri Lanka's trusted news", style: TextStyle(color: Colors.white60, fontSize: 14)),
        const Spacer(),
        const Align(alignment: Alignment.centerLeft, child: Text('භාෂාව තෝරන්න  ·  Choose language', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600))),
        const SizedBox(height: 12),
        _option('si', 'සිංහල', 'පුවත් සහ ඇප් එක සිංහලෙන්'),
        const SizedBox(height: 10),
        _option('en', 'English', 'App in English, news in both languages'),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Brand.red, minimumSize: const Size.fromHeight(54)),
            onPressed: () => setState(() => step = 1),
            child: Text(tr('continue', lang)),
          ),
        ),
      ]);

  Widget _option(String v, String title, String sub) {
    final sel = lang == v;
    return Material(
      color: sel ? Colors.white : Colors.white10,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => lang = v),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: sel ? Brand.navy : Colors.white)),
                Text(sub, style: TextStyle(fontSize: 13, color: sel ? Colors.black54 : Colors.white60)),
              ]),
            ),
            Icon(sel ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: sel ? Brand.red : Colors.white54),
          ]),
        ),
      ),
    );
  }

  Widget _notifyStep() => Column(key: const ValueKey(1), children: [
        const Spacer(),
        Container(
          width: 110,
          height: 110,
          decoration: BoxDecoration(color: Brand.red.withValues(alpha: .18), shape: BoxShape.circle),
          child: const Icon(Icons.notifications_active_rounded, size: 54, color: Brand.gold),
        ),
        const SizedBox(height: 26),
        Text(tr('breaking_alerts', lang), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        Text(tr('onboard_notify', lang), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, height: 1.6)),
        const Spacer(),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Brand.red, minimumSize: const Size.fromHeight(54)),
            onPressed: () {
              notify = true;
              _finish();
            },
            icon: const Icon(Icons.notifications_rounded),
            label: Text(tr('enable_alerts', lang)),
          ),
        ),
        const SizedBox(height: 8),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Colors.white70),
          onPressed: () {
            notify = false;
            _finish();
          },
          child: Text(tr('not_now', lang)),
        ),
      ]);
}
