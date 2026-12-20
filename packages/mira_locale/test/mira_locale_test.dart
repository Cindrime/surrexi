// Prova sul PC del ponte con llama.cpp. Gira solo se si indicano libreria e modello:
//   MIRA_LOCALE_LIB=/percorso/libml.so MIRA_LOCALE_MODELLO=/percorso/modello.gguf flutter test
// (modello piccolo di prova: llama.cpp/build/bin/test-llama-archs -a '^qwen4exp$' -o cartella)
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mira_locale/mira_locale.dart';

void main() {
  final modello = Platform.environment['MIRA_LOCALE_MODELLO'] ?? '';
  final salta = modello.isEmpty || (Platform.environment['MIRA_LOCALE_LIB'] ?? '').isEmpty;

  test('promptQwen4 spegne il ragionamento come la chat del server', () {
    final p = promptQwen4(const [MessaggioLocale('system', 'S'), MessaggioLocale('user', 'Ciao'), MessaggioLocale('assistant', 'Ehi '), MessaggioLocale('user', 'Come va?')]);
    expect(p, '<|im_start|>system\nReasoning effort is set to off.<|im_end|>\n'
        '<|im_start|>system\nS<|im_end|>\n<|im_start|>user\nCiao<|im_end|>\n'
        '<|im_start|>assistant\n<think></think>Ehi<|im_end|>\n'
        '<|im_start|>user\nCome va?<|im_end|>\n<|im_start|>assistant\n<think></think>');
  });

  test('carica, scrive e misura con esperti dal disco', () async {
    final m = MiraLocale.istanza;
    final s = await m.carica(modello, opzioni: const OpzioniMiraLocale(gpu: false, contesto: 512, thread: 2));
    expect(s['caricato'], true);
    final pezzi = await m.genera(promptQwen4(const [MessaggioLocale('user', 'Ciao')]), maxToken: 12).toList();
    expect(pezzi, isNotEmpty);
    final st = await m.stato();
    expect(st['generati'], greaterThan(0));
    expect(st['finito'], true);
    print('stato: $st');
    // seconda domanda sullo stesso modello: la memoria della conversazione si azzera
    final altri = await m.genera(promptQwen4(const [MessaggioLocale('user', 'Di nuovo')]), maxToken: 5).toList();
    expect(altri, isNotEmpty);
    await m.libera();
    expect(m.caricato, false);
    m.chiudi();
  }, skip: salta ? 'serve MIRA_LOCALE_LIB e MIRA_LOCALE_MODELLO' : false);

  test('lettura a pezzi dal disco: stesse parole del caricamento normale', () async {
    final m = MiraLocale.istanza;
    final prompt = promptQwen4(const [MessaggioLocale('user', 'Raccontami una storia')]);
    Future<String> scrivi(bool pezzi) async {
      await m.carica(modello, opzioni: OpzioniMiraLocale(gpu: false, contesto: 512, thread: 2, letturaAPezzi: pezzi));
      final t = (await m.genera(prompt, maxToken: 24, topK: 1).toList()).join();
      final st = await m.stato();
      expect(st['disco'], pezzi);
      if (pezzi) expect(st['esperti_letti'], greaterThan(0));
      await m.libera();
      return t;
    }
    final normale = await scrivi(false);
    final pezzi = await scrivi(true);
    expect(pezzi, normale);
    m.chiudi();
  }, skip: salta ? 'serve MIRA_LOCALE_LIB e MIRA_LOCALE_MODELLO' : false);

  test('errore leggibile se il file non esiste', () async {
    final m = MiraLocale.istanza;
    await expectLater(m.carica('/non/esiste.gguf'), throwsA(isA<ErroreMiraLocale>()));
    m.chiudi();
  }, skip: salta ? 'serve MIRA_LOCALE_LIB' : false);
}
