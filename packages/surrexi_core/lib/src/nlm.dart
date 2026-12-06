import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

/// La rete linguistica di Surrexi (prevede la parola successiva), in int8.
/// Stessa architettura e stesso formato del gioco: i file arrivano dal server.
class Nlm {
  final Map<String, dynamic> meta;
  final Uint8List bin;
  Nlm._(this.meta, this.bin);

  /// Apre la rete dai file nlm.json / nlm.bin già letti. Se non tornano, null.
  static Nlm? daFile(List<int> json, Uint8List bin) {
    try {
      final meta = jsonDecode(utf8.decode(json)) as Map<String, dynamic>;
      final V = meta['V'] as int, C = meta['C'] as int, d = meta['d'] as int, H = meta['H'] as int;
      if (bin.length != V * d + C * d * H + H * V + 4 * (H + V)) return null;
      return Nlm._(meta, bin);
    } catch (_) {
      return null;
    }
  }

  /// Compone una frase che contiene (se possibile) la parola data. Gira in un isolate.
  Future<String?> parla(String? seme) {
    final m = meta, b = bin;
    return Isolate.run(() => _parla(m, b, seme));
  }
}

String? _parla(Map<String, dynamic> meta, Uint8List bin, String? seme) {
  final V = meta['V'] as int, C = meta['C'] as int, d = meta['d'] as int, H = meta['H'] as int;
  final vocab = (meta['vocab'] as List).cast<String>();
  final cap = ((meta['cap'] as List?) ?? const []).cast<String>().toSet();
  final sE = (meta['sE'] as num).toDouble(), s1 = (meta['s1'] as num).toDouble(), s2 = (meta['s2'] as num).toDouble();
  final idx = {for (var i = 0; i < vocab.length; i++) vocab[i]: i};
  final bd = bin.buffer.asByteData(bin.offsetInBytes, bin.length);
  var o = 0;
  final E = bin.buffer.asInt8List(bin.offsetInBytes + o, V * d); o += V * d;
  final W1 = bin.buffer.asInt8List(bin.offsetInBytes + o, C * d * H); o += C * d * H;
  final W2 = bin.buffer.asInt8List(bin.offsetInBytes + o, H * V); o += H * V;
  final b1 = Float32List(H), b2 = Float32List(V);
  for (var k = 0; k < H; k++) b1[k] = bd.getFloat32(o + 4 * k, Endian.little);
  o += 4 * H;
  for (var v = 0; v < V; v++) b2[v] = bd.getFloat32(o + 4 * v, Endian.little);

  Float32List logits(List<int> ctx) {
    final h = Float32List.fromList(b1);
    for (var c = 0; c < C; c++) {
      final t = ctx[c] * d;
      for (var j = 0; j < d; j++) {
        final xi = E[t + j] * sE * s1;
        if (xi == 0) continue;
        final r = (c * d + j) * H;
        for (var k = 0; k < H; k++) h[k] += xi * W1[r + k];
      }
    }
    for (var k = 0; k < H; k++) {
      final e = math.exp(2 * h[k].clamp(-20.0, 20.0));
      h[k] = (e - 1) / (e + 1);
    }
    final lg = Float32List.fromList(b2);
    for (var k = 0; k < H; k++) {
      final hk = h[k] * s2, r = k * V;
      for (var v = 0; v < V; v++) lg[v] += hk * W2[r + v];
    }
    return lg;
  }

  const punct = {'.', ',', ';', ':', '?', '!'};
  final punctIds = {for (final p in punct) if (idx[p] != null) idx[p]!};
  final eli = RegExp(r"^(l|un|dell|all|dall|nell|sull|quest|quell|c|d|m|t|s|v|n|bell|sant|nessun|ch|com|dov|cos|tutt|anch|mezz)'$");
  final rnd = math.Random();

  int campiona(Float32List lg, Set<int> ban, double temp, int topk) {
    final ids = <int>[];
    for (var v = 4; v < V; v++) {
      if (!ban.contains(v)) ids.add(v);
    }
    ids.sort((a, b) => lg[b].compareTo(lg[a]));
    final top = ids.take(topk).toList();
    final mx = lg[top[0]];
    final ps = [for (final v in top) math.exp((lg[v] - mx) / temp)];
    var r = rnd.nextDouble() * ps.reduce((a, b) => a + b);
    for (var i = 0; i < top.length; i++) {
      r -= ps[i];
      if (r <= 0) return top[i];
    }
    return top[0];
  }

  String detok(List<String> ts) {
    final s = StringBuffer();
    var pv = '', cur = '';
    for (var t in ts) {
      if (cap.contains(t.replaceAll(RegExp(r"'$"), ''))) t = t[0].toUpperCase() + t.substring(1);
      if (punct.contains(t)) {
        cur += t;
      } else {
        cur += (cur.isNotEmpty && !eli.hasMatch(pv.toLowerCase()) ? ' ' : '') + t;
      }
      pv = t;
    }
    s.write(cur.replaceAll(RegExp(r'\s+'), ' ').trim());
    final r = s.toString();
    return r.isEmpty ? r : r[0].toUpperCase() + r.substring(1);
  }

  final sid = seme == null ? null : idx[seme.toLowerCase()];
  final pre = <int>[];
  if (sid != null && sid >= 4) {
    final base = List<int>.filled(C, 1);
    final l0 = logits(base);
    var best = -1e9;
    pre.add(sid);
    for (final a in ['il', 'la', 'un', 'una', 'lo', "l'", 'i', 'le', 'gli']) {
      final ai = idx[a];
      if (ai == null) continue;
      final l1 = logits([...base.sublist(1), ai]);
      final sc = l0[ai] + l1[sid];
      if (sc > best) {
        best = sc;
        pre
          ..clear()
          ..addAll([ai, sid]);
      }
    }
  }
  for (var tries = 0; tries < 6; tries++) {
    final ctx = List<int>.filled(C, 1);
    final out = <int>[];
    for (final t in pre) {
      out.add(t);
      ctx
        ..add(t)
        ..removeAt(0);
    }
    for (var step = out.length; step < 24; step++) {
      final lg = logits(ctx);
      final early = out.length < 2;
      final bn = <int>{0, 1, 3};
      if (early) {
        bn.add(2);
        bn.addAll(punctIds);
      }
      final last = out.isEmpty ? null : out.last;
      final lastP = last != null && punct.contains(vocab[last]);
      if (lastP) bn.addAll(punctIds);
      if (!early && !lastP && out.length < 4) bn.add(2);
      final y = campiona(lg, bn, 0.75, 12);
      if (y == 2) break;
      out.add(y);
      ctx
        ..add(y)
        ..removeAt(0);
      if (RegExp(r'^[.?!]$').hasMatch(vocab[y]) && out.length >= 4) break;
    }
    final ts = [for (final i in out) vocab[i]];
    final w = ts.where((t) => !punct.contains(t)).toList();
    if (w.length < 4 || !RegExp(r'^[.?!]$').hasMatch(ts.last)) continue;
    if (w.toSet().length < w.length * 0.75) continue;
    return detok(ts);
  }
  return null;
}
