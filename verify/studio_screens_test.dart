// Renders the Mobile Studio + YouTube panel (live data) to PNGs in verify/shots/.
// One demo *draft* is created for the list/editor shots and deleted afterwards.
// Nothing is published; YouTube is only read.
// Run: ADMIN_PW=... SB_SERVICE=... flutter test verify/studio_screens_test.dart --update-goldens
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kavora_news/src/account.dart';
import 'package:kavora_news/src/config.dart';
import 'package:kavora_news/src/state.dart';
import 'package:kavora_news/src/studio/editor_page.dart';
import 'package:kavora_news/src/studio/studio_api.dart';
import 'package:kavora_news/src/studio/studio_page.dart';
import 'package:kavora_news/src/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

const _k = ValueKey('shot');
final _nav = GlobalKey<NavigatorState>();

Future<void> settle(WidgetTester t, {int rounds = 3, int ms = 900}) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
    await t.pump(const Duration(milliseconds: 400));
  }
}

Future<void> size(WidgetTester t, double h, {double w = 390}) async {
  // Both: the surface we capture and the size MediaQuery reports (layout breakpoints).
  t.view.physicalSize = Size(w, h);
  t.view.devicePixelRatio = 1;
  await (t.binding as LiveTestWidgetsFlutterBinding).setSurfaceSize(Size(w, h));
}

Future<void> show(WidgetTester t, Widget home, {double h = 844, double w = 390}) async {
  await size(t, h, w: w);
  await t.pumpWidget(
    RepaintBoundary(
      key: _k,
      child: ListenableBuilder(
        listenable: AppState.I,
        builder: (_, _) => MaterialApp(
          navigatorKey: _nav,
          debugShowCheckedModeBanner: false,
          theme: KTheme.build(Brightness.light),
          darkTheme: KTheme.build(Brightness.dark),
          themeMode: AppState.I.theme,
          home: home,
        ),
      ),
    ),
  );
  await settle(t, rounds: 5);
}

Future<void> snap(String name) => expectLater(find.byKey(_k), matchesGoldenFile('shots/$name.png'));

Future<void> finish(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 5));
}

void main() {
  final binding = LiveTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  final tag = 'shot-studio-${DateTime.now().millisecondsSinceEpoch}';
  late StudioArticle demo;
  final ownerFilter = 'user_id=eq.e448e1ec-1acd-41ff-a0e1-d7364eb19b3a';
  late List<dynamic> ownerBookmarks, ownerSettings;

  setUpAll(() async {
    await bootApp();
    await loadFonts();
    // Signing in syncs the owner's real settings: snapshot them and put them back afterwards.
    ownerBookmarks = await serviceGet('bookmarks?select=*&$ownerFilter');
    ownerSettings = await serviceGet('user_settings?select=*&$ownerFilter');
    await Account.I.signIn(K.email, env('ADMIN_PW'));
    expect(Account.I.isAdmin, isTrue);
    for (var i = 0; i < 60 && Account.I.syncing; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    demo = await Studio.save(
      StudioArticle(
        slug: tag,
        title: 'දකුණු මුහුදේ සුළි කුණාටු අනතුරු ඇඟවීම — ධීවර කටයුතු තහනම්',
        category: 'local',
        imageUrl: 'https://i.ytimg.com/vi/WVspzO1lCOE/hqdefault.jpg',
        imageCaption: 'රූප: Kavora News ඩිජිටල් නිදර්ශන',
        youtubeId: 'WVspzO1lCOE',
        breaking: true,
        body: '## හම්බන්තොට සිට කි.මී. 320ක් ගිනිකොනින්\n\nගැඹුරු අවපීඩනය **බටහිර-නිරිත** දෙසට ගමන් කරමින් දෙසැම්බර් 9 වන විට සුළි කුණාටුවක් බවට පත්වේ.\n\n- පොතුවිල් සිට ගාල්ල දක්වා ධීවර කටයුතු තහනම්\n- රතු අනතුරු ඇඟවීම TCA/26/12/08/01\n\n> කාලගුණ විද්‍යා දෙපාර්තමේන්තුව',
      ),
      publish: false,
    );
  });

  tearDownAll(() async {
    final svc = {'apikey': env('SB_SERVICE'), 'Authorization': 'Bearer ${env('SB_SERVICE')}'};
    await http.delete(Uri.parse('${K.sbUrl}/rest/v1/articles?slug=like.shot-studio-*'), headers: svc);
    expect(await serviceGet('articles?select=id&slug=like.shot-studio-*'), isEmpty);
    await Account.I.signOut();
    await restoreRows('bookmarks', ownerFilter, ownerBookmarks, conflict: 'user_id,slug');
    await restoreRows('user_settings', ownerFilter, ownerSettings, conflict: 'user_id');
  });

  testWidgets('16/17 studio dashboard + articles (si)', (t) async {
    AppState.I.setLang('si');
    await show(t, const StudioPage(), h: 1100);
    await snap('16_studio_dashboard');
    await t.tap(find.byIcon(Icons.article_outlined));
    await settle(t, rounds: 4);
    await snap('17_studio_articles');
    await finish(t);
  });

  testWidgets('18/19 editor: draft + markdown preview', (t) async {
    AppState.I.setLang('si');
    await show(t, EditorPage(article: demo), h: 1700);
    await snap('18_studio_editor');
    await t.tap(find.text('පෙරදසුන'));
    await settle(t, rounds: 2);
    await snap('19_studio_editor_preview');
    await finish(t);
  });

  testWidgets('20/21/22/23 YouTube: videos, video editor, analytics, automation', (t) async {
    AppState.I.setLang('si');
    await show(t, const StudioPage(initialTab: 3), h: 1100);
    await settle(t, rounds: 3);
    await snap('20_youtube_videos');
    await t.tap(find.textContaining('රෝවිං').first);
    await settle(t, rounds: 3);
    await size(t, 1500);
    await settle(t, rounds: 1);
    await snap('21_youtube_video_edit');
    _nav.currentState!.pop();
    await settle(t, rounds: 2);
    await size(t, 1100);
    await t.tap(find.text('විශ්ලේෂණ'));
    await settle(t, rounds: 6);
    await snap('22_youtube_analytics');
    await t.tap(find.text('ස්වයංක්‍රීය'));
    await settle(t, rounds: 3);
    await t.tap(find.byKey(const ValueKey('yt-new-rule')));
    await settle(t, rounds: 2);
    await snap('23_youtube_rule_composer');
    _nav.currentState!.pop();
    await finish(t);
  });

  testWidgets('24 studio dashboard — English, dark, tablet', (t) async {
    AppState.I.setLang('en');
    AppState.I.setTheme(ThemeMode.dark);
    await show(t, const StudioPage(), h: 800, w: 1100);
    await snap('24_studio_en_dark_tablet');
    await finish(t);
    AppState.I.setLang('si');
    AppState.I.setTheme(ThemeMode.system);
  });
}
