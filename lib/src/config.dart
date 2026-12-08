/// Kavora News — app-wide constants.
library;

import 'package:material_ui/material_ui.dart';

class K {
  static const site = 'https://kavoranewslk.github.io';
  static const siteHost = 'kavoranewslk.github.io';
  static const sbUrl = 'https://vsxrvnhqafnvxsxaovuv.supabase.co';
  static const sbKey = 'sb_publishable_Xl4zTylcAV3Yn-f-4CPRQg_wAluAiu7';
  static const api = '$sbUrl/functions/v1/api';
  static const youtube = 'https://www.youtube.com/@kavoranewstv';
  static const youtubeSubscribe = 'https://www.youtube.com/@kavoranewstv?sub_confirmation=1';
  static const email = 'kavoranewslkofficial@gmail.com';
  static const appPage = '$site/app.html';
  static const repo = 'kavoranewslk/kavora-news-app';
  static const updateManifests = [
    'https://kavoranewslk.github.io/kavora-news-app/update.json',
    'https://github.com/kavoranewslk/kavora-news-app/releases/latest/download/update.json',
  ];
  static const pageSize = 20;
}

class Brand {
  static const red = Color(0xFFC8102E);
  static const redDark = Color(0xFF8E0B20);
  static const navy = Color(0xFF0B1F3A);
  static const navy2 = Color(0xFF132C50);
  static const gold = Color(0xFFF2B705);
  static const ink = Color(0xFF0E1726);
}

class Cat {
  final String key, si, en;
  final IconData icon;
  final Color color;
  const Cat(this.key, this.si, this.en, this.icon, this.color);
  String label(String lang) => lang == 'en' ? en : si;
}

const categories = <Cat>[
  Cat('local', 'දේශීය', 'Local', Icons.location_city_rounded, Color(0xFFC8102E)),
  Cat('world', 'ලෝක', 'World', Icons.public_rounded, Color(0xFF1D5FBF)),
  Cat('business', 'ව්‍යාපාර', 'Business', Icons.trending_up_rounded, Color(0xFF0E8A5F)),
  Cat('sports', 'ක්‍රීඩා', 'Sports', Icons.sports_cricket_rounded, Color(0xFFE07A10)),
  Cat('tech', 'තාක්ෂණ', 'Tech', Icons.memory_rounded, Color(0xFF6D3FD1)),
  Cat('entertainment', 'විනෝදාස්වාද', 'Entertainment', Icons.movie_rounded, Color(0xFFD1347A)),
  Cat('health', 'සෞඛ්‍ය', 'Health', Icons.favorite_rounded, Color(0xFF0E9AA7)),
  Cat('politics', 'දේශපාලන', 'Politics', Icons.account_balance_rounded, Color(0xFF3949AB)),
];

Cat catOf(String key) =>
    categories.firstWhere((c) => c.key == key, orElse: () => Cat(key, key, key, Icons.article_rounded, Brand.navy2));
