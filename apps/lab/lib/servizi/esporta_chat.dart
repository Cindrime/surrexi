import 'documenti_chat.dart';

/// Esporta una chat in PDF o Word (6/12/2026) riusando i generatori di
/// documenti_chat.dart: niente modello, il file lo costruisce il telefono.
abstract final class EsportaChat {
  // Limiti di DocumentiChat.genera: 400 paragrafi da 8000 caratteri, 200 kB in tutto.
  static const _maxParagrafi = 390;
  static const _maxCaratteri = 7500;
  static const _maxTotale = 170000;

  /// Dati per [DocumentiChat.genera] con formato pdf o word: un titolo
  /// «Tu» / «Mira» per ogni messaggio e il suo testo sotto.
  static Map<String, dynamic> dati(String titolo, String nome, List<({bool io, String testo})> messaggi, {DateTime? oggi}) {
    final d = oggi ?? DateTime.now();
    String due(int n) => n.toString().padLeft(2, '0');
    final paragrafi = <String>['Conversazione con $nome · esportata il ${due(d.day)}/${due(d.month)}/${d.year}'];
    var totale = paragrafi.first.length;
    var esportati = 0;
    final validi = messaggi.where((m) => m.testo.trim().isNotEmpty).toList();
    fuori:
    for (final m in validi) {
      final pezzi = <String>['## ${m.io ? 'Tu' : nome}', ..._spezza(_pulisci(m.testo))];
      final peso = pezzi.fold<int>(0, (s, p) => s + p.length + 16);
      if (paragrafi.length + pezzi.length > _maxParagrafi || totale + peso > _maxTotale) break fuori;
      paragrafi.addAll(pezzi);
      totale += peso;
      esportati++;
    }
    if (esportati < validi.length) {
      paragrafi.add('(La chat è troppo lunga: qui ci sono i primi $esportati messaggi su ${validi.length}.)');
    }
    return {'titolo': titolo.trim().isEmpty ? 'Chat con $nome' : titolo.trim(), 'paragrafi': paragrafi};
  }

  /// Toglie le righe ``` dei blocchi di codice e il segno dei titoli troppo
  /// profondi: il resto (titoli, elenchi, **grassetto**) lo capisce già il generatore.
  static String _pulisci(String t) => t
      .replaceAll('\r', '')
      .split('\n')
      .where((r) => !RegExp(r'^\s*```').hasMatch(r))
      .join('\n')
      .trim();

  /// Divide un testo lungo in pezzi entro il limite, preferendo gli a capo.
  static List<String> _spezza(String t) {
    if (t.isEmpty) return const ['(vuoto)'];
    final out = <String>[];
    var resto = t;
    while (resto.length > _maxCaratteri) {
      var taglio = resto.lastIndexOf('\n', _maxCaratteri);
      if (taglio < _maxCaratteri ~/ 2) taglio = resto.lastIndexOf(' ', _maxCaratteri);
      if (taglio < _maxCaratteri ~/ 2) taglio = _maxCaratteri;
      out.add(resto.substring(0, taglio).trimRight());
      resto = resto.substring(taglio).trimLeft();
    }
    if (resto.isNotEmpty) out.add(resto);
    return out;
  }

  static Future<DocumentoGenerato> genera(FormatoDocumento formato, String titolo, String nome, List<({bool io, String testo})> messaggi) =>
      DocumentiChat.genera(formato, dati(titolo, nome, messaggi));
}
