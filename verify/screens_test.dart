// Renders the real v2.1 screens (live data) to PNGs in verify/shots/.
// Run: ADMIN_PW=... SB_SERVICE=... flutter test verify/screens_test.dart --update-goldens
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kavora_news/src/account.dart';
import 'package:kavora_news/src/api.dart';
import 'package:kavora_news/src/config.dart';
import 'package:kavora_news/src/state.dart';
import 'package:kavora_news/src/theme.dart';
import 'package:kavora_news/src/ui/account_ui.dart';
import 'package:kavora_news/src/ui/admin_page.dart';
import 'package:kavora_news/src/ui/explore_page.dart';
import 'package:kavora_news/src/ui/more_page.dart';
import 'package:kavora_news/src/ui/saved_page.dart';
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

Future<void> show(WidgetTester t, Widget home, {double h = 844}) async {
  await (t.binding as LiveTestWidgetsFlutterBinding).setSurfaceSize(Size(390, h));
  await t.pumpWidget(RepaintBoundary(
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
  ));
  await settle(t);
}

Future<void> snap(String name) => expectLater(find.byKey(_k), matchesGoldenFile('shots/$name.png'));

Future<void> finish(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 5));
}

void main() {
  final binding = LiveTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  final testEmail = 'kavora.shots.${Random().nextInt(1 << 30)}@example.com';

  setUpAll(() async {
    await bootApp(prefs: {'notify': true, 'quiet': true, 'quietFrom': 22, 'quietTo': 6, 'notifyKind': 'breaking', 'recentSearches': ['කුණාටු', 'නායයෑම්', 'O/L']});
    await loadFonts();
  });

  tearDownAll(() async {
    await Account.I.signOut();
    await deleteUserByEmail(testEmail);
  });

  testWidgets('01 more page — signed out (si)', (t) async {
    await show(t, const MorePage(), h: 1500);
    await snap('01_more_signed_out');
    await finish(t);
  });

  testWidgets('02/03 sign-in sheet + wrong password error', (t) async {
    await show(t, const MorePage());
    showSignInSheet(_nav.currentContext!);
    await settle(t, rounds: 2, ms: 300);
    await snap('02_sign_in_sheet');
    await t.enterText(find.byType(TextFormField).at(0), K.email);
    await t.enterText(find.byType(TextFormField).at(1), 'wrong-password-123');
    await t.tap(find.byType(FilledButton).last);
    await settle(t, rounds: 4);
    await snap('03_sign_in_wrong_password');
    _nav.currentState!.pop();
    await finish(t);
  });

  testWidgets('04/05/06 admin: account card, admin panel, alert composer', (t) async {
    await t.runAsync(() => Account.I.signIn(K.email, env('ADMIN_PW')));
    expect(Account.I.isAdmin, isTrue);
    await show(t, const MorePage());
    await settle(t);
    await snap('04_more_admin');
    _nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const AdminPage()));
    await settle(t, rounds: 5);
    await (t.binding as LiveTestWidgetsFlutterBinding).setSurfaceSize(const Size(390, 1500));
    await settle(t, rounds: 1);
    await snap('05_admin_panel');
    await (t.binding as LiveTestWidgetsFlutterBinding).setSurfaceSize(const Size(390, 844));
    await t.pump();
    await t.tap(find.byType(FloatingActionButton));
    await settle(t, rounds: 4);
    await snap('06_alert_composer');
    _nav.currentState!.pop(); // close sheet without sending
    await finish(t);
    await t.runAsync(() => Account.I.signOut());
  });

  testWidgets('07/08 normal user: account card (no admin), saved page', (t) async {
    final feed = (await t.runAsync(() => Api.feed('all', limit: 4)))!.$1;
    await t.runAsync(() async {
      await AppState.I.toggleSave(feed[0]);
      await AppState.I.toggleSave(feed[1]);
      await Account.I.signUp(testEmail, 'Shots-pass-2026');
      await Future<void>.delayed(const Duration(seconds: 3));
    });
    expect(Account.I.isAdmin, isFalse);
    await show(t, const MorePage());
    await snap('07_more_normal_user');
    await show(t, const SavedPage());
    await snap('08_saved_synced');
    await finish(t);
  });

  testWidgets('09/10 explore: recent searches, results + category filter', (t) async {
    await show(t, const ExplorePage());
    await snap('09_explore_recent');
    await t.enterText(find.byType(TextField).first, 'ශ්‍රී ලංකා');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await settle(t, rounds: 4);
    await snap('10_search_results');
    await finish(t);
  });

  testWidgets('11 more page — English, dark', (t) async {
    AppState.I.setLang('en');
    AppState.I.setTheme(ThemeMode.dark);
    await show(t, const MorePage(), h: 1500);
    await snap('11_more_en_dark');
    await finish(t);
    AppState.I.setLang('si');
    AppState.I.setTheme(ThemeMode.system);
  });
}
