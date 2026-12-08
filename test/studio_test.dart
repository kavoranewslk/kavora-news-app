// Mobile Studio + YouTube panel — unit and widget tests against a fake backend.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kavora_news/src/account.dart';
import 'package:kavora_news/src/config.dart';
import 'package:kavora_news/src/state.dart';
import 'package:kavora_news/src/studio/common.dart';
import 'package:kavora_news/src/studio/editor_page.dart';
import 'package:kavora_news/src/studio/strings.dart';
import 'package:kavora_news/src/studio/studio_api.dart';
import 'package:kavora_news/src/studio/studio_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records every request and answers like Supabase / YouTube would.
class FakeBackend {
  final calls = <http.Request>[];
  final articles = <Map<String, dynamic>>[];
  final rules = <Map<String, dynamic>>[];
  Map<String, dynamic> ytStatus = {'ok': true, 'configured': true, 'connected': false};
  Map<String, dynamic> videoStatus = {
    'privacyStatus': 'private',
    'madeForKids': false,
    'containsSyntheticMedia': false,
    'license': 'youtube',
    'embeddable': true,
    'publicStatsViewable': true,
  };
  bool quotaExceeded = false;
  int _id = 0;

  Iterable<http.Request> where(String method, String pathPart) => calls.where((r) => r.method == method && r.url.toString().contains(pathPart));
  Map<String, dynamic> body(http.Request r) => (jsonDecode(r.body) as Map).cast<String, dynamic>();

  http.Response _j(Object v, [int code = 200]) => http.Response.bytes(utf8.encode(jsonEncode(v)), code, headers: {'content-type': 'application/json'});

