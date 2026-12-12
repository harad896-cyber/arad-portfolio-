import 'dart:async';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class VoiceMessagePlayer extends StatefulWidget {
  final Future<Uint8List> Function() loadAudio;
  final int initialDurationMs;
  final bool mine;
  final String? mimeType;
  const VoiceMessagePlayer({super.key, required this.loadAudio, this.initialDurationMs = 0, this.mine = false, this.mimeType});
  @override State<VoiceMessagePlayer> createState() => _VoiceMessagePlayerState();
}

class _VoiceMessagePlayerState extends State<VoiceMessagePlayer> {
  final AudioPlayer player = AudioPlayer();
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  bool loading = false;
  bool playing = false;
  bool loaded = false;
  bool _disposed = false;
  double speed = 1.0;
  Duration? _previewPosition;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration>? _durationSubscription;
  StreamSubscription<PlayerState>? _stateSubscription;
  StreamSubscription<void>? _completeSubscription;

  @override
  void initState() {
    super.initState();
    duration = Duration(milliseconds: widget.initialDurationMs);
    _positionSubscription = player.onPositionChanged.listen((v) {
      if (mounted) setState(() => position = v);
    });
    _durationSubscription = player.onDurationChanged.listen((v) {
      if (mounted) setState(() => duration = v);
    });
    _stateSubscription = player.onPlayerStateChanged.listen((v) {
      if (mounted) setState(() => playing = v == PlayerState.playing);
    });
    _completeSubscription = player.onPlayerComplete.listen((_) {
      if (mounted) setState(() { playing = false; position = Duration.zero; });
    });
  }

  Future<void>? _loadingAudio;

  Future<void> ensureLoaded() async {
    if (_disposed) throw StateError('پخش‌کننده بسته شده است');
    if (loaded) return;

    // Seeking and tapping play can arrive almost together. Share one download
    // and one native source setup instead of racing multiple setSource calls.
    final pending = _loadingAudio;
    if (pending != null) {
      await pending;
      return;
    }

    final task = _loadAudioOnce();
    _loadingAudio = task;
    try {
      await task;
    } finally {
      if (identical(_loadingAudio, task)) _loadingAudio = null;
    }
  }

  Future<void> _loadAudioOnce() async {
    final bytes = await widget.loadAudio();
    // A message bubble can leave the screen while its audio is downloading.
    if (_disposed) return;
    if (bytes.isEmpty) throw Exception('فایل صوتی خالی است');
    await player.setReleaseMode(ReleaseMode.stop);
    await player.setVolume(1.0);
    await player.setSource(BytesSource(bytes, mimeType: widget.mimeType));
    if (_disposed) return;
    loaded = true;
    await player.setPlaybackRate(speed);
  }

