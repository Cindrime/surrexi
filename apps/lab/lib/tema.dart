import 'package:flutter/material.dart';

/// Colori e tema di Surrexi, in un solo posto.
const kSfondo = Color(0xFF121216);
const kCarta = Color(0xFF1B1B22);
const kBarra = Color(0xFF23232C);
const kViola = Color(0xFF9B7BFF);
const kOro = Color(0xFFE9CF93);
const kMiaBolla = Color(0xFF2A2A34);

final temaSurrexi = ThemeData(
  brightness: Brightness.dark,
  scaffoldBackgroundColor: kSfondo,
  colorScheme: const ColorScheme.dark(primary: kViola, secondary: kOro),
  useMaterial3: true,
  fontFamilyFallback: const ['NotoColorEmoji'],
);

/// Tema chiaro (di giorno) per la chat: bianco, testo scuro.
final temaChiaro = ThemeData(
  brightness: Brightness.light,
  scaffoldBackgroundColor: Colors.white,
  colorScheme: const ColorScheme.light(primary: Color(0xFF5B3FD0), secondary: Color(0xFF8A6A1F)),
  useMaterial3: true,
  fontFamilyFallback: const ['NotoColorEmoji'],
);

/// Di giorno (7:00–19:00, ora del telefono) l'interfaccia è bianca, la sera e
/// la notte scura.
bool diGiorno([DateTime? ora]) {
  final h = (ora ?? DateTime.now()).hour;
  return h >= 7 && h < 19;
}

/// Colori della chat per il tema chiaro o scuro.
class Tinte {
  final bool chiaro;
  const Tinte(this.chiaro);
  static Tinte di(BuildContext context) => Tinte(Theme.of(context).brightness == Brightness.light);
  Color get sfondo => chiaro ? Colors.white : kSfondo;
  Color get barra => chiaro ? const Color(0xFFF2F2F4) : kBarra;
  Color get testo => chiaro ? const Color(0xFF17171C) : Colors.white;
  Color get testo2 => chiaro ? const Color(0xFF3C3C46) : Colors.white70;
  Color get testo3 => chiaro ? const Color(0xFF8A8A96) : Colors.white54;
  Color get bordo => chiaro ? const Color(0x1F000000) : const Color(0x2EFFFFFF);
  Color get miaBolla => chiaro ? const Color(0xFFF0F0F3) : kMiaBolla;
  Color get invio => chiaro ? const Color(0xFF17171C) : Colors.white;
  Color get invioIcona => chiaro ? Colors.white : const Color(0xFF121216);
}

/// Immagini (segnaposto ritagliati dal collage di ChatGPT, da sostituire).
const kImgSfondo = 'assets/grafica/sfondo.jpg';
const kImgSurrexiViso = 'assets/grafica/surrexi_viso.png';
String kImgPersonaggio(String nome, String posa) => 'assets/grafica/personaggi/${nome}_$posa.png';
