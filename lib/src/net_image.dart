/// Disk-cached network images that work on Android, Windows and Linux.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import 'storage.dart';

/// Set KAVORA_IMAGE_TRACE=1 to log image loading (diagnostics).
final bool kImageTrace = Platform.environment['KAVORA_IMAGE_TRACE'] == '1';

class ImageStore {
  static final http.Client _c = http.Client();
  static final Map<String, Future<Uint8List>> _inflight = {};
  /// Tests can inject bytes for URLs (no network in widget tests).
  static Map<String, Uint8List>? overrides;
  /// Tests can replace the network/disk loader (exercises the in-flight de-duplication path).
  @visibleForTesting
  static Future<Uint8List> Function(String url)? loader;
  @visibleForTesting
  static int get inflightCount => _inflight.length;

  static Future<Uint8List> get(String url) {
    final o = overrides?[url];
    if (o != null) return Future.value(o);
    // NB: the whenComplete callback must NOT return the removed future — whenComplete would
    // then wait on itself forever (images downloaded but never shown).
    return _inflight.putIfAbsent(url, () => (loader ?? _load)(url).whenComplete(() {
          _inflight.remove(url);
        }));
  }

  static Future<Uint8List> _load(String url) async {
    final dir = Disk.images;
    final f = File('${dir.path}${Platform.pathSeparator}${Disk.hash(url)}');
    if (await f.exists()) {
      final b = await f.readAsBytes();
      if (b.isNotEmpty) return b;
    }
    Object? err;
    for (var i = 0; i < 2; i++) {
      try {
        final r = await _c.get(Uri.parse(url)).timeout(const Duration(seconds: 25));
        if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) {
          unawaited(() async {
            try {
              await dir.create(recursive: true);
              await f.writeAsBytes(r.bodyBytes, flush: true);
            } catch (_) {}
          }());
          return r.bodyBytes;
        }
        err = 'HTTP ${r.statusCode}';
      } catch (e) {
        err = e;
      }
    }
    throw Exception('image $url: $err');
  }
}

@immutable
class CachedNetImage extends ImageProvider<CachedNetImage> {
  final String url;
  const CachedNetImage(this.url);

  @override
  Future<CachedNetImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(CachedNetImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _codec(decode), scale: 1.0, debugLabel: url);

  Future<ui.Codec> _codec(ImageDecoderCallback decode) async {
    final bytes = await ImageStore.get(url);
    if (kImageTrace) debugPrint('[NetImage] got ${bytes.length} bytes $url');
    try {
      final c = await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
      if (kImageTrace) debugPrint('[NetImage] decoded frames=${c.frameCount} $url');
      return c;
    } catch (e) {
      debugPrint('[NetImage] decode failed (${bytes.length} bytes) $url: $e');
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is CachedNetImage && other.url == url;
  @override
  int get hashCode => url.hashCode;
}

/// Image with a branded placeholder, fade-in and error fallback.
class NetImage extends StatelessWidget {
  final String url;
  final BoxFit fit;
  final double? width, height;
  final int? decodeWidth;
  final BorderRadius? radius;
  static final Set<String> _logged = {};
  const NetImage(this.url, {super.key, this.fit = BoxFit.cover, this.width, this.height, this.decodeWidth, this.radius});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ph = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark ? const [Color(0xFF172234), Color(0xFF0F1826)] : const [Color(0xFFE9EDF3), Color(0xFFDCE2EA)],
        ),
      ),
      alignment: Alignment.center,
      child: Opacity(opacity: .35, child: Image.asset('assets/brand/icon.png', width: 34, height: 34)),
    );
    Widget child;
    if (url.isEmpty) {
      child = ph;
    } else {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final w = decodeWidth ?? (width != null && width!.isFinite ? (width! * dpr).round() : null);
      ImageProvider p = CachedNetImage(url);
      if (w != null && w > 0) p = ResizeImage(p, width: w, allowUpscaling: false);
      child = Image(
        image: p,
        fit: fit,
        width: width,
        height: height,
        gaplessPlayback: true,
        frameBuilder: (ctx, img, frame, sync) => sync
            ? img
            : AnimatedSwitcher(duration: const Duration(milliseconds: 280), child: frame == null ? ph : img),
        errorBuilder: (ctx, e, s) {
          if (_logged.add(url)) debugPrint('[NetImage] $url → $e');
          return ph;
        },
      );
    }
    return radius == null ? child : ClipRRect(borderRadius: radius!, child: child);
  }
}
