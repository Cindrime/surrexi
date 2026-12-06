/// Video di Mira (6/12/2026): «fammi un video di…», «crea un'animazione…», «anima questa foto».
/// Il testo intero va alla macchina, dove Mira lo riscrive come prompt per Wan 2.2.
/// I video esistono solo sulla macchina Thunder con la scheda grande: altrove il server
/// risponde che non sono disponibili.
abstract final class VideoMira {
  static const _verbo = r"(?:(?:mi\s+)?(?:puoi|potresti|riesci\s+a)\s+)?"
      r"(?:genera(?:mi|re|rmi)?|crea(?:mi|re|rmi)?|fa(?:mmi|i|re|rmi)|realizza(?:mi|re|rmi)?|prepara(?:mi|re|rmi)?|gira(?:mi|re|rmi)?)\s+";
  static final _richiesta = RegExp(
      "^$_verbo"
      r"(?:(?:un|una|un'|uno|il|lo|l'|la|dei|degli|delle|due|tre|breve|piccol[oa])\s*)*"
      r"(?:video(?:clip)?|animazion[ei]|filmat[oi]|clip|cortometragg[io]+|gif\s+animat[ae])\b",
      caseSensitive: false);
  static final _anima = RegExp(
      r"^(?:(?:mi\s+)?(?:puoi|potresti|riesci\s+a)\s+)?(?:anima(?:re|la|mi)?|fa(?:i|mmi)?\s+muovere|trasforma(?:la|re)?)\b"
      r"[^?]{0,80}\b(?:foto|immagine|video|movimento|muov\w*)\b",
      caseSensitive: false);
  static final _verticale = RegExp(r"\b(?:verticale|in\s+piedi|storie|stories|reel|tiktok|per\s+il\s+telefono)\b", caseSensitive: false);

  /// [conFoto]: c'è una foto allegata, quindi vale anche «anima questa foto».
  static bool richiesta(String testo, {bool conFoto = false}) {
    final t = testo.trim().replaceAll('’', "'");
    if (t.length > 1500) return false;
    return _richiesta.hasMatch(t) || (conFoto && _anima.hasMatch(t));
  }

  static bool verticale(String testo) => _verticale.hasMatch(testo);
}
