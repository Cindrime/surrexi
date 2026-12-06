/// Immagini di Mira (6/12/2026): «disegna…», «genera un'immagine di…», «crea un logo…».
/// Il testo intero va al pod, dove Mira lo riscrive come prompt per FLUX.1 schnell.
abstract final class ImmaginiMira {
  static final _richiesta = RegExp(
      r"^(?:(?:mi\s+)?(?:puoi|potresti|riesci\s+a)\s+)?(?:disegna(?:mi|re|rmi)?|genera(?:mi|re|rmi)?|crea(?:mi|re|rmi)?|fa(?:mmi|i|re|rmi)|realizza(?:mi|re|rmi)?|prepara(?:mi|re|rmi)?)\s+"
      r"(?:(?:un|una|un'|uno|l'|la|il|lo|delle|degli|dei|due|tre)\s*)?(?:immagin[ei]|foto|illustrazion[ei]|disegn[oi]|ritratt[oi]|logo|copertin[ae]|sfondo|poster|icona)\b",
      caseSensitive: false);
  static final _disegna = RegExp(r'^(?:(?:mi\s+)?(?:puoi|potresti)\s+)?disegna(?:mi)?\s+\S', caseSensitive: false);

  static bool richiesta(String testo) {
    final t = testo.trim().replaceAll('’', "'");
    return t.length <= 1500 && (_richiesta.hasMatch(t) || _disegna.hasMatch(t));
  }
}
