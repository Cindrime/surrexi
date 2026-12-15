import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'dart:io';
import 'package:surrexi/main.dart';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:surrexi/servizi/impostazioni.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Percorsi extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String d;
  _Percorsi(this.d);
  @override
  Future<String?> getApplicationSupportPath() async => d;
  @override
  Future<String?> getApplicationDocumentsPath() async => d;
  @override
  Future<String?> getTemporaryPath() async => d;
}

void main() {
  testWidgets('Smonta e riavvia l’app con la nota salvata dalla chat',
      (tester) async {
    tester.view.physicalSize = const Size(1290, 2796);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    PathProviderPlatform.instance =
        _Percorsi(Directory.systemTemp.createTempSync('foto').path);
    final messenger = tester.binding.defaultBinaryMessenger;
    for (final name in [
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers.global/events'
    ]) {
      messenger.setMockMethodCallHandler(
          MethodChannel(name), (_) async => null);
    }
    messenger.setMockMethodCallHandler(
        const MethodChannel('xyz.luan/audioplayers'), (call) async {
      if (call.method == 'create') {
        final id = call.arguments['playerId'];
        messenger.setMockMethodCallHandler(
            MethodChannel('xyz.luan/audioplayers/events/$id'),
            (_) async => null);
      }
      return null;
    });

    final messaggi = <Map<String, dynamic>>[];
    for (var i = 0; i < 100; i++) {
      final domanda = i == 0
          ? 'Progetto Quercia, codice ZQ-2, sala Cedro, referente Gio, 3 persone'
          : i == 17
              ? 'siamo in 5'
              : i < 18
                  ? 'Parliamo del film $i?'
                  : 'Parliamo del viaggio $i?';
      messaggi.addAll([
        {'io': true, 't': domanda},
        {'io': false, 't': 'Risposta di prova'}
      ]);
    }
    SharedPreferences.setMockInitialValues({
      'app-tutorial': '1',
      'app-versione-vista': kVersioneApp,
      'app-conv-aperta': 'test',
      'stile-lunghezza': 'dettagliata',
      'conv-indice': '["test"]',
      'conv-test': jsonEncode({
        'id': 'test',
        'personalita': 'surrexi2',
        'messaggi': messaggi,
      }),
    });
    final richieste = <Map<String, dynamic>>[];
    final flusso = StreamController<List<int>>();
    final inAscolto = Completer<void>();
    final client = MockClient.streaming((req, corpo) async {
      if (req.url.path.endsWith('/chat-qwen4')) {
        final dati =
            jsonDecode(await corpo.bytesToString()) as Map<String, dynamic>;
        // La memoria libera chiede a Mira cosa ricordare dopo ogni risposta: qui non conta.
        // Anche domande di approfondimento e titolo della chat sono richieste a parte.
        final contenuto = '${dati['messages'].last['content']}';
        if (contenuto.startsWith('Sei la memoria personale di Mira') ||
            contenuto.startsWith('Proponi 3 domande') || contenuto.startsWith('Scrivi il titolo')) {
          return http.StreamedResponse(
              Stream.value(utf8.encode('{"choices":[{"message":{"content":"[]"}}]}')), 200,
              headers: {'content-type': 'application/json', 'x-surrexi-personalita': 'surrexi2'});
        }
        richieste.add(dati);
        if (dati['messages'].last['content'] == 'Prova primo frammento') {
          inAscolto.complete();
          return http.StreamedResponse(flusso.stream, 200, headers: {
            'content-type': 'text/event-stream',
            'x-surrexi-personalita': 'surrexi2',
          });
        }
        return http.StreamedResponse(
            Stream.value(utf8
                .encode('{"choices":[{"message":{"content":"Ricevuto"}}]}')),
            200,
            headers: {
              'content-type': 'application/json',
              'x-surrexi-personalita': 'surrexi2'
            });
      }
      return http.StreamedResponse(const Stream.empty(), 404);
    });
    Future<void> apri() async {
      await tester.runAsync(() => http.runWithClient(() async {
            await tester.pumpWidget(const SurrexiApp());
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }, () => client));
      await tester.pump();
      expect(find.byTooltip('Seleziona personalità: Mira'), findsOneWidget);
    }

    Future<void> invia(String testo) async {
      final prefsCorrenti = await SharedPreferences.getInstance();
      await tester.enterText(find.byType(TextField).last, testo);
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Invia'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      for (var i = 0; i < 10; i++) {
        if (richieste.isNotEmpty &&
            richieste.last['messages'].last['content'] == testo &&
            prefsCorrenti.getString('conv-test')!.contains(testo)) break;
        await tester.pump(const Duration(milliseconds: 250));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
      }
      expect(richieste, isNotEmpty);
      expect(richieste.last['messages'].last['content'], testo);
      final dati = (richieste.last['messages'] as List)
          .where((m) =>
              m['role'] == 'user' &&
              m['content'].toString().contains('citazioni_utente'))
          .single;
      expect(dati['content'], contains('in 5'));
      expect(dati['content'], isNot(contains('3 persone')));
      for (final voce in ['Quercia', 'ZQ-2', 'Cedro', 'Gio']) {
        expect(dati['content'], contains(voce));
      }
    }

    await apri();
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Memoria personale'));
    await tester.tap(find.text('Memoria personale'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch).first).value, isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final percorso = Platform.environment['SURREXI_TEST_STILE'];
    for (final (label, limite, formato) in [
      (
        'Dettagliata',
        3500,
        'Rispondi in modo dettagliato e completo, con esempi quando aiutano.'
      ),
      ('1 frase', 120, 'Rispondi con una sola frase.'),
      ('Normale', 1500, ''),
      ('Breve', 400, "Rispondi in modo breve: poche frasi, solo l'essenziale."),
    ]) {
      expect(find.text('Risposta: $label'), findsOneWidget);
      await invia('Quanti siamo adesso?');
      final richiesta = richieste.last;
      expect(richiesta['max_tokens'], limite);
      final messaggiInviati = richiesta['messages'] as List;
      if (formato.isNotEmpty) {
        expect(messaggiInviati[messaggiInviati.length - 2],
            {'role': 'user', 'content': formato});
      } else {
        expect(messaggiInviati.toString(), isNot(contains('Rispondi in modo')));
        expect(messaggiInviati.toString(),
            isNot(contains('Rispondi con una sola frase')));
      }
      if (percorso != null)
        File('$percorso.$limite').writeAsStringSync(jsonEncode(richiesta));
      await tester.tap(find.text('Risposta: $label'));
      await tester.pump();
    }
    await tester.tap(find.text('Risposta: Dettagliata'));
    await tester.pump();
    expect(find.text('Risposta: 1 frase'), findsOneWidget);
    await invia('Mi chiamo Andrei');
    expect(surrexiGlobale!.personale.voci.single.valore, 'Andrei');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Annulla'), findsOneWidget);
    final prima = surrexiGlobale;
    final prefs = await SharedPreferences.getInstance();
    final registro = prefs.getString('conv-test')!;
    expect(jsonDecode(registro)['notaContesto']['citazioni'],
        contains('siamo in 5'));
    await tester.pumpWidget(const SizedBox());
    // Ricrea anche il backing store: nessun oggetto della vecchia chat viene riusato.
    SharedPreferences.setMockInitialValues({
      for (final k in prefs.getKeys()) k: prefs.get(k)!,
    });
    await apri();
    expect(identical(prima, surrexiGlobale), isFalse);
    expect(find.text('Risposta: 1 frase'), findsOneWidget);
    await tester.tap(find.text('Risposta: 1 frase'));
    await tester.pump();
    await invia('Qual è il mio nome?');
    expect(richieste.last['messages'].toString(), contains('voci_personali'));
    expect(richieste.last['max_tokens'], 1500);
    expect(richieste.last['messages'].toString(),
        isNot(contains('Rispondi con una sola frase.')));
    expect(surrexiGlobale!.personale.voci.single.valore, 'Andrei');
    // «Cosa ti ricordi di me» (15/12/2026): risponde Mira a parole, con i ricordi nella domanda.
    final primaRicordi = richieste.length;
    await tester.enterText(find.byType(TextField).last, 'Cosa ti ricordi di me?');
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Invia'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    for (var i = 0; i < 10 && richieste.length == primaRicordi; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(richieste.length, primaRicordi + 1);
    expect(richieste.last['messages'].toString(), contains('Chi scrive vuole sapere cosa ricordi di lui'));
    expect(richieste.last['messages'].toString(), contains('- Mi chiamo Andrei'));
    // Con l'interruttore spento torna l'elenco, e i comandi di gestione restano locali.
    await surrexiGlobale!.archivio.scrivi(MemoriaPersonale.chiaveAParole, '0');
    final primaComandi = richieste.length;
    for (final q in ['Cosa ricordi di me?', 'Cosa ti ricordi?',
      'Ma nella memoria personale cosa ti entra?']) {
      await tester.enterText(find.byType(TextField).last, q);
      await tester.tap(find.byTooltip('Invia'));
      await tester.pumpAndSettle();
      expect(find.text('Mi chiamo Andrei'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    await tester.enterText(find.byType(TextField).last, 'Dimentica questo');
    await tester.tap(find.byTooltip('Invia'));
    await tester.pump();
    expect(surrexiGlobale!.personale.voci, isEmpty);
    expect(richieste.length, primaComandi);
    await invia('Ricordi il mio nome?');
    expect(richieste.last['messages'].toString(), isNot(contains('Andrei')));
    expect((await SharedPreferences.getInstance()).getString('conv-test'),
        contains('Mi chiamo Andrei'));
    await tester.pumpWidget(const SizedBox());
    await apri();
    await tester.enterText(
        find.byType(TextField).last, 'Prova primo frammento');
    await tester.tap(find.byTooltip('Invia'));
    for (var i = 0; i < 10 && !inAscolto.isCompleted; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(inAscolto.isCompleted, isTrue);
    String evento(String t) => 'data: ${jsonEncode({
              'choices': [
                {
                  'delta': {'content': t}
                }
              ]
            })}';
    // Il server mantiene aperto il flusso: nessun avanzamento del timer da 100 ms.
    flusso.add(utf8.encode('${evento("Prima parola")}\r'));
    flusso.add(utf8.encode('\n\r\n'));
    await tester.pump();
    expect(
        find.textContaining('Prima parola', findRichText: true), findsWidgets);
    flusso.add(utf8.encode('${evento(" completa")}\n\ndata: [DONE]\n\n'));
    for (var i = 0;
        i < 10 &&
            find
                .textContaining('Prima parola completa', findRichText: true)
                .evaluate()
                .isEmpty;
        i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    await tester.pump();
    expect(find.textContaining('Prima parola completa', findRichText: true),
        findsWidgets);
    unawaited(flusso.close());
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
