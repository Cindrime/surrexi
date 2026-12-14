import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../servizi/confronto_affiancato.dart';
import '../tema.dart';

/// Due cose della chat aperte insieme (richiesta 5 di Mira, 14/12/2026): sopra e
/// sotto col telefono in verticale, di fianco in orizzontale. Si può cambiare
/// ciascuna, scambiarle e chiedere a Mira di confrontarle: la schermata si chiude
/// con la [RichiestaConfronto] e la risposta arriva nella chat.
class SchermataConfronto extends StatefulWidget {
  final List<OggettoConfronto> oggetti;
  final int primo;
  final int secondo;
  final String nomeModo;
  const SchermataConfronto({super.key, required this.oggetti, this.primo = 0, this.secondo = 1, this.nomeModo = 'Mira'});

  @override
  State<SchermataConfronto> createState() => _SchermataConfrontoState();
}

class _SchermataConfrontoState extends State<SchermataConfronto> {
  late int _a = widget.primo;
  late int _b = widget.secondo;
  final _ctl = TextEditingController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _scegli(bool primo) async {
    final t = Tinte.di(context);
    final attuale = primo ? _a : _b;
    final scelto = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: t.sfondo,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .7),
          child: ListView(shrinkWrap: true, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(primo ? 'Cosa mettere in A' : 'Cosa mettere in B',
                  style: TextStyle(color: t.testo, fontWeight: FontWeight.w600, fontSize: 16)),
            ),
            for (final (i, o) in widget.oggetti.indexed)
              ListTile(
                leading: Icon(o.foto ? Icons.image_outlined : (o.link != null ? Icons.public : Icons.notes_rounded)),
                title: Text(o.titolo, maxLines: 2, overflow: TextOverflow.ellipsis),
                selected: i == attuale,
                onTap: () => Navigator.pop(c, i),
              ),
          ]),
        ),
      ),
    );
    if (scelto == null || !mounted) return;
    setState(() {
      if (primo) {
        _a = scelto;
      } else {
        _b = scelto;
      }
    });
  }

  void _chiedi() {
    final a = widget.oggetti[_a], b = widget.oggetti[_b];
    final q = _ctl.text.trim();
    Navigator.pop(context, RichiestaConfronto(a, b, q.isEmpty ? ConfrontoAffiancato.domandaPredefinita : q));
  }

  @override
  Widget build(BuildContext context) {
    final t = Tinte.di(context);
    final uguali = _a == _b;
    return Scaffold(
      backgroundColor: t.sfondo,
      appBar: AppBar(
        backgroundColor: t.sfondo,
        title: const Text('Confronto affiancato'),
        actions: [
          IconButton(
            tooltip: 'Scambia A e B',
            icon: const Icon(Icons.swap_vert_rounded),
            onPressed: () => setState(() {
              final a = _a;
              _a = _b;
              _b = a;
            }),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: LayoutBuilder(builder: (c, box) {
              final riquadri = [
                Expanded(child: _Riquadro(lettera: 'A', oggetto: widget.oggetti[_a], onCambia: () => _scegli(true))),
                SizedBox(width: box.maxWidth > box.maxHeight ? 8 : 0, height: box.maxWidth > box.maxHeight ? 0 : 8),
                Expanded(child: _Riquadro(lettera: 'B', oggetto: widget.oggetti[_b], onCambia: () => _scegli(false))),
              ];
              return Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                child: box.maxWidth > box.maxHeight ? Row(children: riquadri) : Column(children: riquadri),
              );
            }),
          ),
          if (uguali)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('A e B sono la stessa cosa: tocca un titolo per cambiarla.',
                  style: TextStyle(color: Colors.orangeAccent, fontSize: 12.5)),
            ),
          Container(
            margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            padding: const EdgeInsets.fromLTRB(14, 2, 6, 2),
            decoration: BoxDecoration(color: t.barra, borderRadius: BorderRadius.circular(24)),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _ctl,
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(color: t.testo, fontSize: 15),
                  decoration: InputDecoration(
                    hintText: 'Cosa vuoi sapere? (vuoto: differenze e somiglianze)',
                    hintStyle: TextStyle(color: t.testo3),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: uguali ? null : _chiedi,
                icon: const Icon(Icons.compare_arrows, size: 18),
                label: Text('Chiedi a ${widget.nomeModo}'),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Riquadro extends StatelessWidget {
  final String lettera;
  final OggettoConfronto oggetto;
  final VoidCallback onCambia;
  const _Riquadro({required this.lettera, required this.oggetto, required this.onCambia});

  @override
  Widget build(BuildContext context) {
    final t = Tinte.di(context);
    final o = oggetto;
    return Container(
      decoration: BoxDecoration(border: Border.all(color: t.bordo), borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Material(
          color: t.barra,
          child: InkWell(
            onTap: onCambia,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
              child: Row(children: [
                CircleAvatar(radius: 12, backgroundColor: kViola, child: Text(lettera, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700))),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(o.titolo, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: t.testo, fontWeight: FontWeight.w600)),
                ),
                if (o.link != null)
                  IconButton(
                    tooltip: 'Apri la pagina',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.open_in_new, size: 18, color: t.testo2),
                    onPressed: () => launchUrl(Uri.parse(o.link!), mode: LaunchMode.externalApplication),
                  ),
                Icon(Icons.expand_more, color: t.testo2),
              ]),
            ),
          ),
        ),
        Expanded(
          child: o.immagine != null
              ? InteractiveViewer(maxScale: 5, child: Center(child: Image.memory(o.immagine!, fit: BoxFit.contain)))
              : Scrollbar(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(o.testo ?? '', style: TextStyle(color: t.testo2, fontSize: 14.5, height: 1.4)),
                  ),
                ),
        ),
      ]),
    );
  }
}
