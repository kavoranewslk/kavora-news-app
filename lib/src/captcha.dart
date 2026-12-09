/// Kavora's own anti-bot check — an invisible proof-of-work puzzle.
///
/// The `account` edge function hands out a signed puzzle (`salt`, `difficulty`);
/// the app must find a `nonce` so that SHA-256(salt + nonce) begins with
/// `difficulty` zero bits. A phone does this in about a second in a background
/// isolate; a bot that wants thousands of accounts has to pay that cost every
/// time, and every solved puzzle can be used only once. No third-party service,
/// no tracking, no picture puzzles.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

class PowChallenge {
  final String salt, sig;
  final int difficulty, expires;
  const PowChallenge({required this.salt, required this.difficulty, required this.expires, required this.sig});

  factory PowChallenge.fromJson(Map<String, dynamic> j) => PowChallenge(
    salt: '${j['salt'] ?? ''}',
    difficulty: (j['difficulty'] as num?)?.toInt() ?? 0,
    expires: (j['expires'] as num?)?.toInt() ?? 0,
    sig: '${j['sig'] ?? ''}',
  );

  bool get valid => RegExp(r'^[0-9a-f]{32}$').hasMatch(salt) && difficulty >= 1 && difficulty <= 32 && sig.isNotEmpty;

  Map<String, dynamic> solved(String nonce) => {'salt': salt, 'difficulty': difficulty, 'expires': expires, 'sig': sig, 'nonce': nonce};
}

/// Number of leading zero bits in [bytes].
int leadingZeroBits(List<int> bytes) {
  var n = 0;
  for (final b in bytes) {
    if (b == 0) {
      n += 8;
      continue;
    }
    var x = b;
    while (x & 0x80 == 0) {
      n++;
      x <<= 1;
    }
    return n;
  }
  return n;
}

/// True when [nonce] solves the puzzle.
bool powCheck(String salt, int difficulty, String nonce) => leadingZeroBits(sha256.convert(utf8.encode(salt + nonce)).bytes) >= difficulty;

/// Brute-force search (runs inside an isolate). Returns the nonce, or null after [maxTries].
String? powSearch(String salt, int difficulty, {int start = 0, int maxTries = 1 << 30}) {
  final prefix = utf8.encode(salt);
  final buf = Uint8List(prefix.length + 12)..setAll(0, prefix);
  final digits = Uint8List(12);
  final end = start + maxTries;
  for (var n = start; n < end; n++) {
    // Write the decimal nonce after the salt without allocating strings.
    var len = 0, d = 0, v = n;
    do {
      digits[d++] = 48 + v % 10;
      v ~/= 10;
    } while (v > 0);
    while (d > 0) {
      buf[prefix.length + len++] = digits[--d];
    }
    final h = sha256.convert(Uint8List.sublistView(buf, 0, prefix.length + len)).bytes;
    if (leadingZeroBits(h) >= difficulty) return '$n';
  }
  return null;
}

String? _isolateEntry(List<Object> a) => powSearch(a[0] as String, a[1] as int);

/// Solves [c] off the UI thread. Throws [StateError] if the puzzle is malformed or expired.
Future<String> solvePow(PowChallenge c) async {
  if (!c.valid) throw StateError('bad challenge');
  final nonce = await compute(_isolateEntry, <Object>[c.salt, c.difficulty]);
  if (nonce == null) throw StateError('unsolved');
  return nonce;
}
