import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class VoiceMessagePlaybackRegistry {
  static final Set<AudioPlayer> _players = <AudioPlayer>{};

  static void register(AudioPlayer player) => _players.add(player);
  static void unregister(AudioPlayer player) => _players.remove(player);

  static Future<void> stopAll() async {
    for (final player in List<AudioPlayer>.from(_players)) {
      try {
        await player.stop();
      } catch (error) {
        debugPrint('Voice message playback stop failed before recording: $error');
      }
    }
  }
}

class VoiceMessagePlayer extends StatefulWidget {
  final Future<Uint8List> Function() loadAudio;
  final int initialDurationMs;
  final bool mine;
  final String? mimeType;

  const VoiceMessagePlayer({
    super.key,
    required this.loadAudio,
    this.initialDurationMs = 0,
    this.mine = false,
    this.mimeType,
  });

  @override
  State<VoiceMessagePlayer> createState() => _VoiceMessagePlayerState();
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
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration>? _durationSubscription;
  StreamSubscription<PlayerState>? _stateSubscription;
  StreamSubscription<void>? _completeSubscription;
  Future<void>? _loadingAudio;

  @override
  void initState() {
    super.initState();
    VoiceMessagePlaybackRegistry.register(player);
    duration = Duration(milliseconds: widget.initialDurationMs);
    _positionSubscription = player.onPositionChanged.listen((value) {
      if (mounted) setState(() => position = value);
    });
    _durationSubscription = player.onDurationChanged.listen((value) {
      if (mounted && value > Duration.zero && value != duration) {
        setState(() => duration = value);
      }
    });
    _stateSubscription = player.onPlayerStateChanged.listen((value) {
      if (mounted) setState(() => playing = value == PlayerState.playing);
    });
    _completeSubscription = player.onPlayerComplete.listen((_) {
      if (mounted) setState(() { playing = false; position = Duration.zero; });
    });
  }

