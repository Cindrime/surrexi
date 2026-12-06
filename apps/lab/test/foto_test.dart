// Scatta foto dell'app in formato iPhone 14 Pro Max (1290x2796).
// Si lancia con: flutter test --update-goldens test/foto_test.dart
import 'dart:convert';
import 'dart:io';
import 'package:surrexi/main.dart';
import 'package:surrexi/tema.dart';
import 'package:surrexi/servizi/impostazioni.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

Future<void> _font(String famiglia, List<String> file) async {
  final l = FontLoader(famiglia);
  var n = 0;
  for (final f in file) {
    final x = File(f);
    if (x.existsSync()) {
      l.addFont(Future.value(ByteData.view(x.readAsBytesSync().buffer)));
      n++;
    }
  }
  if (n > 0) await l.load();
}

void main() {
  setUpAll(() async {
    final d = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    await _font('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Italic.ttf'].map((f) => '$d/$f').toList());
    await _font('MaterialIcons', ['$d/MaterialIcons-Regular.otf']);
    await _font('NotoColorEmoji', ['/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf']);
  });

  testWidgets('foto dell\'app', (tester) async {
    tester.view.physicalSize = const Size(1290, 2796);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    PathProviderPlatform.instance = _Percorsi(Directory.systemTemp.createTempSync('foto').path);
    final messenger = tester.binding.defaultBinaryMessenger;
    for (final name in ['xyz.luan/audioplayers.global', 'xyz.luan/audioplayers.global/events']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    messenger.setMockMethodCallHandler(const MethodChannel('xyz.luan/audioplayers'), (call) async {
      if (call.method == 'create') {
        final id = call.arguments['playerId'];
        messenger.setMockMethodCallHandler(MethodChannel('xyz.luan/audioplayers/events/$id'), (_) async => null);
      }
      return null;
    });
    SharedPreferences.setMockInitialValues({
      'app-tutorial': '1',
      'app-versione-vista': kVersioneApp,
      'app-tema': 'scuro',
      'conv-indice': jsonEncode(['foto']),
      'conv-foto': jsonEncode({
        'id': 'foto',
        'titolo': 'Reti neurali',
        'messaggi': [
          {'io': true, 't': "Che cos'è una rete neurale?"},
          {'io': false, 't': 'È un insieme di nodi collegati che imparano dagli esempi.'},
        ],
      }),
    });

    Future<void> aspetta([int ms = 1500]) async {
      await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
      await tester.pump();
    }

    Future<void> immagini() async {
      final ctx = tester.element(find.byType(Scaffold).first);
      await tester.runAsync(() async {
        for (final p in [kImgSfondo, kImgSurrexiViso, kImgPersonaggio('surrexi', 'parla')]) {
          await precacheImage(AssetImage(p), ctx);
        }
      });
      await tester.pump();
    }

    Future<void> foto(String nome) =>
        expectLater(find.byType(MaterialApp), matchesGoldenFile('foto/$nome.png'));

    await tester.runAsync(() async {
      await tester.pumpWidget(const SurrexiApp());
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pump();
    await immagini();
    await aspetta();
    await foto('1_avvio_chat');

    await tester.tap(find.byTooltip('Conversazioni'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reti neurali'));
    await tester.pumpAndSettle();
    await foto('2_risposta');

    await tester.longPress(find.textContaining('nodi collegati'));
    await tester.pumpAndSettle();
    await foto('3_tieni_premuto');
    await tester.tapAt(const Offset(200, 100));
    await tester.pumpAndSettle();

    // Il collegamento manuale è solo per l'admin: qui si mostra il menu «⋯».
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await foto('4_menu');
  });
}
