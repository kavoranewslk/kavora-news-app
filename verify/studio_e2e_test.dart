// Live end-to-end check of the Mobile Studio + YouTube panel against the real
// Supabase project and YouTube channel. Writes only drafts / disabled rules /
// a throw-away image, and removes them again. Nothing is published, nothing on
// YouTube is modified (read-only calls cost ~6 quota units).
// Run: ADMIN_PW=... SB_SERVICE=... flutter test verify/studio_e2e_test.dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kavora_news/src/account.dart';
import 'package:kavora_news/src/config.dart';
import 'package:kavora_news/src/studio/studio_api.dart';

import 'harness.dart';

// A real 1×1 PNG.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tag = 'e2e-studio-${DateTime.now().millisecondsSinceEpoch}';
  String? uploaded;

  Map<String, String> svc() => {'apikey': env('SB_SERVICE'), 'Authorization': 'Bearer ${env('SB_SERVICE')}', 'Content-Type': 'application/json'};

  setUpAll(() async {
    await bootApp();
    expect(env('ADMIN_PW'), isNotEmpty);
    await Account.I.signIn(K.email, env('ADMIN_PW'));
    expect(Account.I.isAdmin, isTrue);
  });

  tearDownAll(() async {
    // Belt and braces: remove anything this run may have left behind.
    await http.delete(Uri.parse('${K.sbUrl}/rest/v1/articles?slug=like.$tag*'), headers: svc());
    await http.delete(Uri.parse('${K.sbUrl}/rest/v1/yt_rules?name=like.$tag*'), headers: svc());
    if (uploaded != null) {
      final path = uploaded!.split('/object/public/media/').last;
      await http.delete(Uri.parse('${K.sbUrl}/storage/v1/object/media/$path'), headers: svc());
    }
    final left = await serviceGet('articles?select=id&slug=like.$tag*');
    expect(left, isEmpty);
    await Account.I.signOut();
  });

  test('1. dashboard numbers + latest website build', () async {
    final s = await Studio.stats();
    for (final k in ['published', 'scheduled', 'drafts', 'videos', 'views', 'top', 'me']) {
      expect(s.containsKey(k), isTrue, reason: k);
    }
    expect((s['me'] as Map)['email'], K.email);
    final b = await Studio.buildStatus();
    expect(b?['status'], isNotNull);
    // ignore: avoid_print
    print(
      '   stats: published=${s['published']} scheduled=${s['scheduled']} drafts=${s['drafts']} videos=${s['videos']} · build=${b?['status']}/${b?['conclusion']}',
    );
  });

  test('2. draft lifecycle: create → list → edit → delete (never published)', () async {
    final d = await Studio.save(
      StudioArticle(title: 'E2E Studio draft $tag', slug: tag, body: '## Test\n\nOnly a draft.', category: 'tech', lang: 'en'),
      publish: false,
    );
    expect(d.id, isNotEmpty);
    expect(d.slug, tag);
    expect(d.state, PubState.draft);
    final drafts = await Studio.articles(state: PubState.draft, query: tag);
    expect(drafts.map((a) => a.id), contains(d.id));
    final published = await Studio.articles(state: PubState.published, query: tag);
    expect(published, isEmpty);
    final e = await Studio.save(d.copyWith(title: 'E2E Studio draft (edited) $tag', featured: true), publish: false, original: d);
    expect(e.title, contains('edited'));
    expect(e.featured, isTrue);
    expect((await Studio.article(d.id))!.title, e.title);
    // Duplicate slug is refused by the database and explained.
    await expectLater(
      Studio.save(StudioArticle(title: 'dup $tag', slug: tag), publish: false),
      throwsA(isA<StudioException>().having((x) => x.key, 'key', 'err_slug_taken')),
    );
    await Studio.deleteArticle(d.id);
    expect(await Studio.article(d.id), isNull);
  });

  test('3. image upload → library → delete', () async {
    uploaded = await Studio.uploadImage(Uint8List.fromList(_png), '$tag.png');
    final r = await http.get(Uri.parse(uploaded!));
    expect(r.statusCode, 200);
    expect(r.headers['content-type'], contains('image/png'));
    final lib = await Studio.media(limit: 20);
    expect(lib.map((m) => m['url']), contains(uploaded));
    await Studio.deleteImage(uploaded!);
    final lib2 = await Studio.media(limit: 20);
    expect(lib2.map((m) => m['url']), isNot(contains(uploaded)));
    uploaded = null;
  });

  test('4. the database refuses anonymous writes (RLS, not just the app)', () async {
    final h = {'apikey': K.sbKey, 'Authorization': 'Bearer ${K.sbKey}', 'Content-Type': 'application/json'};
    final a = await http.post(Uri.parse('${K.sbUrl}/rest/v1/articles'), headers: h, body: jsonEncode({'slug': '$tag-anon', 'title': 'anon'}));
    expect(a.statusCode, anyOf(401, 403));
    final s = await http.post(Uri.parse('${K.sbUrl}/storage/v1/object/media/uploads/$tag-anon.png'), headers: {...h, 'Content-Type': 'image/png'}, body: _png);
    expect(s.statusCode, greaterThanOrEqualTo(400));
    final f = await http.post(Uri.parse('${K.sbUrl}/functions/v1/youtube'), headers: h, body: jsonEncode({'action': 'token'}));
    expect(f.statusCode, anyOf(401, 403));
  });

  test('5. website videos list', () async {
    final v = await Studio.siteVideos();
    expect(v, isNotEmpty);
    expect(v.first.containsKey('youtube_id'), isTrue);
  });

  test('6. YouTube: connected, channel + uploads readable (read-only)', () async {
    final s = await Studio.ytStatus();
    expect(s['connected'], isTrue, reason: 'channel must be connected');
    final ch = await Studio.channel(refresh: true);
    expect(ch.id, 'UCY3ryRcnur5o3bZSLpEIcsQ');
    final (vids, _) = await Studio.channelVideos();
    expect(vids, isNotEmpty);
    expect(vids.map((v) => v.id), contains('TiqWCzUtpnc'));
    // ignore: avoid_print
    print('   channel: ${ch.title} subs=${ch.subscribers} videos=${ch.videos} · newest="${vids.first.title}" (${vids.first.privacy})');
  });

  test('7. YouTube analytics (7 days)', () async {
    final a = await Studio.ytAnalytics(7);
    expect(a['days'], 7);
    expect(a['daily'], isA<List>());
    expect(a['top'], isA<List>());
  });

  test('8. automation rule create (disabled, far future) → toggle → delete; activity log', () async {
    final vids = (await Studio.channelVideos()).$1;
    await Studio.createRule(
      name: '$tag rule',
      video: vids.first,
      action: 'update',
      patch: {'description': 'never runs', 'description_mode': 'append'},
      runAt: DateTime.utc(2030, 1, 1),
      enabled: false,
    );
    final rules = await Studio.rules();
    final r = rules.firstWhere((x) => '${x['name']}' == '$tag rule');
    expect(r['enabled'], isFalse);
    await Studio.setRuleEnabled('${r['id']}', false);
    await Studio.deleteRule('${r['id']}');
    expect((await Studio.rules()).where((x) => x['id'] == r['id']), isEmpty);
    expect(await Studio.activity(limit: 5), isA<List>());
  });
}