  Future<void> ensureLoaded() async {
    if (_disposed) throw StateError('پخش‌کننده بسته شده است');
    if (loaded) return;
    final pending = _loadingAudio;
    if (pending != null) return pending;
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
    if (_disposed) return;
    if (bytes.isEmpty) throw Exception('فایل صوتی خالی است');
    await player.setReleaseMode(ReleaseMode.stop);
    await player.setVolume(1);
    await player.setSource(BytesSource(bytes, mimeType: widget.mimeType));
    if (_disposed) return;
    var actualDuration = await player.getDuration();
    // Some Android decoders expose duration a moment after setSource resolves.
    // Retry briefly so the total-time label does not remain stuck at 0:00.
    for (var attempt = 0;
        (actualDuration == null || actualDuration <= Duration.zero) &&
            attempt < 4 && !_disposed;
        attempt++) {
      await Future.delayed(const Duration(milliseconds: 120));
      actualDuration = await player.getDuration();
    }
    if (actualDuration != null && actualDuration > Duration.zero) {
      duration = actualDuration;
      if (mounted) setState(() {});
    }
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
        if (duration > Duration.zero && position >= duration) {
          await player.seek(Duration.zero);
        }
        await player.resume();
        // Some Android codecs publish duration only after playback starts.
        if (duration <= Duration.zero) {
          for (var attempt = 0; attempt < 6 && !_disposed; attempt++) {
            await Future.delayed(const Duration(milliseconds: 120));
            final discovered = await player.getDuration();
            if (discovered != null && discovered > Duration.zero) {
              duration = discovered;
              if (mounted) setState(() {});
              break;
            }
          }
        }
      }
    } catch (error) {
      if (mounted && !_disposed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('پخش ویس ناموفق بود: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> seekBy(int seconds) async {
    if (duration <= Duration.zero) return;
    var target = position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (target > duration) target = duration;
    try {
      await ensureLoaded();
      if (!_disposed) await player.seek(target);
    } catch (_) {}
  }

  Future<void> setSpeed(double value) async {
    setState(() => speed = value);
    try {
      await ensureLoaded();
      if (!_disposed) await player.setPlaybackRate(value);
    } catch (_) {}
  }

  Future<void> seekFraction(double fraction) async {
    if (duration <= Duration.zero) return;
    final target = Duration(
      milliseconds: (duration.inMilliseconds * fraction.clamp(0.0, 1.0)).round(),
    );
    try {
      await ensureLoaded();
      if (!_disposed) await player.seek(target);
    } catch (_) {}
  }

  String formatTime(Duration value) {
    final seconds = value.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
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
    final current = duration.inMilliseconds > 0
        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    const bars = <double>[
      .32,.55,.42,.72,.48,.86,.58,.38,.76,.52,.92,.45,.68,.36,.8,.5,
      .74,.44,.64,.34,.7,.48,.86,.56,.76,.4,.62,.5,.78,.44,.68,.35,
    ];

    return SizedBox(
      width: 204,
      child: Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 30, height: 30),
            padding: const EdgeInsets.all(2),
            tooltip: playing ? 'مکث' : 'پخش',
            onPressed: toggle,
            style: IconButton.styleFrom(
              backgroundColor: widget.mine
                  ? Colors.white.withValues(alpha: .16)
                  : scheme.onSurface.withValues(alpha: .08),
              foregroundColor: accent,
            ),
            icon: loading
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: accent),
                  )
                : Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: 19,
                    color: accent,
                  ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) {
                    final box = context.findRenderObject() as RenderBox?;
                    if (box == null || duration <= Duration.zero) return;
                    final local = box.globalToLocal(details.globalPosition);
                    final start = 48.0;
                    final width = (box.size.width - start - 28).clamp(1.0, 10000.0);
                    unawaited(seekFraction((local.dx - start).clamp(0.0, width) / width));
                  },
                  child: SizedBox(
                    height: 25,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: List.generate(bars.length, (index) {
                        final active = index / bars.length <= current;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 100),
                          width: 2.1,
                          height: 7 + bars[index] * (playing ? 21 : 17),
                          decoration: BoxDecoration(
                            color: active ? accent : inactive,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        );
                      }),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // In RTL layout the first child is on the right: show total duration there.
                    Text(
                      duration > Duration.zero ? formatTime(duration) : '--:--',
                      style: TextStyle(fontSize: 10, color: accent, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      formatTime(position),
                      style: TextStyle(fontSize: 10, color: accent, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'تنظیمات پخش ویس',
            padding: EdgeInsets.zero,
            iconSize: 15,
            icon: Icon(Icons.more_horiz_rounded, color: accent.withValues(alpha: .82)),
            onSelected: (value) {
              switch (value) {
                case 'back': unawaited(seekBy(-10)); break;
                case 'forward': unawaited(seekBy(10)); break;
                case '0.5': unawaited(setSpeed(.5)); break;
                case '1': unawaited(setSpeed(1)); break;
                case '1.5': unawaited(setSpeed(1.5)); break;
                case '2': unawaited(setSpeed(2)); break;
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'back', child: Text('۱۰ ثانیه عقب')),
              const PopupMenuItem(value: 'forward', child: Text('۱۰ ثانیه جلو')),
              const PopupMenuDivider(),
              PopupMenuItem(value: '0.5', child: Text('سرعت ۰٫۵x')),
              PopupMenuItem(value: '1', child: Text('سرعت ۱٫۰x ${speed == 1 ? '✓' : ''}')),
              PopupMenuItem(value: '1.5', child: Text('سرعت ۱٫۵x')),
              PopupMenuItem(value: '2', child: Text('سرعت ۲٫۰x')),
            ],
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    VoiceMessagePlaybackRegistry.unregister(player);
    unawaited(_positionSubscription?.cancel());
    unawaited(_durationSubscription?.cancel());
    unawaited(_stateSubscription?.cancel());
    unawaited(_completeSubscription?.cancel());
    unawaited(player.dispose());
    super.dispose();
  }
}
