import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

/// Ritaglio della foto prima di mandarla (2/12/2026): si ingrandisce e si
/// sposta la foto con le dita, e si manda solo la zona che si vede nel
/// riquadro. Così Surrexi guarda solo la parte che conta (e legge meglio il
/// testo piccolo). Restituisce la foto ritagliata, o null se si annulla.
Future<Uint8List?> ritagliaFoto(BuildContext context, Uint8List dati) =>
    Navigator.of(context).push<Uint8List>(MaterialPageRoute(builder: (_) => _Ritaglio(dati), fullscreenDialog: true));

class _Ritaglio extends StatefulWidget {
  final Uint8List dati;
  const _Ritaglio(this.dati);
  @override
  State<_Ritaglio> createState() => _RitaglioState();
}

class _RitaglioState extends State<_Ritaglio> {
  final _ctl = TransformationController();
  img.Image? _foto;
  Size _riquadro = Size.zero;
  bool _lavoro = false;

  @override
  void initState() {
    super.initState();
    _foto = img.decodeImage(widget.dati);
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _usa() async {
    final f = _foto;
    if (f == null || _riquadro.isEmpty) {
      Navigator.of(context).pop(widget.dati);
      return;
    }
    setState(() => _lavoro = true);
    final w = _riquadro.width, h = _riquadro.height;
    final s0 = (w / f.width) < (h / f.height) ? w / f.width : h / f.height;
    final ox = (w - f.width * s0) / 2, oy = (h - f.height * s0) / 2;
    final m = _ctl.value;
    final scala = m.getMaxScaleOnAxis();
    final tr = m.getTranslation();
    // Angoli del riquadro visibile, riportati sulla foto (in pixel).
    double px(double v) => (((v - tr.x) / scala) - ox) / s0;
    double py(double v) => (((v - tr.y) / scala) - oy) / s0;
    final x0 = px(0).clamp(0, f.width.toDouble()), x1 = px(w).clamp(0, f.width.toDouble());
    final y0 = py(0).clamp(0, f.height.toDouble()), y1 = py(h).clamp(0, f.height.toDouble());
    final larg = (x1 - x0).round(), alt = (y1 - y0).round();
    if (larg < 16 || alt < 16) {
      if (mounted) Navigator.of(context).pop(widget.dati);
      return;
    }
    final ritagliata = img.copyCrop(f, x: x0.round(), y: y0.round(), width: larg, height: alt);
    final jpg = Uint8List.fromList(img.encodeJpg(ritagliata, quality: 82));
    if (mounted) Navigator.of(context).pop(jpg);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Ritaglia la foto', style: TextStyle(fontSize: 17)),
        actions: [
          TextButton(
            onPressed: () => _ctl.value = Matrix4.identity(),
            child: const Text('Rifai', style: TextStyle(color: Colors.white70)),
          ),
          TextButton(
            onPressed: _lavoro ? null : _usa,
            child: const Text('Usa questa zona', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
      body: Column(children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Text('Ingrandisci e sposta con le dita: Surrexi vedrà solo ciò che resta nel riquadro.',
              style: TextStyle(color: Colors.white60, fontSize: 13), textAlign: TextAlign.center),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: LayoutBuilder(builder: (context, box) {
              _riquadro = Size(box.maxWidth, box.maxHeight);
              return Container(
                foregroundDecoration: BoxDecoration(border: Border.all(color: Colors.white70, width: 1.5)),
                child: ClipRect(
                  child: InteractiveViewer(
                    transformationController: _ctl,
                    minScale: 1,
                    maxScale: 8,
                    child: SizedBox(
                      width: box.maxWidth,
                      height: box.maxHeight,
                      child: Image.memory(widget.dati, fit: BoxFit.contain),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
        if (_lavoro) const LinearProgressIndicator(minHeight: 2),
        const SizedBox(height: 20),
      ]),
    );
  }
}
