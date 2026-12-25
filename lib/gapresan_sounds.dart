import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'notification_permission_gate.dart';

enum GapSound { incoming, group, channel, sent, voiceIncoming, voiceSent, voicePlay, mediaPlay, recordStart, recordStop, call, outgoingCall, videoCall, reaction }

class GapresanSounds {
  static final AudioPlayer _player = AudioPlayer();
  // Incoming message effects use their own player so a send/voice-preview
  // effect cannot stop or replace a receive alert during realtime delivery.
  static final AudioPlayer _receivePlayer = AudioPlayer();
  // Dedicated ringtone player: short message effects must never interrupt a call ring.
  static final AudioPlayer _ringPlayer = AudioPlayer();
  static SharedPreferences? _prefs;
  static bool _enabled = true;
  static double _volume = .72;
  static Timer? _ringTimer;
  static bool _ringing = false;
  static bool _initialized = false;
  static Future<void>? _initializing;
  static bool _ringToneInFlight = false;
  static bool _muted(String key) => _prefs?.getBool('sound_$key') == false;

  static Future<void> initialize() async {
    if (_initialized) return;
    final pending = _initializing;
    if (pending != null) {
      await pending;
      return;
    }
    final task = _initializeOnce();
    _initializing = task;
    try {
      await task;
    } finally {
      if (identical(_initializing, task)) _initializing = null;
    }
  }

