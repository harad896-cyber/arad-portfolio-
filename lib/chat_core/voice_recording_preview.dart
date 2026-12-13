import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

/// Review a freshly recorded voice note before it is sent.
class VoiceRecordingPreview extends StatefulWidget {
  final Uint8List bytes;
  final int durationMs;
  final List<double> waveform;
  final String mimeType;
  final bool busy;
  final VoidCallback onDelete;
  final VoidCallback onSend;

  const VoiceRecordingPreview({
    super.key,
    required this.bytes,
    required this.durationMs,
    required this.waveform,
    required this.mimeType,
    required this.onDelete,
    required this.onSend,
    this.busy = false,
  });

  @override
  State<VoiceRecordingPreview> createState() => _VoiceRecordingPreviewState();
}

class _VoiceRecordingPreviewState extends State<VoiceRecordingPreview> {
  late final AudioPlayer _player;
  StreamSubscription<void>? _complete;
  bool _playing = false;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _player = AudioPlayer();
    _complete = _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
  }

  Future<void> _togglePlayback() async {
    if (_loading || widget.busy) return;
    setState(() => _loading = true);
    try {
      if (_playing) {
        await _player.pause();
        if (mounted) setState(() => _playing = false);
      } else {
        await _player.stop();
        await _player.play(BytesSource(widget.bytes, mimeType: widget.mimeType));
        if (mounted) setState(() => _playing = true);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('پخش پیش‌نمایش ویس ناموفق بود: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _time(int milliseconds) {
    final seconds = (milliseconds / 1000).floor();
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bars = widget.waveform.isEmpty
        ? const <double>[.18, .32, .55, .38, .72, .44, .86, .52, .68, .3, .58, .42, .78, .35, .62, .46, .82, .4, .58, .26]
        : widget.waveform;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 10, 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: scheme.surface.withValues(alpha: dark ? .96 : .98),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: scheme.primary.withValues(alpha: .24)),
              boxShadow: [
                BoxShadow(
                  color: scheme.shadow.withValues(alpha: .12),
                  blurRadius: 18,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Row(
              children: [
                IconButton.filledTonal(
                  tooltip: _playing ? 'مکث پیش‌نمایش' : 'پخش پیش‌نمایش',
                  onPressed: widget.busy ? null : _togglePlayback,
                  icon: _loading
                      ? const SizedBox(
                          width: 19,
                          height: 19,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.mic_rounded, size: 15, color: scheme.primary),
                          const SizedBox(width: 5),
                          Text(
                            'پیش‌نمایش پیام صوتی',
                            style: TextStyle(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            _time(widget.durationMs),
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      SizedBox(
                        height: 25,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            for (var i = 0; i < bars.length && i < 42; i++)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                width: 3,
                                height: 5 + bars[i].clamp(.05, 1.0) * 20,
                                decoration: BoxDecoration(
                                  color: scheme.primary.withValues(alpha: .45 + bars[i].clamp(.05, 1.0) * .5),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'حذف ویس',
                  onPressed: widget.busy ? null : widget.onDelete,
                  color: scheme.error,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
                FilledButton(
                  onPressed: widget.busy ? null : widget.onSend,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    minimumSize: const Size(44, 42),
                  ),
                  child: widget.busy
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded, size: 19),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    unawaited(_complete?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }
}