  Future<http.Response> handle(http.Request r) async {
    calls.add(r);
    final u = r.url.toString();
    final path = r.url.path;
    // ---- edge functions
    if (path.endsWith('/functions/v1/studio')) {
      final a = body(r)['action'];
      return switch (a) {
        'stats' => _j({
          'ok': true,
          'published': 12,
          'scheduled': 2,
          'drafts': 3,
          'videos': 9,
          'views': 4321,
          'top': [
            {'slug': 'a', 'title': 'Top story one', 'views': 900, 'lang': 'si'},
          ],
          'me': {'role': 'admin', 'email': K.email},
        }),
        'build_status' => _j({
          'ok': true,
          'run': {'status': 'completed', 'conclusion': 'success', 'created_at': DateTime.now().toUtc().toIso8601String(), 'url': 'https://github.com/x'},
        }),
        'rebuild' => _j({'ok': true}),
        'youtube_sync' => _j({'ok': true, 'found': 15, 'added': 2}),
        _ => _j({'ok': false, 'error': 'unknown'}, 400),
      };
    }
    if (path.endsWith('/functions/v1/youtube')) {
      final b = body(r);
      return switch (b['action']) {
        'status' => _j(ytStatus),
        'token' => _j({'ok': true, 'access_token': 'ya29.test', 'expires_in': 3599}),
        'log' => _j({'ok': true}),
        'run_rules' => _j({
          'ok': true,
          'ran': 1,
          'results': [
            {'id': b['id'], 'ok': true},
          ],
        }),
        'analytics' => _j({
          'ok': true,
          'days': b['days'],
          'channel': {},
          'daily': [
            {'day': '2026-12-01', 'views': 10, 'minutes': 30, 'subs': 1, 'likes': 2},
            {'day': '2026-12-02', 'views': 40, 'minutes': 90, 'subs': 2, 'likes': 5},
          ],
          'top': [
            {'id': 'G4WmgajrsCU', 'title': 'Full bulletin', 'views': 40, 'minutes': 90, 'avg': 75},
          ],
        }),
        _ => _j({'ok': false, 'error': 'unknown'}, 400),
      };
    }
    // ---- storage
    if (path.contains('/storage/v1/object/list/media')) {
      return _j([
        {
          'id': '1',
          'name': '20261208-abcde-cover.jpg',
          'created_at': '2026-12-08T10:00:00Z',
          'metadata': {'size': 120000},
        },
        {'id': null, 'name': '.emptyFolderPlaceholder'},
      ]);
    }
    if (path.contains('/storage/v1/object/media/')) return _j({'Key': path});
    // ---- PostgREST
    if (path.contains('/rest/v1/articles')) {
      if (r.method == 'POST') {
        final row = {...body(r), 'id': 'art-${++_id}', 'views': 0, 'updated_at': DateTime.now().toUtc().toIso8601String()};
        if (articles.any((a) => a['slug'] == row['slug'])) return _j({'code': '23505', 'message': 'duplicate key'}, 409);
        articles.add(row);
        return _j([row], 201);
      }
      if (r.method == 'PATCH') {
        final id = RegExp(r'id=eq\.([^&]+)').firstMatch(u)!.group(1)!;
        final row = articles.firstWhere((a) => a['id'] == id);
        row.addAll(body(r));
        return _j([row]);
      }
      if (r.method == 'DELETE') {
        final id = RegExp(r'id=eq\.([^&]+)').firstMatch(u)!.group(1)!;
        articles.removeWhere((a) => a['id'] == id);
        return http.Response('', 204);
      }
      return _j(articles);
    }
    if (path.contains('/rest/v1/yt_rules')) {
      if (r.method == 'POST') {
        rules.add({...body(r), 'id': 'rule-${++_id}', 'runs': 0});
        return http.Response('', 201);
      }
      return _j(rules);
    }
    if (path.contains('/rest/v1/yt_activity')) {
      return _j([
        {'id': 1, 'at': '2026-12-08T11:00:00Z', 'actor': 'automation', 'action': 'rule:publish', 'video_id': 'TiqWCzUtpnc', 'ok': true, 'details': {}},
      ]);
    }
    if (path.contains('/rest/v1/videos')) {
      return _j([
        {
          'id': 'v1',
          'youtube_id': 'TiqWCzUtpnc',
          'title': 'Rowing bronze',
          'thumbnail': '',
          'lang': 'si',
          'visible': true,
          'featured': false,
          'published_at': '2026-12-08T13:58:00Z',
        },
      ]);
    }
    if (path.contains('/rest/v1/app_notifications')) return http.Response('', 201);
    // ---- YouTube Data API
    if (u.startsWith('https://www.googleapis.com/')) {
      if (quotaExceeded) {
        return _j({
          'error': {
            'code': 403,
            'message': 'quota',
            'errors': [
              {'reason': 'quotaExceeded'},
            ],
          },
        }, 403);
      }
      if (path.endsWith('/channels')) {
        return _j({
          'items': [
            {
              'id': 'UCY3ryRcnur5o3bZSLpEIcsQ',
              'snippet': {'title': 'Kavora News', 'thumbnails': {}},
              'statistics': {'subscriberCount': '120', 'viewCount': '5400', 'videoCount': '14'},
              'contentDetails': {
                'relatedPlaylists': {'uploads': 'UUY3ryRcnur5o3bZSLpEIcsQ'},
              },
            },
          ],
        });
      }
      if (path.endsWith('/playlistItems')) {
        return _j({
          'items': [
            {
              'contentDetails': {'videoId': 'TiqWCzUtpnc'},
            },
            {
              'contentDetails': {'videoId': 'G4WmgajrsCU'},
            },
          ],
        });
      }
      if (path.endsWith('/videos') && r.method == 'GET') {
        return _j({
          'items': [
            {
              'id': 'TiqWCzUtpnc',
              'snippet': {
                'title': 'Rowing bronze',
                'description': 'd',
                'tags': ['rowing'],
                'categoryId': '25',
                'thumbnails': {
                  'medium': {'url': 'https://i.ytimg.com/vi/TiqWCzUtpnc/mqdefault.jpg'},
                },
                'publishedAt': '2026-12-08T13:58:00Z',
                'channelId': 'UC',
                'channelTitle': 'Kavora News',
                'localized': {'title': 'x'},
              },
              'status': videoStatus,
              'statistics': {'viewCount': '321', 'likeCount': '12', 'commentCount': '1'},
              'contentDetails': {'duration': 'PT58S'},
            },
            {
              'id': 'G4WmgajrsCU',
              'snippet': {'title': 'Full bulletin', 'description': '', 'publishedAt': '2026-12-08T11:30:00Z'},
              'status': {'privacyStatus': 'public'},
              'statistics': {'viewCount': '1500'},
              'contentDetails': {'duration': 'PT6M12S'},
            },
          ],
        });
      }
      if (path.endsWith('/videos') && r.method == 'PUT') return _j(body(r));
      if (path.endsWith('/thumbnails/set')) return _j({'items': []});
    }
    return _j({'message': 'not found: ${r.method} $u'}, 404);
  }
}

