/// Toglie chiavi e token dai testi d'errore prima di mostrarli o mandarli (2/12/2026):
/// gli errori di rete contengono l'indirizzo completo, chiave admin compresa (?k=…).
String senzaChiavi(Object? errore) {
  var t = errore?.toString() ?? '';
  t = t.replaceAllMapped(RegExp(r'([?&](k|key|token|chiave|access_token)=)[^&\s)]+', caseSensitive: false), (m) => '${m[1]}•••');
  t = t.replaceAllMapped(RegExp(r'(x-(?:surrexi|aehtra)-admin|authorization|bearer)(\s*[:=]?\s*)\S+', caseSensitive: false), (m) => '${m[1]}${m[2]}•••');
  return t;
}
