import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:surrexi/main.dart';
import 'package:surrexi/servizi/impostazioni.dart';
import 'package:surrexi_core/surrexi_core.dart';

class _Percorsi extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  final String d;
  _Percorsi(this.d);
  @override
  Future<String?> getApplicationSupportPath() async => d;
  @override
  Future<String?> getApplicationDocumentsPath() async => d;
  @override
  Future<String?> getTemporaryPath() async => d;
}

String _contratto() {
  final b = StringBuffer('Contratto di locazione — Condominio Aurora\n\n');
  for (var c = 1; c <= 60; c++) {
    b.writeln('Capitolo $c. Norme generali\n');
    for (var p = 0; p < 3; p++) {
      b.writeln('Gli inquilini rispettano gli orari di riposo, la pulizia delle scale e il regolamento del cortile. '
          'Le biciclette si lasciano nel locale apposito e i rifiuti si separano secondo il calendario. ($c.$p)\n');
    }
    if (c == 47) b.writeln('Il canone mensile dell\'appartamento di via Larici è di 845 euro.\n');
  }
  return b.toString();
}

void main() {
  for (final parte in ['modifica e rigenera', 'documento lungo']) {
    testWidgets('Chat di Mira: $parte', (tester) async {
      tester.view.physicalSize = const Size(1290, 2796);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      PathProviderPlatform.instance = _Percorsi(Directory.systemTemp.createTempSync('mira-modifica').path);
      final messenger = tester.binding.defaultBinaryMessenger;
      for (final name in ['xyz.luan/audioplayers.global', 'xyz.luan/audioplayers.global/events']) {
        messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
      }
      messenger.setMockMethodCallHandler(const MethodChannel('xyz.luan/audioplayers'), (call) async {
        if (call.method == 'create') {
          messenger.setMockMethodCallHandler(
              MethodChannel('xyz.luan/audioplayers/events/${call.arguments['playerId']}'), (_) async => null);
        }
        return null;
      });
      SharedPreferences.setMockInitialValues({
        'app-tutorial': '1',
        'app-versione-vista': kVersioneApp,
        'app-conv-aperta': 'test',
        'conv-indice': '["test"]',
        'conv-test': jsonEncode({
          'id': 'test',
          'personalita': 'surrexi2',
          'messaggi': [
            {'io': true, 't': 'Ciao Mira'},
            {'io': false, 't': 'Ciao!', 'd': 'Ciao Mira'},
          ],
        }),
      });
      final richieste = <Map<String, dynamic>>[];
      var n = 0;
      final client = MockClient.streaming((req, corpo) async {
        if (!req.url.path.endsWith('/chat-qwen4')) return http.StreamedResponse(const Stream.empty(), 404);
        final dati = jsonDecode(await corpo.bytesToString()) as Map<String, dynamic>;
        final ultimo = '${(dati['messages'] as List).last['content']}';
        // Le richieste di servizio (memoria, domande di approfondimento, titolo) non contano.
        if (ultimo.startsWith('Proponi 3 domande') || ultimo.startsWith('Scrivi il titolo')) {
          return http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode({
                'choices': [
                  {
                    'message': {'content': ultimo.startsWith('Proponi') ? '[]' : 'Titolo: "Prova".'}
                  }
                ]
              }))),
              200,
              headers: {'content-type': 'application/json', 'x-surrexi-personalita': 'surrexi2'});
        }
        final risposta = ultimo.startsWith('Sei la memoria personale di Mira') ? '[]' : 'Risposta ${++n}';
        if (risposta != '[]') richieste.add(dati);
        return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode({
              'choices': [
                {
                  'message': {'content': risposta}
                }
              ]
            }))),
            200,
            headers: {'content-type': 'application/json', 'x-surrexi-personalita': 'surrexi2'});
      });
      await tester.runAsync(() => http.runWithClient(() async {
            await tester.pumpWidget(const SurrexiApp());
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }, () => client));
      await tester.pump();
      expect(find.text('Ciao Mira'), findsOneWidget);

      Future<void> attendiRisposta(int quante) async {
        for (var i = 0; i < 40 && (richieste.length < quante || find.text('Risposta $quante').evaluate().isEmpty); i++) {
          await tester.pump(const Duration(milliseconds: 150));
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        }
        await tester.pump();
        expect(richieste.length, quante);
        expect(find.text('Risposta $quante'), findsOneWidget);
      }

      Future<void> invia(String testo) async {
        await tester.enterText(find.byType(TextField).last, testo);
        await tester.runAsync(() async {
          await tester.tap(find.byTooltip('Invia'));
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
      }

      List<String> contenuti(Map<String, dynamic> r) => [
            for (final m in r['messages'] as List)
              if (m['role'] != 'system') '${m['content']}'
          ];

      Future<void> tocca(String etichetta) async {
        await tester.runAsync(() async {
          await tester.tap(find.text(etichetta).last);
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        await tester.pump();
      }

      if (parte == 'modifica e rigenera') {
        await invia('Prima domanda: quanto fa 2+2?');
        await attendiRisposta(1);
        await invia('Seconda domanda: e 3+3?');
        await attendiRisposta(2);

        // 1. Modifica: tenendo premuto il primo messaggio compaiono le azioni.
        await tester.longPress(find.text('Prima domanda: quanto fa 2+2?'));
        await tester.pump();
        expect(find.text('Modifica'), findsOneWidget);
        expect(find.text('Rigenera'), findsOneWidget);
        await tester.tap(find.text('Modifica'));
        await tester.pumpAndSettle();
        expect(find.text('Modifica messaggio'), findsOneWidget);
        await tester.enterText(find.byType(TextField).last, 'Prima domanda corretta: quanto fa 5+5?');
        await tocca('Invia');
        await attendiRisposta(3);
        expect(find.text('Prima domanda: quanto fa 2+2?'), findsNothing);
        expect(find.text('Seconda domanda: e 3+3?'), findsNothing);
        expect(find.text('Risposta 1'), findsNothing);
        expect(find.text('Risposta 2'), findsNothing);
        expect(find.text('Prima domanda corretta: quanto fa 5+5?'), findsOneWidget);
        var inviati = contenuti(richieste.last);
        expect(inviati.last, 'Prima domanda corretta: quanto fa 5+5?');
        expect(inviati.join('|'), isNot(contains('2+2')));
        expect(inviati.join('|'), isNot(contains('3+3')));
        expect(inviati.join('|'), contains('Ciao Mira'));

        // 2. Rigenera dalla risposta: stessa domanda, nuova risposta al posto della vecchia.
        await tester.longPress(find.text('Risposta 3'));
        await tester.pump();
        await tocca('Rigenera');
        await attendiRisposta(4);
        expect(find.text('Risposta 3'), findsNothing);
        expect(find.text('Prima domanda corretta: quanto fa 5+5?'), findsOneWidget);
        inviati = contenuti(richieste.last);
        expect(inviati.last, 'Prima domanda corretta: quanto fa 5+5?');
        expect(inviati.where((t) => t.contains('5+5')).length, 1);
        expect(inviati, isNot(contains('Risposta 3')));

        // Il registro salvato segue la chat visibile.
        final prefs = await SharedPreferences.getInstance();
        final salvati = [for (final m in jsonDecode(prefs.getString('conv-test')!)['messaggi'] as List) m['t']];
        expect(salvati, ['Ciao Mira', 'Ciao!', 'Prima domanda corretta: quanto fa 5+5?', 'Risposta 4']);
      } else {
        // 3. Documento lungo: a Mira arriva la parte giusta anche dal fondo del file.
        surrexiGlobale!.allegaDocumento(DocumentoLungo('contratto.pdf', _contratto()));
        await invia('Quanto è il canone di via Larici?');
        await attendiRisposta(1);
        expect(find.text('Mira lo consulta quando la domanda lo riguarda'), findsOneWidget);
        expect(find.text('📎 contratto.pdf\nQuanto è il canone di via Larici?'), findsOneWidget);
        final domandaDoc = contenuti(richieste.last).last;
        expect(domandaDoc, contains('845 euro'));
        expect(domandaDoc, contains('[parte 1 di'));
        final percorso = Platform.environment['SURREXI_TEST_DOCUMENTO'];
        if (percorso != null) File(percorso).writeAsStringSync(jsonEncode(richieste.last));
        var testo = 0;
        for (final t in contenuti(richieste.last)) {
          testo += utf8.encode(t).length;
        }
        expect(testo, lessThanOrEqualTo(12000), reason: 'limite del gateway di Mira');

        // Una domanda che non riguarda il file non si porta dietro gli estratti.
        await invia('Grazie mille!');
        await attendiRisposta(2);
        expect(contenuti(richieste.last).last, 'Grazie mille!');

        // Il documento resta con la chat anche dopo averla riaperta.
        expect(surrexiGlobale!.fattiChat!.documento('test')?.nome, 'contratto.pdf');

        // Rigenera una domanda sul documento: gli estratti tornano anche se la
        // domanda non nomina il file.
        await tester.longPress(find.text('📎 contratto.pdf\nQuanto è il canone di via Larici?'));
        await tester.pump();
        await tocca('Modifica');
        await tester.enterText(find.byType(TextField).last, 'E quanto si paga al mese?');
        await tocca('Invia');
        await attendiRisposta(3);
        expect(find.text('Grazie mille!'), findsNothing);
        expect(contenuti(richieste.last).last, contains('Domanda: E quanto si paga al mese?'));
        expect(contenuti(richieste.last).last, contains(DocumentoLungo.intestazione));
      }

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  }
}