late FakeBackend fake;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await AppState.I.init(version: '2.3.0', platform: 'test');
  });

  setUp(() {
    fake = FakeBackend();
    Account.httpClient = MockClient(fake.handle);
    Account.I.debugSession(userId: 'e448e1ec-1acd-41ff-a0e1-d7364eb19b3a', email: K.email);
    AppState.I.lang = 'en';
  });

  group('helpers (same rules as the web Studio)', () {
    test('slugify', () {
      expect(slugify('Sri Lanka wins Bronze at Pune!'), 'sri-lanka-wins-bronze-at-pune');
      expect(slugify('  --Hello,   World--  '), 'hello-world');
      expect(slugify('ශ්‍රී ලංකාව'), '');
      expect(slugify('a' * 120).length, 80);
    });

    test('autoSlug falls back to a Sri Lanka dated slug', () {
      final t = DateTime.utc(2026, 12, 8, 12, 0); // 17:30 SL
      expect(autoSlug('ශ්‍රී ලංකාවට ලෝකඩ පදක්කමක්', now: t), 'news-20261208-1730');
      expect(autoSlug('GMOA', now: t), 'news-20261208-1730-gmoa');
      expect(autoSlug('Cyclone warning for the south', now: t), 'cyclone-warning-for-the-south');
    });

    test('ytId accepts ids and every URL shape', () {
      for (final s in [
        'TiqWCzUtpnc',
        'https://youtu.be/TiqWCzUtpnc',
        'https://www.youtube.com/watch?v=TiqWCzUtpnc&t=3',
        'https://youtube.com/watch?feature=share&v=TiqWCzUtpnc',
        'https://www.youtube.com/shorts/TiqWCzUtpnc',
        'https://www.youtube.com/embed/TiqWCzUtpnc',
        'https://www.youtube.com/live/TiqWCzUtpnc',
      ]) {
        expect(ytId(s), 'TiqWCzUtpnc', reason: s);
      }
      expect(ytId('hello'), isNull);
      expect(ytId(''), isNull);
      expect(ytId('https://example.com/watch?v=TiqWCzUtpnc'), isNull);
    });

    test('autoSummary strips markdown and caps at 180', () {
      expect(autoSummary('## Heading\n\n**Bold** text > quote'), 'Heading Bold text quote');
      expect(autoSummary('word ' * 100).length, 180);
    });

    test('article state: draft / scheduled / published', () {
      final now = DateTime.utc(2026, 12, 8, 12);
      expect(const StudioArticle().stateAt(now), PubState.draft);
      expect(StudioArticle(status: 'published', publishedAt: now.add(const Duration(hours: 1))).stateAt(now), PubState.scheduled);
      expect(StudioArticle(status: 'published', publishedAt: now.subtract(const Duration(hours: 1))).stateAt(now), PubState.published);
      expect(StudioArticle(status: 'draft', publishedAt: now.add(const Duration(hours: 1))).stateAt(now), PubState.draft);
    });

    test('YouTube video parsing, duration and Shorts', () {
      final v = YtVideo.fromApi({
        'id': 'abc',
        'snippet': {
          'title': 'T',
          'tags': ['a', 'b'],
        },
        'status': {'privacyStatus': 'private', 'publishAt': '2099-01-01T11:30:00Z', 'containsSyntheticMedia': false},
        'statistics': {'viewCount': '12'},
        'contentDetails': {'duration': 'PT1M5S'},
      });
      expect(v.seconds, 65);
      expect(v.isShort, isTrue);
      expect(v.isScheduled, isTrue);
      expect(v.tags, ['a', 'b']);
      expect(v.views, 12);
      expect(v.syntheticMedia, isFalse);
      expect(v.thumb, ytThumb('abc'));
      expect(const YtVideo(id: 'x', duration: 'PT1H2M3S').seconds, 3723);
      expect(const YtVideo(id: 'x', duration: 'PT6M12S').isShort, isFalse);
    });

    test('Sri Lanka time formatting', () {
      AppState.I.lang = 'en';
      expect(slDateTime(DateTime.utc(2026, 12, 8, 11, 30)), '8 Dec, 5:00 pm');
      expect(slDateTime(DateTime.utc(2026, 12, 8, 0, 0)), '8 Dec, 5:30 am');
    });

    test('every Studio string has Sinhala and English', () {
      for (final e in studioStrings.entries) {
        expect(e.value.length, 2, reason: e.key);
        expect(e.value[0].trim(), isNotEmpty, reason: e.key);
        expect(e.value[1].trim(), isNotEmpty, reason: e.key);
      }
    });
  });

  group('Studio API', () {
    test('publishing a new Sinhala article', () async {
      final saved = await Studio.save(
        const StudioArticle(title: 'ශ්‍රී ලංකාවට ලෝකඩ පදක්කමක්', body: '## Pune\n\nThe **quad** won bronze.', category: 'sports'),
        publish: true,
      );
      final post = fake.where('POST', '/rest/v1/articles').single;
      final b = fake.body(post);
      expect(b['slug'], startsWith('news-'));
      expect(b['status'], 'published');
      expect(b['author_id'], 'e448e1ec-1acd-41ff-a0e1-d7364eb19b3a');
      expect(b['summary'], 'Pune The quad won bronze.');
      expect(b['category'], 'sports');
      expect(DateTime.parse(b['published_at'] as String).difference(DateTime.now()).inSeconds.abs() < 5, isTrue);
      expect(post.headers['Authorization'], 'Bearer test-access');
      expect(post.headers['Prefer'], 'return=representation');
      expect(saved.state, PubState.published);
      expect(saved.id, isNotEmpty);
    });

    test('drafts keep no publish time; future time = scheduled', () async {
      final d = await Studio.save(const StudioArticle(title: 'Draft headline here'), publish: false);
      expect(d.status, 'draft');
      expect(d.publishedAt, isNull);
      final at = DateTime.now().add(const Duration(days: 1));
      final s = await Studio.save(d.copyWith(publishedAt: () => at), publish: true, original: d);
      expect(fake.where('PATCH', 'articles?id=eq.${d.id}'), hasLength(1));
      expect(s.state, PubState.scheduled);
    });

    test('updating a live article keeps its original publish time', () async {
      final first = DateTime.now().subtract(const Duration(days: 2));
      final live = await Studio.save(StudioArticle(title: 'Live story headline', publishedAt: first), publish: true);
      final again = await Studio.save(
        live.copyWith(title: 'Live story headline (updated)', publishedAt: () => null),
        publish: true,
        original: live,
      );
      expect(again.publishedAt!.difference(first).inSeconds.abs() <= 1, isTrue);
    });

    test('duplicate slug and short title are reported nicely', () async {
      await Studio.save(const StudioArticle(title: 'Cyclone warning for the south'), publish: true);
      await expectLater(
        Studio.save(const StudioArticle(title: 'Cyclone warning for the south'), publish: true),
        throwsA(isA<StudioException>().having((e) => e.key, 'key', 'err_slug_taken')),
      );
      await expectLater(Studio.save(const StudioArticle(title: 'ab'), publish: true), throwsA(isA<StudioException>().having((e) => e.key, 'key', 'err_title')));
    });

    test('list filters map to PostgREST queries', () async {
      await Studio.articles(state: PubState.scheduled, query: 'cyc(lone)');
      final u = Uri.decodeFull(fake.calls.last.url.toString());
      expect(u, contains('status=eq.published'));
      expect(u, contains('published_at=gt.'));
      expect(u, contains('or=(title.ilike.*cyc lone*,slug.ilike.*cyc lone*)'));
      await Studio.articles(state: PubState.draft);
      expect(fake.calls.last.url.toString(), contains('status=eq.draft'));
    });

    test('non-staff never reach the network', () async {
      Account.I.debugSession(userId: 'u2', email: 'someone@example.com', role: 'reader', admin: false);
      await expectLater(Studio.articles(), throwsA(isA<AuthException>()));
      await expectLater(Studio.stats(), throwsA(isA<AuthException>()));
      expect(fake.calls, isEmpty);
    });

    test('image upload path, type and size checks', () async {
      final url = await Studio.uploadImage(Uint8List(100), 'My Cover Photo.JPEG');
      expect(url, matches(RegExp(r'/storage/v1/object/public/media/uploads/\d{8}-[a-z0-9]{5}-my-cover-photo\.jpg$')));
      final up = fake.where('POST', '/storage/v1/object/media/uploads/').single;
      expect(up.headers['Content-Type'], 'image/jpeg');
      await expectLater(Studio.uploadImage(Uint8List(10), 'x.svg'), throwsA(isA<StudioException>().having((e) => e.key, 'key', 'err_image_type')));
      await expectLater(
        Studio.uploadImage(Uint8List(Studio.maxImageBytes + 1), 'x.png'),
        throwsA(isA<StudioException>().having((e) => e.key, 'key', 'err_image_big')),
      );
    });

    test('media library hides folder placeholders', () async {
      final m = await Studio.media();
      expect(m, hasLength(1));
      expect(m.first['url'], endsWith('/media/uploads/20261208-abcde-cover.jpg'));
      expect(m.first['size'], 120000);
    });

    test('channel videos come back in upload order', () async {
      final (v, next) = await Studio.channelVideos();
      expect(v.map((e) => e.id), ['TiqWCzUtpnc', 'G4WmgajrsCU']);
      expect(next, isNull);
      expect(v.first.isShort, isTrue);
      final yt = fake.calls.where((r) => r.url.host == 'www.googleapis.com').first;
      expect(yt.headers['Authorization'], 'Bearer ya29.test');
    });

    test('editing details strips read-only snippet fields', () async {
      await Studio.updateVideoDetails('TiqWCzUtpnc', title: ' New title ', description: 'desc', tags: ['a', ' ', 'b ']);
      final put = fake.where('PUT', '/youtube/v3/videos?part=snippet').single;
      final sn = (fake.body(put)['snippet'] as Map);
      expect(sn['title'], 'New title');
      expect(sn['tags'], ['a', 'b']);
      expect(sn['categoryId'], '25');
      for (final k in ['thumbnails', 'localized', 'channelTitle', 'publishedAt', 'channelId']) {
        expect(sn.containsKey(k), isFalse, reason: k);
      }
      expect(fake.calls.any((r) => r.url.path.endsWith('/youtube') && r.body.contains('app:update')), isTrue);
    });

    test('privacy change keeps synthetic-media + made-for-kids flags; scheduling uses publishAt', () async {
      final at = DateTime.utc(2099, 1, 1, 11, 30);
      await Studio.setPrivacy('TiqWCzUtpnc', 'private', publishAt: at);
      final st = fake.body(fake.where('PUT', 'part=status').single)['status'] as Map;
      expect(st['privacyStatus'], 'private');
      expect(st['publishAt'], '2099-01-01T11:30:00.000Z');
      expect(st['containsSyntheticMedia'], isFalse);
      expect(st['selfDeclaredMadeForKids'], isFalse);
      await expectLater(Studio.setPrivacy('x', 'public', publishAt: at), throwsA(isA<StudioException>()));
    });

    test('quota errors are explained', () async {
      fake.quotaExceeded = true;
      await expectLater(
        Studio.updateVideoDetails('TiqWCzUtpnc', title: 't', description: '', tags: []),
        throwsA(isA<StudioException>().having((e) => e.key, 'key', 'err_yt_quota')),
      );
    });

    test('automation rule payload', () async {
      final at = DateTime.utc(2026, 12, 9, 11, 30);
      await Studio.createRule(
        name: '',
        video: const YtVideo(id: 'TiqWCzUtpnc', title: 'Rowing'),
        action: 'publish',
        patch: {},
        runAt: at,
        repeatMinutes: 1440,
      );
      final r = fake.rules.single;
      expect(r['name'], 'Publish · Rowing');
      expect(r['run_at'], '2026-12-09T11:30:00.000Z');
      expect(r['repeat_minutes'], 1440);
      expect(r['created_by'], 'e448e1ec-1acd-41ff-a0e1-d7364eb19b3a');
      await expectLater(
        Studio.createRule(
          name: 'x',
          video: const YtVideo(id: 'a'),
          action: 'delete',
          patch: {},
          runAt: at,
        ),
        throwsA(isA<StudioException>()),
      );
    });
  });

  group('Studio screens', () {
    Future<void> pump(WidgetTester t, Widget w) async {
      t.view.physicalSize = const Size(400, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: w));
      await t.pumpAndSettle();
    }

    testWidgets('dashboard shows live numbers and the build', (t) async {
      await pump(t, const StudioPage());
      expect(find.text('12'), findsOneWidget);
      expect(find.text('4.3K'), findsOneWidget);
      expect(find.text('Top story one'), findsOneWidget);
      expect(find.textContaining('Succeeded'), findsOneWidget);
      expect(find.text('New article'), findsOneWidget);
    });

    testWidgets('switching language while open re-renders every tab', (t) async {
      await pump(t, const StudioPage());
      expect(find.text('DASHBOARD'), findsOneWidget);
      AppState.I.setLang('si');
      await t.pumpAndSettle();
      expect(find.text('DASHBOARD'), findsNothing);
      expect(find.text('පුවරුව'), findsOneWidget); // bottom bar
      expect(find.text('දළ විශ්ලේෂණය'), findsOneWidget); // section title
      expect(find.text('කෙටුම්පත්'), findsOneWidget); // stat tile
      await t.pump(const Duration(seconds: 5)); // let the settings-sync debounce fire
      AppState.I.setLang('en');
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('readers are locked out', (t) async {
      Account.I.debugSession(userId: 'u2', email: 'x@example.com', role: 'reader', admin: false);
      await pump(t, const StudioPage());
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      expect(fake.calls, isEmpty);
    });

    testWidgets('write → publish → offered a push alert', (t) async {
      await pump(t, const EditorPage());
      await t.enterText(find.byKey(const ValueKey('studio-title')), 'Cyclone warning for the south');
      await t.enterText(find.byKey(const ValueKey('studio-body')), 'Fishing is banned from Pottuvil to Galle.');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('studio-publish')));
      await t.pumpAndSettle();
      expect(find.text('Send alert'), findsOneWidget);
      expect(fake.articles.single['slug'], 'cyclone-warning-for-the-south');
      expect(fake.articles.single['status'], 'published');
      expect(fake.where('POST', '/functions/v1/studio').any((r) => r.body.contains('rebuild')), isTrue);
      expect(find.text('Send alert'), findsOneWidget);
      await t.tap(find.text('Send alert'));
      await t.pumpAndSettle();
      final n = fake.body(fake.where('POST', '/rest/v1/app_notifications').single);
      expect(n['article_slug'], 'cyclone-warning-for-the-south');
      expect(n['url'], '/news/cyclone-warning-for-the-south');
    });

    testWidgets('bad YouTube link blocks publishing', (t) async {
      await pump(t, const EditorPage());
      await t.enterText(find.byKey(const ValueKey('studio-title')), 'A proper headline');
      final yt = find.byKey(const ValueKey('studio-youtube'));
      await t.scrollUntilVisible(
        yt,
        300,
        scrollable: find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first,
      );
      await t.enterText(yt, 'not a link');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('studio-publish')));
      await t.pumpAndSettle();
      expect(fake.articles, isEmpty);
      expect(find.text(st('st_youtube_bad')), findsWidgets);
    });

    testWidgets('YouTube tab: not connected', (t) async {
      await pump(t, const StudioPage(initialTab: 3));
      expect(find.text(st('yt_not_connected')), findsOneWidget);
      expect(find.text(st('yt_connect')), findsOneWidget);
    });

    testWidgets('YouTube tab: channel videos and automation', (t) async {
      fake.ytStatus = {
        'ok': true,
        'configured': true,
        'connected': true,
        'connection': {'channel_id': 'UCY3ryRcnur5o3bZSLpEIcsQ', 'channel_title': 'Kavora News', 'channel_handle': '@kavoranews', 'last_error': null},
      };
      await pump(t, const StudioPage(initialTab: 3));
      expect(find.text('Kavora News'), findsOneWidget);
      expect(find.text('Rowing bronze'), findsOneWidget);
      expect(find.text('Full bulletin'), findsOneWidget);
      expect(find.text('Short'), findsOneWidget);
      expect(find.text('120'), findsOneWidget); // subscribers
      await t.tap(find.text(st('yt_automation')));
      await t.pumpAndSettle();
      expect(find.text(st('yt_no_rules')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('yt-new-rule')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text(st('yt_create')));
      await t.tap(find.text(st('yt_create')));
      await t.pumpAndSettle();
      expect(fake.rules.single['video_id'], 'TiqWCzUtpnc');
      expect(fake.rules.single['action'], 'publish');
      expect(find.textContaining('Publish · Rowing bronze'), findsOneWidget);
    });
  });
}
