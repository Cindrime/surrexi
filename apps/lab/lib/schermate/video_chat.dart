import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../servizi/documenti_chat.dart';

/// Video di Mira dentro la bolla (6/12/2026): parte toccandolo e ricomincia da capo.
class VideoChat extends StatefulWidget {
  final String chiave;
  const VideoChat(this.chiave, {super.key});

  static bool eVideo(String? chiave) => chiave != null && chiave.toLowerCase().endsWith('.mp4');

  @override
  State<VideoChat> createState() => _VideoChatState();
}

class _VideoChatState extends State<VideoChat> {
  VideoPlayerController? _ctl;
  bool _manca = false;

  @override
  void initState() {
    super.initState();
    _prepara();
  }

  Future<void> _prepara() async {
    try {
      final File f = await DocumentiChat.apri(widget.chiave);
      if (!await f.exists()) throw const FileSystemException('assente');
      final ctl = VideoPlayerController.file(f);
      await ctl.initialize();
      await ctl.setLooping(true);
      if (!mounted) {
        await ctl.dispose();
        return;
      }
      ctl.addListener(_aggiorna);
      setState(() => _ctl = ctl);
    } catch (_) {
      if (mounted) setState(() => _manca = true);
    }
  }

  void _aggiorna() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ctl?.removeListener(_aggiorna);
    _ctl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctl = _ctl;
    if (_manca) {
      return const Padding(
        padding: EdgeInsets.only(bottom: 6),
        child: Text('🎬 Video non più disponibile su questo telefono', style: TextStyle(fontSize: 12)),
      );
    }
    final larghezza = ctl != null && ctl.value.aspectRatio < 1 ? 180.0 : 280.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        button: true,
        label: ctl?.value.isPlaying == true ? 'Video. Tocca per metterlo in pausa' : 'Video. Tocca per farlo partire',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: ctl == null ? null : () => ctl.value.isPlaying ? ctl.pause() : ctl.play(),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: larghezza,
              child: AspectRatio(
                aspectRatio: ctl?.value.aspectRatio ?? 16 / 9,
                child: Stack(fit: StackFit.expand, children: [
                  if (ctl != null) VideoPlayer(ctl) else const ColoredBox(color: Colors.black26),
                  if (ctl == null)
                    const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
                  else if (!ctl.value.isPlaying)
                    const Center(child: Icon(Icons.play_circle_fill, size: 52, color: Colors.white70)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