  Future<void> toggle() async {
    if (loading) return;
    HapticFeedback.selectionClick();
    try {
      setState(() => loading = true);
      await ensureLoaded();
      if (!mounted || _disposed) return;
      if (playing) {
        await player.pause();
      } else {
        if (position >= duration && duration > Duration.zero) await player.seek(Duration.zero);
        await player.resume();
      }
    } catch (e) {
      if (mounted && !_disposed) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('پخش ویس ناموفق بود: $e')));
    } finally { if (mounted) setState(() => loading = false); }
  }

  Future<void> seekBy(int seconds) async {
    if (duration <= Duration.zero) return;
    var target = position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (target > duration) target = duration;
    try { await ensureLoaded(); if (!_disposed) await player.seek(target); } catch (_) {}
  }

  Duration _positionForFraction(double fraction) {
    final f = fraction.clamp(0.0, 1.0);
    return Duration(milliseconds: (duration.inMilliseconds * f).round());
  }

  void _previewSeek(double fraction) {
    if (duration <= Duration.zero || !mounted) return;
    setState(() => _previewPosition = _positionForFraction(fraction));
  }

  Future<void> _commitPreviewSeek() async {
    final target = _previewPosition;
    if (target == null || duration <= Duration.zero) return;
    setState(() => _previewPosition = null);
    try {
      await ensureLoaded();
      if (_disposed) return;
      await player.seek(target);
    } catch (_) {}
  }

  Future<void> _commitSeek(double fraction) async {
    if (duration <= Duration.zero) return;
    final target = _positionForFraction(fraction);
    setState(() => _previewPosition = null);
    try {
      await ensureLoaded();
      if (_disposed) return;
      await player.seek(target);
    } catch (_) {}
  }

  String formatTime(Duration d) {
    final s = d.inSeconds;
    final m = s ~/ 60;
    final sec = s % 60;
    return '$m:${sec.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = widget.mine
        ? Colors.white
        : (Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFFB99CFF)
            : const Color(0xFF6D4FD8));
    final inactive = widget.mine
        ? Colors.white.withValues(alpha: .34)
        : scheme.onSurface.withValues(alpha: .22);
    final controlSurface = widget.mine
        ? Colors.white.withValues(alpha: .16)
        : scheme.onSurface.withValues(alpha: .08);
    final shownPosition = _previewPosition ?? position;
    final progress = duration.inMilliseconds > 0
        ? (shownPosition.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    const bars = <double>[.32,.55,.42,.72,.48,.86,.58,.38,.76,.52,.92,.45,.68,.36,.8,.5,.74,.44,.64,.34,.7,.48,.86,.56,.76,.4,.62,.5,.78,.44,.68,.35,.82,.5,.72,.42,.9,.58,.7,.38];

    return SizedBox(
      width: 285,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            IconButton(
              tooltip: playing ? 'مکث' : 'پخش',
              onPressed: toggle,
              style: IconButton.styleFrom(backgroundColor: controlSurface, foregroundColor: accent),
              icon: loading
                  ? SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 2.5, color: accent))
                  : Icon(playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded, size: 42, color: accent),
            ),
            IconButton(
              onPressed: () => seekBy(-10),
              tooltip: '-۱۰ ثانیه',
              icon: Icon(Icons.replay_10_rounded, color: accent),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final waveformWidth = constraints.maxWidth;
                  double fractionAt(double x) =>
                      (x / (waveformWidth > 0 ? waveformWidth : 1)).clamp(0.0, 1.0);
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: (d) => _previewSeek(fractionAt(d.localPosition.dx)),
                    onHorizontalDragUpdate: (d) => _previewSeek(fractionAt(d.localPosition.dx)),
                    onHorizontalDragEnd: (_) => _commitPreviewSeek(),
                    onTapDown: (d) => _commitSeek(fractionAt(d.localPosition.dx)),
                    child: SizedBox(
                      height: 48,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: List.generate(bars.length, (i) {
                          final active = i / bars.length <= progress;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 100),
                            width: 3,
                            height: 8 + bars[i] * (playing ? 30 : 25),
                            decoration: BoxDecoration(
                              color: active ? accent : inactive,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          );
                        }),
                      ),
                    ),
                  );
                },
              ),
            ),
            IconButton(onPressed: () => seekBy(10), tooltip: '+۱۰ ثانیه', icon: Icon(Icons.forward_10_rounded, color: accent)),
          ]),
          Row(children: [
            const SizedBox(width: 50),
            Text(formatTime(shownPosition), style: TextStyle(fontSize: 11, color: accent, fontWeight: FontWeight.w800)),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  activeTrackColor: accent,
                  inactiveTrackColor: inactive,
                  thumbColor: accent,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                ),
                child: Slider(
                  min: 0,
                  max: duration.inMilliseconds > 0 ? duration.inMilliseconds.toDouble() : 1,
                  value: duration.inMilliseconds > 0 ? shownPosition.inMilliseconds.clamp(0, duration.inMilliseconds).toDouble() : 0,
                  onChanged: duration == Duration.zero ? null : (v) => _previewSeek(v / duration.inMilliseconds),
                  onChangeEnd: duration == Duration.zero ? null : (v) => _commitSeek(v / duration.inMilliseconds),
                ),
              ),
            ),
            Text(formatTime(duration), style: TextStyle(fontSize: 11, color: accent, fontWeight: FontWeight.w800)),
          ]),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton.icon(
              onPressed: () async {
                const values = <double>[0.5, 1.0, 1.5, 2.0];
                final i = values.indexOf(speed);
                final next = values[(i + 1) % values.length];
                setState(() => speed = next);
                if (loaded) await player.setPlaybackRate(next);
              },
              icon: Icon(Icons.speed_rounded, size: 16, color: accent),
              label: Text('${speed}x', style: TextStyle(color: accent, fontWeight: FontWeight.w800)),
            ),
          ]),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    // Explicitly cancel event listeners so off-screen voice bubbles do not
    // retain this widget or schedule state updates after disposal.
    unawaited(_positionSubscription?.cancel());
    unawaited(_durationSubscription?.cancel());
    unawaited(_stateSubscription?.cancel());
    unawaited(_completeSubscription?.cancel());
    unawaited(player.dispose());
    super.dispose();
  }
}
