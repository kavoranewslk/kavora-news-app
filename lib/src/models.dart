library;

DateTime _date(Object? v) => DateTime.tryParse('${v ?? ''}')?.toUtc() ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
String _s(Object? v) => v == null ? '' : '$v';

class Article {
  final String slug, title, summary, lang, category, image, imageCaption, author, youtubeId;
  final bool featured, breaking;
  final DateTime published;
  final int views;
  final String body; // markdown (only on detail fetch / saved copy)

  const Article({
    required this.slug,
    required this.title,
    this.summary = '',
    this.lang = 'si',
    this.category = 'local',
    this.image = '',
    this.imageCaption = '',
    this.author = 'Kavora News',
    this.youtubeId = '',
    this.featured = false,
    this.breaking = false,
    required this.published,
    this.views = 0,
    this.body = '',
  });

  factory Article.fromRow(Map<String, dynamic> r) {
    final yt = _s(r['youtube_id']);
    var img = _s(r['image_url'] ?? r['image']);
    if (img.isEmpty && yt.isNotEmpty) img = 'https://i.ytimg.com/vi/$yt/hqdefault.jpg';
    return Article(
      slug: _s(r['slug']),
      title: _s(r['title']),
      summary: _s(r['summary']),
      lang: _s(r['lang']).isEmpty ? 'si' : _s(r['lang']),
      category: _s(r['category']).isEmpty ? 'local' : _s(r['category']),
      image: img,
      imageCaption: _s(r['image_caption']),
      author: _s(r['author_name'] ?? r['author']).isEmpty ? 'Kavora News' : _s(r['author_name'] ?? r['author']),
      youtubeId: yt,
      featured: r['featured'] == true,
      breaking: r['breaking'] == true,
      published: _date(r['published_at'] ?? r['published']),
      views: (r['views'] as num?)?.toInt() ?? 0,
      body: _s(r['body']),
    );
  }

  Map<String, dynamic> toJson() => {
    'slug': slug,
    'title': title,
    'summary': summary,
    'lang': lang,
    'category': category,
    'image_url': image,
    'image_caption': imageCaption,
    'author_name': author,
    'youtube_id': youtubeId,
    'featured': featured,
    'breaking': breaking,
    'published_at': published.toIso8601String(),
    'views': views,
    if (body.isNotEmpty) 'body': body,
  };

  Article withBody(String b) => Article(
    slug: slug,
    title: title,
    summary: summary,
    lang: lang,
    category: category,
    image: image,
    imageCaption: imageCaption,
    author: author,
    youtubeId: youtubeId,
    featured: featured,
    breaking: breaking,
    published: published,
    views: views,
    body: b,
  );

  String get url => 'https://kavoranewslk.github.io/news/$slug';

  /// Sinhala reads ~170 words/min on screen, English ~220.
  int get readMinutes {
    final text = body.isNotEmpty ? body : summary;
    final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    return (words / (lang == 'en' ? 220 : 170)).ceil().clamp(1, 60);
  }
}

class Video {
  final String id, title, description, thumbnail, lang, category;
  final bool featured;
  final DateTime published;
  const Video({
    required this.id,
    required this.title,
    this.description = '',
    this.thumbnail = '',
    this.lang = 'si',
    this.category = '',
    this.featured = false,
    required this.published,
  });

  factory Video.fromRow(Map<String, dynamic> r) {
    final id = _s(r['youtube_id']);
    final th = _s(r['thumbnail']);
    return Video(
      id: id,
      title: _s(r['title']),
      description: _s(r['description']),
      thumbnail: th.isEmpty ? 'https://i.ytimg.com/vi/$id/hqdefault.jpg' : th,
      lang: _s(r['lang']).isEmpty ? 'si' : _s(r['lang']),
      category: _s(r['category']),
      featured: r['featured'] == true,
      published: _date(r['published_at']),
    );
  }
  Map<String, dynamic> toJson() => {
    'youtube_id': id,
    'title': title,
    'description': description,
    'thumbnail': thumbnail,
    'lang': lang,
    'category': category,
    'featured': featured,
    'published_at': published.toIso8601String(),
  };
  bool get isShort => title.contains('#Shorts') || title.contains('#shorts');
  String get cleanTitle => title.replaceAll(RegExp(r'\s*#[Ss]horts'), '').trim();
  String get watchUrl => isShort ? 'https://www.youtube.com/shorts/$id' : 'https://www.youtube.com/watch?v=$id';
}

class Comment {
  final String id, name, body;
  final String? parentId;
  final bool staff;
  final DateTime created;
  const Comment({required this.id, required this.name, required this.body, this.parentId, this.staff = false, required this.created});
  factory Comment.fromRow(Map<String, dynamic> r) => Comment(
    id: _s(r['id']),
    name: _s(r['name']),
    body: _s(r['body']),
    parentId: r['parent_id'] == null ? null : _s(r['parent_id']),
    staff: r['is_staff'] == true,
    created: _date(r['created_at']),
  );
}

class Alert {
  final int id;
  final String title, body, url, image, lang, kind, category;
  final DateTime created;
  const Alert({
    required this.id,
    required this.title,
    this.body = '',
    this.url = '/',
    this.image = '',
    this.lang = '',
    this.kind = '',
    this.category = '',
    required this.created,
  });
  factory Alert.fromRow(Map<String, dynamic> r) => Alert(
    id: (r['id'] as num?)?.toInt() ?? 0,
    title: _s(r['title']),
    body: _s(r['body']),
    url: _s(r['url']).isEmpty ? '/' : _s(r['url']),
    image: _s(r['image']),
    lang: _s(r['lang']),
    kind: _s(r['kind']),
    category: _s(r['category']),
    created: _date(r['created_at']),
  );
}