  static Future<void> _initializeOnce() async {
    _prefs ??= await SharedPreferences.getInstance();
    _enabled = _prefs?.getBool('sound_enabled') ?? true;
    _volume = _prefs?.getDouble('sound_volume') ?? .72;
    // A failed AudioContext call must not prevent the player from being used.
    // Log each Android audio setup error separately, then continue with defaults.
    try {
      await _player.setPlayerMode(PlayerMode.mediaPlayer);
      await _player.setAudioContext(AudioContext(
        android: AudioContextAndroid(
          contentType: AndroidContentType.sonification,
          usageType: AndroidUsageType.notificationCommunicationInstant,
          audioFocus: AndroidAudioFocus.gainTransientMayDuck,
        ),
      ));
      await _player.setReleaseMode(ReleaseMode.stop);
    } catch (error, stackTrace) {
      debugPrint('Gapresan message AudioPlayer setup failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
    try {
      await _receivePlayer.setPlayerMode(PlayerMode.mediaPlayer);
      await _receivePlayer.setAudioContext(AudioContext(
        android: AudioContextAndroid(
          contentType: AndroidContentType.sonification,
          usageType: AndroidUsageType.notificationCommunicationInstant,
          audioFocus: AndroidAudioFocus.gainTransientMayDuck,
        ),
      ));
      await _receivePlayer.setReleaseMode(ReleaseMode.stop);
    } catch (error, stackTrace) {
      debugPrint('Gapresan receive AudioPlayer setup failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
    try {
      await _ringPlayer.setPlayerMode(PlayerMode.mediaPlayer);
      await _ringPlayer.setAudioContext(AudioContext(
        android: AudioContextAndroid(
          contentType: AndroidContentType.sonification,
          usageType: AndroidUsageType.notificationRingtone,
          audioFocus: AndroidAudioFocus.gainTransient,
        ),
      ));
      await _ringPlayer.setReleaseMode(ReleaseMode.stop);
    } catch (error, stackTrace) {
      debugPrint('Gapresan ringtone AudioPlayer setup failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
    _initialized = true;
  }

  /// Releases app-owned audio players before a voice note starts.
  /// Keeping ringtone, incoming and UI players alive can retain Android audio focus.
  static Future<void> stopForVoiceRecording() async {
    await initialize();
    for (final player in [_player, _receivePlayer, _ringPlayer]) {
      try {
        await player.stop();
      } catch (error) {
        debugPrint('Gapresan audio focus release failed: $error');
      }
    }
    _ringTimer?.cancel();
    _ringTimer = null;
    _ringing = false;
    debugPrint('Gapresan audio players stopped before microphone capture.');
  }

  static Future<void> play(GapSound sound) async {
    try {
      await initialize();
      final key = sound.name;
      if (!_enabled || _muted(key)) return;
      final spec = _specFor(sound);
      final isReceive = sound == GapSound.incoming ||
          sound == GapSound.group ||
          sound == GapSound.channel ||
          sound == GapSound.voiceIncoming;
      final player = isReceive ? _receivePlayer : _player;
      await player.stop();
      await player.setVolume((_volume * spec.$3).clamp(0.0, 1.0).toDouble());
      await player.play(BytesSource(_wav(spec.$1, spec.$2)));
      debugPrint('Gapresan sound played: ${sound.name} via ${isReceive ? 'receive' : 'ui'} player');
    } catch (error, stackTrace) {
      debugPrint('Gapresan sound playback failed (${sound.name}): $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  static (List<int>, int, double) _specFor(GapSound sound) => switch (sound) {
        GapSound.incoming => ([880, 1175], 150, .55),
        GapSound.group => ([523, 659, 784], 190, .38),
        GapSound.channel => ([784, 988, 1175], 145, .34),
        GapSound.voiceIncoming => ([659, 784, 988, 1175], 175, .48),
        GapSound.voiceSent => ([659, 880, 1175], 105, .38),
        GapSound.voicePlay => ([523, 659], 70, .20),
        GapSound.mediaPlay => ([392, 523], 65, .16),
        GapSound.sent => ([740, 990], 85, .32),
        GapSound.recordStart => ([520, 780], 110, .35),
        GapSound.recordStop => ([780, 520], 130, .35),
        GapSound.call => ([587, 740, 880, 1175, 880, 740], 560, .68),
        GapSound.reaction => ([1046], 65, .25),
        GapSound.outgoingCall => ([523, 659, 784, 659], 330, .42),
        GapSound.videoCall => ([587, 740, 880, 1175, 880], 340, .48),
  };

  static Uint8List _wav(List<int> notes, int noteMs) {
    const rate = 22050;
    final samples = <int>[];
    for (final hz in notes) {
      final count = rate * noteMs ~/ 1000;
      for (var i = 0; i < count; i++) {
        final edge = math.min(1.0, math.min(i / 180, (count - i) / 260));
        final fade = edge.clamp(0.0, 1.0);
        final phase = 2 * math.pi * hz * i / rate;
        // A soft, bell-like layered tone instead of a harsh single-frequency beep.
        final wave = math.sin(phase) * .76 + math.sin(phase * 2) * .16 + math.sin(phase * 3) * .08;
        samples.add((wave * fade * 9800).round());
      }
      for (var i = 0; i < rate ~/ 70; i++) { samples.add(0); }
    }
    final data = ByteData(44 + samples.length * 2);
    void ascii(int at, String value) { for (var i=0;i<value.length;i++) data.setUint8(at+i,value.codeUnitAt(i)); }
    ascii(0,'RIFF'); data.setUint32(4,36+samples.length*2,Endian.little); ascii(8,'WAVE');
    ascii(12,'fmt '); data.setUint32(16,16,Endian.little); data.setUint16(20,1,Endian.little);
    data.setUint16(22,1,Endian.little); data.setUint32(24,rate,Endian.little);
    data.setUint32(28,rate*2,Endian.little); data.setUint16(32,2,Endian.little);
    data.setUint16(34,16,Endian.little); ascii(36,'data'); data.setUint32(40,samples.length*2,Endian.little);
    for(var i=0;i<samples.length;i++) data.setInt16(44+i*2,samples[i],Endian.little);
    return data.buffer.asUint8List();
  }

  static Future<void> setEnabled(bool value) async { await initialize(); _enabled=value; await _prefs!.setBool('sound_enabled',value); if (!value) await stopRingtone(); }
  static Future<void> setVolume(double value) async { await initialize(); _volume=value; await _prefs!.setDouble('sound_volume',value); await _player.setVolume(value); await _receivePlayer.setVolume(value); }
  static Future<void> setSoundEnabled(String key,bool value) async { await initialize(); await _prefs!.setBool('sound_$key',value); }
  static Future<bool> enabledFor(String key) async { await initialize(); return _prefs!.getBool('sound_$key') ?? true; }
  static Future<void> _playRingtoneTone(GapSound sound) async {
    if (!_ringing || !_enabled || _muted(sound.name) || _ringToneInFlight) return;
    _ringToneInFlight = true;
    try {
      final spec = _specFor(sound);
      await _ringPlayer.setVolume((_volume * math.max(.88, spec.$3)).clamp(0.0, 1.0).toDouble());
      if (!_ringing) return;
      await _ringPlayer.stop();
      if (!_ringing) return;
      await _ringPlayer.play(BytesSource(_wav(spec.$1, spec.$2)));
    } catch (error, stackTrace) {
      debugPrint('Gapresan ringtone playback failed ($sound): $error');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      _ringToneInFlight = false;
    }
  }

  static Future<void> startRingtone({bool video = false, bool outgoing = false}) async {
    await stopRingtone();
    final sound = outgoing
        ? GapSound.outgoingCall
        : video
            ? GapSound.videoCall
            : GapSound.call;
    _ringing = true;
    // Keep ringing independent from message/voice effects and use a stronger
    // audio stream so ordinary UI sounds cannot cut off the incoming call.
    await _playRingtoneTone(sound);
    final interval = outgoing
        ? const Duration(milliseconds: 3200)
        : const Duration(milliseconds: 4300);
    _ringTimer = Timer.periodic(interval, (_) {
      if (_ringing) unawaited(_playRingtoneTone(sound));
    });
  }

  static Future<void> stopRingtone() async {
    _ringing = false;
    _ringTimer?.cancel();
    _ringTimer = null;
    try { await _ringPlayer.stop(); } catch (_) {}
  }
  static Future<void> stop() async {
    await stopRingtone();
  }
}

class GapresanSoundSettingsPage extends StatefulWidget {
  const GapresanSoundSettingsPage({super.key});
  @override State<GapresanSoundSettingsPage> createState()=>_GapresanSoundSettingsPageState();
}
class _GapresanSoundSettingsPageState extends State<GapresanSoundSettingsPage> {
  bool enabled=true, loading=true;
  double volume=.72;
  final Map<String,bool> switches={};
  final labels=<String,String>{
    'incoming':'پیام خصوصی جدید','group':'پیام جدید گروه','channel':'پیام جدید کانال','voiceIncoming':'ویس دریافتی جدید','sent':'ارسال پیام متنی',
    'voiceSent':'ارسال ویس','voicePlay':'شروع پخش ویس','mediaPlay':'شروع پخش موسیقی و رسانه',
    'recordStart':'شروع ضبط ویس','recordStop':'پایان ضبط ویس','call':'زنگ تماس ورودی — ملودی بلند',
    'reaction':'واکنش و لایک','outgoingCall':'شروع تماس خروجی','videoCall':'زنگ تماس تصویری — ملودی متفاوت',
  };
  @override void initState(){super.initState();_load();}
  Future<void> _load() async {
    await GapresanSounds.initialize();
    final p=await SharedPreferences.getInstance();
    if(!mounted)return;
    setState((){enabled=p.getBool('sound_enabled')??true;volume=p.getDouble('sound_volume')??.72;for(final k in labels.keys){switches[k]=p.getBool('sound_$k')??true;}loading=false;});
  }
  @override Widget build(BuildContext context){
    final cs=Theme.of(context).colorScheme;
    return Scaffold(appBar:AppBar(title:const Text('صدا و اعلان‌ها')),body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
      const NotificationPermissionSettingsTile(),
      const SizedBox(height:12),
      Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(gradient:LinearGradient(colors:[cs.primary,cs.tertiary]),borderRadius:BorderRadius.circular(22)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('امضای صوتی گپ‌رسان',style:TextStyle(color:Colors.white,fontSize:19,fontWeight:FontWeight.w900)),
        const SizedBox(height:6),const Text('زنگ تماس‌ها آهنگین و بلندتر؛ اعلان‌ها کوتاه و ظریف.',style:TextStyle(color:Colors.white70)),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('فعال‌بودن همه صداها',style:TextStyle(color:Colors.white)),value:enabled,onChanged:(v)async{setState(()=>enabled=v);await GapresanSounds.setEnabled(v);}),
        Row(children:[const Icon(Icons.volume_up,color:Colors.white),const SizedBox(width:8),const Text('بلندی صدا',style:TextStyle(color:Colors.white)),Expanded(child:Slider(value:volume,min:0,max:1,onChanged:(v){setState(()=>volume=v);GapresanSounds.setVolume(v);})),Text('${(volume*100).round()}%',style:const TextStyle(color:Colors.white))])
      ])),
      const SizedBox(height:20),const Text('صدای هر رویداد',style:TextStyle(fontWeight:FontWeight.w900,fontSize:17)),const SizedBox(height:8),
      ...labels.entries.map((e)=>Card(child:SwitchListTile(title:Text(e.value),subtitle:Text('پخش نمونه با دکمه بلندگو'),value:switches[e.key]??true,onChanged:(v)async{setState(()=>switches[e.key]=v);await GapresanSounds.setSoundEnabled(e.key,v);},secondary:IconButton(onPressed:()=>GapresanSounds.play(GapSound.values.firstWhere((x)=>x.name==e.key)),icon:const Icon(Icons.volume_up_rounded))))),
      const SizedBox(height:8),const Text('صدای موسیقی و فایل‌های صوتی از صدای رسانه گوشی پیروی می‌کند؛ افکت‌های کوتاه پیام‌رسان مستقل و قابل تنظیم‌اند.',style:TextStyle(color:Colors.grey,height:1.6)),
    ]));
  }
}
