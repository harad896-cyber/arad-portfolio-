import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'chat_core/rtc_ice_config.dart';
import 'gapresan_sounds.dart';

class CallSessionPage extends StatefulWidget {
  final String conversationId;
  final String title;
  final bool video;
  final String? existingCallId;
  final bool incoming;

  const CallSessionPage({
    super.key,
    required this.conversationId,
    required this.title,
    required this.video,
    this.existingCallId,
    this.incoming = false,
  });

  @override
  State<CallSessionPage> createState() => _CallSessionPageState();
}

class _CallSessionPageState extends State<CallSessionPage> {
  final supabase = Supabase.instance.client;
  RTCPeerConnection? _peer;
  MediaStream? _localStream;
  RealtimeChannel? _channel;
  String? _callId;
  String? _peerUserId;
  Timer? _durationTimer;
  Timer? _statusPollTimer;
  bool _cleanedUp = false;
  DateTime? _connectedAt;
  DateTime? _ringingSince;
  Duration _duration = Duration.zero;

  bool _starting = true;
  bool _connected = false;
  bool _muted = false;
  bool _speaker = true;
  bool _ending = false;
  bool _minimized = false;
  RTCVideoRenderer? _localRenderer;
  RTCVideoRenderer? _remoteRenderer;
  bool _acceptedIncoming = false;
  bool _acceptRequested = false;
  bool _cameraEnabled = true;
  bool _frontCamera = true;
  bool _echoCancellation = true;
  bool _noiseSuppression = true;
  bool _autoGainControl = true;
  bool _audioFiltersBusy = false;
  String? _pendingOfferSdp;
  String _status = 'در حال آماده‌سازی تماس...';

  final List<RTCIceCandidate> _pendingRemoteCandidates = [];
  final List<Map<String, dynamic>> _pendingSignals = [];
  final Set<String> _seenSignalFingerprints = <String>{};
  DateTime _signalCursor = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  bool _remoteDescriptionSet = false;
  bool _browserMediaReady = false;
  String? _browserMediaError;
  MediaStream? _preacquiredStream;

  @override
  void initState() {
    super.initState();
    if (widget.video) {
      _localRenderer = RTCVideoRenderer();
      _remoteRenderer = RTCVideoRenderer();
    }
    if (kIsWeb) {
      // Browsers may reject camera/microphone prompts started automatically
      // after navigation or network awaits. Ask from an explicit user tap.
      _starting = false;
      _status = 'برای شروع تماس، دسترسی دوربین و میکروفن را فعال کنید.';
    } else if (widget.video) {
      unawaited(_prepareAndStart());
    } else {
      unawaited(_startCallFlow());
    }
  }

  Future<void> _prepareAndStart() async {
    try {
      await _initRenderers();
    } catch (_) {}
    if (_cleanedUp) return;
    await _startCallFlow();
  }

  Future<void> _requestBrowserMediaAndStart() async {
    if (!kIsWeb || _browserMediaReady || _starting || _ending) return;
    setState(() {
      _starting = true;
      _browserMediaError = null;
      _status = 'در حال درخواست دسترسی دوربین و میکروفن...';
    });
    try {
      // Invoke getUserMedia immediately in the tap handler, before any
      // Supabase, renderer, or peer-connection await can consume user activation.
      final request = navigator.mediaDevices.getUserMedia({
        'audio': {
          'echoCancellation': _echoCancellation,
          'noiseSuppression': _noiseSuppression,
          'autoGainControl': _autoGainControl,
        },
        'video': widget.video ? {
          'width': {'ideal': 960, 'max': 960},
          'height': {'ideal': 540, 'max': 540},
          'frameRate': {'ideal': 24, 'max': 24},
          'facingMode': 'user',
        } : false,
      });
      _preacquiredStream = await request;
      await _initRenderers();
      if (_ending || !mounted) {
        for (final track in _preacquiredStream?.getTracks() ?? <MediaStreamTrack>[]) {
          try { await track.stop(); } catch (_) {}
        }
        await _preacquiredStream?.dispose();
        _preacquiredStream = null;
        return;
      }
      if (widget.video && _localRenderer != null) {
        _localRenderer!.srcObject = _preacquiredStream;
      }
      setState(() {
        _browserMediaReady = true;
        _status = 'دسترسی آماده شد؛ در حال اتصال...';
      });
      await _startCallFlow();
    } catch (error) {
      final raw = error.toString().toLowerCase();
      final denied = raw.contains('notallowederror') ||
          raw.contains('permissiondenied') ||
          raw.contains('permission denied') ||
          raw.contains('not allowed');
      final message = denied
          ? 'دسترسی دوربین یا میکروفن مسدود است. مجوز این سایت را در تنظیمات مرورگر روی «مجاز» بگذارید و دوباره تلاش کنید.'
          : 'دوربین یا میکروفن در دسترس نیست. اتصال دستگاه و مجوزها را بررسی کنید.';
      if (mounted) {
        setState(() {
          _starting = false;
          _browserMediaError = message;
          _status = message;
        });
      }
    }
  }

  Future<void> _playCallFeedback() async {
    try {
      await HapticFeedback.mediumImpact();
    } catch (_) {
      // Haptics are best-effort; call setup must never fail because of them.
    }
  }

  Future<void> _startCallFlow() async {
    if (widget.incoming && widget.existingCallId != null) {
      await _startIncomingCall();
    } else {
      await _startOutgoingCall();
    }
  }

  Future<void> _initRenderers() async {
    await _localRenderer?.initialize();
    await _remoteRenderer?.initialize();
  }

  Future<void> _startIncomingCall() async {
    try {
      if (_ending || !mounted) return;
      final uid = supabase.auth.currentUser?.id;
      if (uid == null) throw Exception('برای تماس باید وارد حساب شوید.');
      _callId = widget.existingCallId;
      _ringingSince = DateTime.now();
      // Use the user's separately configurable incoming voice/video ringtone.
      unawaited(GapresanSounds.startRingtone(video: widget.video));
      unawaited(_playCallFeedback());
      if (_callId == null) throw Exception('شناسه تماس نامعتبر است.');
      final row = await supabase.from('call_sessions').select('caller_id,callee_id,status,call_type,offer_sdp').eq('id', _callId!).single();
      if (_ending || !mounted) return;
      _pendingOfferSdp = row['offer_sdp']?.toString();
      _peerUserId = row['caller_id']?.toString();
      if (_peerUserId == null || _peerUserId == uid) throw Exception('تماس‌کننده نامعتبر است.');
      await _setupChannel();
      if (_ending || !mounted) return;
      _startCallStatusMonitor();
      await _createPeerConnection();
      if (_ending || !mounted) return;
      // WebRTC may change Android's audio route while opening the microphone.
      // Re-arm the incoming ringtone after the audio session is established.
      unawaited(GapresanSounds.startRingtone(video: widget.video));
      if (_acceptRequested && _pendingOfferSdp != null && !_acceptedIncoming) {
        unawaited(_acceptIncoming());
      }
      if (mounted) {
        setState(() {
          _starting = false;
          _status = 'تماس ورودی';
        });
      }
    } catch (e) {
      if (_ending || !mounted) {
        unawaited(_cleanup());
        return;
      }
      if (_callId != null) unawaited(_finishStatus('failed'));
      if (mounted) {
        setState(() { _starting = false; _status = 'تماس برقرار نشد'; });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
      await _cleanup();
    }
  }

  Future<void> _acceptIncoming() async {
    _acceptRequested = true;
    final sdp = _pendingOfferSdp;
    final peer = _peer;
    if (sdp == null || peer == null) {
      if (mounted) setState(() => _status = 'در انتظار اطلاعات تماس...');
      return;
    }
    try {
      _acceptedIncoming = true;
      _acceptRequested = false;
      await GapresanSounds.stopRingtone();
      await peer.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
      _remoteDescriptionSet = true;
      await _flushRemoteCandidates();
      final answer = await peer.createAnswer({'offerToReceiveAudio': 1, 'offerToReceiveVideo': widget.video ? 1 : 0, 'voiceActivityDetection': true});
      await peer.setLocalDescription(answer);
      await _sendSignal({'type': 'answer', 'sdp': answer.sdp});
      if (_callId != null) {
        await supabase.from('call_sessions').update({
          'status': 'accepted',
          'accepted_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', _callId!);
      }
      if (mounted) setState(() => _status = 'در حال اتصال...');
    } catch (_) {
      await _failCall('پذیرش تماس ناموفق بود.');
    }
  }

  Future<void> _rejectIncoming() async {
    if (_ending) return;
    _ending = true;
    unawaited(GapresanSounds.stopRingtone());
    // Rejection must leave the screen even when Realtime or the database is slow.
    unawaited(_sendSignal({'type': 'reject'}).timeout(const Duration(seconds: 1)).catchError((_) {}));
    unawaited(_finishStatus('rejected'));
    if (mounted) Navigator.of(context).pop();
    unawaited(_cleanup());
  }

  Future<String?> _findPeerUserId() async {
    final uid = supabase.auth.currentUser?.id;
    if (uid == null) return null;
    final rows = List<Map<String, dynamic>>.from(
      await supabase.from('conversation_members').select('user_id').eq('conversation_id', widget.conversationId),
    );
    for (final row in rows) {
      final id = row['user_id']?.toString();
      if (id != null && id.isNotEmpty && id != uid) return id;
    }
    return null;
  }

  Future<void> _startOutgoingCall() async {
    try {
      if (_ending || !mounted) return;
      final uid = supabase.auth.currentUser?.id;
      if (uid == null) throw Exception('برای تماس باید وارد حساب شوید.');
      _peerUserId = await _findPeerUserId();
      if (_ending || !mounted) return;
      if (_peerUserId == null) throw Exception('طرف مقابل این گفت‌وگو پیدا نشد.');

      final row = await supabase.from('call_sessions').insert({
        'conversation_id': widget.conversationId,
        'caller_id': uid,
        'callee_id': _peerUserId,
        'call_type': widget.video ? 'video' : 'voice',
        'status': 'ringing',
      }).select('id').single();
      // If the user hangs up while the insert is in flight, still retain the
      // session id and close the server-side ringing state instead of orphaning it.
      _callId = row['id'].toString();
      _ringingSince = DateTime.now();
      // Play the distinct, configurable outgoing-call tone while awaiting an answer.
      unawaited(GapresanSounds.startRingtone(video: widget.video, outgoing: true));
      unawaited(_playCallFeedback());
      if (_ending || !mounted) {
        unawaited(_finishStatus('cancelled'));
        return;
      }

      await _setupChannel();
      if (_ending || !mounted) return;
      _startCallStatusMonitor();
      await _createPeerConnection();
      if (_ending || !mounted) return;
      await _createAndSendOffer();
      if (_ending || !mounted) return;
      // Keep the caller's ringback audible after WebRTC has claimed the audio
      // session; it is stopped as soon as the peer connects or the call ends.
      unawaited(GapresanSounds.startRingtone(video: widget.video, outgoing: true));

      if (mounted) {
        setState(() {
          _starting = false;
          _status = 'در انتظار پاسخ...';
        });
      }
    } catch (e) {
      if (_ending || !mounted) {
        unawaited(_cleanup());
        return;
      }
      if (_callId != null) unawaited(_finishStatus('failed'));
      if (mounted) {
        setState(() {
          _starting = false;
          _status = 'تماس برقرار نشد';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
      await _cleanup();
    }
  }

  void _startCallStatusMonitor() {
    _statusPollTimer?.cancel();
    _statusPollTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(_pollCallStatus());
    });
  }

  Future<void> _pollCallStatus() async {
    final id = _callId;
    if (id == null || _ending) return;
    try {
      final row = await supabase.from('call_sessions').select('status').eq('id', id).maybeSingle();
      final status = row?['status']?.toString();
      if (status == null) return;
      if (status == 'ringing') {
        final since = _ringingSince ?? DateTime.now();
        if (DateTime.now().difference(since) >= const Duration(seconds: 45)) {
          final endedAt = DateTime.now().toUtc().toIso8601String();
          try {
            await supabase.from('call_sessions').update({
              'status': 'missed',
              'ended_at': endedAt,
            }).eq('id', id).eq('status', 'ringing');
          } catch (_) {}
          if (_ending) return;
          _ending = true;
          if (mounted) setState(() => _status = 'تماس بی‌پاسخ ماند');
          await _cleanup();
          if (mounted) Navigator.of(context).pop();
          return;
        }
      }
      if (status == 'ended' || status == 'cancelled' || status == 'missed' || status == 'rejected' || status == 'failed') {
        if (_ending) return;
        _ending = true;
        await _cleanup();
        if (mounted) Navigator.of(context).pop();
        return;
      }
      await _pollPersistedSignals(id);
    } catch (_) {}
  }

  Future<void> _pollPersistedSignals(String callId) async {
    final uid = supabase.auth.currentUser?.id;
    if (uid == null || _ending) return;
    try {
      final rows = await supabase.from('call_signals')
          .select('sender_id,payload,created_at')
          .eq('session_id', callId)
          .neq('sender_id', uid)
          .gte('created_at', _signalCursor.toIso8601String())
          .order('created_at')
          .limit(200);
      for (final row in rows as List) {
        final raw = row['payload'];
        if (raw is Map) _queueSignal(Map<String, dynamic>.from(raw));
        final createdAt = DateTime.tryParse(row['created_at']?.toString() ?? '');
        if (createdAt != null && createdAt.isAfter(_signalCursor)) {
          _signalCursor = createdAt.toUtc();
        }
      }
    } catch (error) {
      debugPrint('Persisted call signal poll deferred: $error');
    }
  }

  Future<void> _setupChannel() async {
    final callId = _callId;
    if (callId == null) throw Exception('شناسه تماس ایجاد نشد.');
    final channel = supabase.channel('call:$callId', opts: const RealtimeChannelConfig(private: true));
    channel.onBroadcast(event: 'signal', callback: (payload) {
      _queueSignal(Map<String, dynamic>.from(payload));
    });
    channel.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'call_signals',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'session_id',
        value: callId,
      ),
      callback: (change) {
        final record = change.newRecord;
        if (record['sender_id']?.toString() == supabase.auth.currentUser?.id) return;
        final raw = record['payload'];
        if (raw is Map) _queueSignal(Map<String, dynamic>.from(raw));
      },
    );
    await channel.subscribe();
    // The call may have been dismissed while Realtime was subscribing. In that
    // case cleanup has already run, so remove this late channel explicitly.
    if (_ending || !mounted) {
      try { await supabase.removeChannel(channel).timeout(const Duration(seconds: 2)); } catch (_) {}
      return;
    }
    _channel = channel;
    // Replay signals that arrived before this device joined the private channel.
    try {
      final uid = supabase.auth.currentUser?.id;
      if (uid != null) {
        final rows = await supabase.from('call_signals')
            .select('sender_id,payload')
            .eq('session_id', callId)
            .neq('sender_id', uid)
            .order('created_at')
            .limit(200);
        for (final row in rows as List) {
          final raw = row['payload'];
          if (raw is Map) _queueSignal(Map<String, dynamic>.from(raw));
        }
      }
    } catch (error) {
      debugPrint('Call signal replay deferred: $error');
    }
  }

  Future<void> _createPeerConnection() async {
    // اعتبارنامه TURN کوتاه‌عمر از Edge Function گرفته می‌شود؛ خطا مانع تماس STUN نمی‌شود.
    var configuration = RtcIceServerConfig.peerConfiguration();
    try {
      final response = await supabase.functions
          .invoke('get-turn-credentials')
          .timeout(const Duration(seconds: 5));
      if (response.status >= 200 && response.status < 300 &&
          response.data is Map) {
        final payload = Map<String, dynamic>.from(response.data as Map);
        final rawUrls = payload['urls'];
        final turnUrls = rawUrls is List
            ? rawUrls.map((value) => value.toString()).toList()
            : <String>[];
        configuration = RtcIceServerConfig.peerConfiguration(
          turnUrls: turnUrls,
          username: payload['username']?.toString(),
          credential: payload['credential']?.toString(),
        );
      }
    } catch (error) {
      // اگر سرویس TURN در دسترس نبود، تماس با STUN امتحان می‌شود.
      debugPrint('Ephemeral TURN credentials unavailable: $error');
    }
    if (_ending || !mounted) return;

    final peer = await createPeerConnection(configuration);
    if (_ending || !mounted) {
      try { await peer.close(); } catch (_) {}
      try { await peer.dispose(); } catch (_) {}
      return;
    }
    _peer = peer;

    peer.onIceCandidate = (candidate) {
      if (candidate.candidate == null) return;
      unawaited(_sendSignal({
        'type': 'ice',
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      }));
    };

    peer.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _markConnected();
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _failCall('اتصال تماس ناموفق شد.');
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        if (mounted && !_ending) setState(() => _status = 'ارتباط ناپایدار...');
      }
    };

    final localStream = _preacquiredStream ?? await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': _echoCancellation,
        'noiseSuppression': _noiseSuppression,
        'autoGainControl': _autoGainControl,
      },
      'video': widget.video ? {
        'width': {'ideal': 960, 'max': 960},
        'height': {'ideal': 540, 'max': 540},
        'frameRate': {'ideal': 24, 'max': 24},
        'facingMode': 'user',
      } : false,
    });
    _preacquiredStream = null;
    if (_ending || !mounted) {
      for (final track in localStream.getTracks()) {
        try { await track.stop(); } catch (_) {}
      }
      try { await localStream.dispose(); } catch (_) {}
      return;
    }
    _localStream = localStream;
    // Start calls on speaker by default so the caller hears ringback and both
    // sides can hear the conversation without relying on a stale device route.
    try {
      await Helper.setSpeakerphoneOn(true);
    } catch (error) {
      debugPrint('Could not enable call speaker route: $error');
    }

    if (widget.video && _localRenderer != null) {
      _localRenderer!.srcObject = _localStream;
    }
    for (final track in _localStream!.getTracks()) {
      if (_ending || !mounted) return;
      await peer.addTrack(track, _localStream!);
    }
    peer.onTrack = (event) {
      if (event.streams.isNotEmpty && _remoteRenderer != null) {
        _remoteRenderer!.srcObject = event.streams.first;
      }
    };
    final pendingSignals = List<Map<String, dynamic>>.from(_pendingSignals);
    _pendingSignals.clear();
    for (final signal in pendingSignals) {
      if (_ending || !mounted) break;
      await _handleSignal(signal);
    }
  }

  String _signalFingerprint(Map<String, dynamic> payload) => [
    payload['type'] ?? '',
    payload['sdp'] ?? '',
    payload['candidate'] ?? '',
    payload['sdpMid'] ?? '',
    payload['sdpMLineIndex'] ?? '',
  ].join('|');

  void _queueSignal(Map<String, dynamic> payload) {
    if (_ending || !mounted) return;
    final senderId = payload['sender_id']?.toString();
    if (senderId != null && senderId == supabase.auth.currentUser?.id) return;
    final signal = payload['payload'] is Map
        ? Map<String, dynamic>.from(payload['payload'] as Map)
        : payload;
    final fingerprint = _signalFingerprint(signal);
    if (!_seenSignalFingerprints.add(fingerprint)) return;
    if (_peer == null) {
      _pendingSignals.add(signal);
    } else {
      unawaited(_handleSignal(signal));
    }
  }

  Future<void> _createAndSendOffer() async {
    final peer = _peer;
    if (peer == null) return;
    final offer = await peer.createOffer({
      'offerToReceiveAudio': 1,
      'offerToReceiveVideo': widget.video ? 1 : 0,
      'voiceActivityDetection': true,
      'iceRestart': true,
    });
    await peer.setLocalDescription(offer);
    await supabase.from('call_sessions').update({'offer_sdp': offer.sdp}).eq('id', _callId!);
    await _sendSignal({'type': 'offer', 'sdp': offer.sdp});
  }

  Future<void> _handleSignal(Map<String, dynamic> payload) async {
    final type = payload['type']?.toString();
    final peer = _peer;
    if (peer == null) return;

    try {
      if (type == 'offer' && widget.incoming) {
        _pendingOfferSdp = payload['sdp']?.toString();
        if (_acceptRequested && !_acceptedIncoming) {
          unawaited(_acceptIncoming());
        } else if (mounted && !_acceptedIncoming) {
          setState(() => _status = 'تماس ورودی — آماده پاسخ');
        }
      } else if (type == 'answer') {
        final sdp = payload['sdp']?.toString();
        if (sdp == null) return;
        await peer.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
        _remoteDescriptionSet = true;
        await _flushRemoteCandidates();
      } else if (type == 'ice') {
        final candidate = payload['candidate']?.toString();
        if (candidate == null || candidate.isEmpty) return;
        final ice = RTCIceCandidate(
          candidate,
          payload['sdpMid']?.toString(),
          (payload['sdpMLineIndex'] as num?)?.toInt(),
        );
        if (_remoteDescriptionSet) {
          await peer.addCandidate(ice);
        } else {
          _pendingRemoteCandidates.add(ice);
        }
      } else if (type == 'reject' || type == 'hangup') {
        if (_ending) return;
        _ending = true;
        if (mounted) {
          setState(() => _status = type == 'reject' ? 'تماس رد شد' : 'تماس پایان یافت');
          Navigator.of(context).pop();
        }
        unawaited(_finishStatus(type == 'reject' ? 'rejected' : 'ended'));
        unawaited(_cleanup());
      }
    } catch (_) {
      await _failCall('خطا در برقراری ارتباط صوتی.');
    }
  }

  Future<void> _flushRemoteCandidates() async {
    final peer = _peer;
    if (peer == null) return;
    for (final candidate in List<RTCIceCandidate>.from(_pendingRemoteCandidates)) {
      await peer.addCandidate(candidate);
    }
    _pendingRemoteCandidates.clear();
  }

  Future<void> _sendSignal(Map<String, dynamic> payload) async {
    final callId = _callId;
    final uid = supabase.auth.currentUser?.id;
    if (callId == null || uid == null) return;

    // Persist SDP and ICE signals so late subscribers and transient Realtime
    // disconnects do not lose the negotiation state.
    try {
      await supabase.from('call_signals').insert({
        'session_id': callId,
        'sender_id': uid,
        'kind': payload['type']?.toString() == 'reject' ? 'hangup' : (payload['type']?.toString() ?? 'unknown'),
        'payload': payload,
      });
    } catch (error) {
      debugPrint('Call signal persistence failed; using Realtime fallback: $error');
    }

    final channel = _channel;
    if (channel != null) {
      try {
        await channel.sendBroadcastMessage(event: 'signal', payload: payload);
      } catch (error) {
        debugPrint('Call signal broadcast fallback failed: $error');
      }
    }
  }

  Future<void> _markConnected() async {
    if (_connected) return;
    _connected = true;
    unawaited(GapresanSounds.stopRingtone());
    _connectedAt = DateTime.now();
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final started = _connectedAt;
      if (!mounted || started == null) return;
      setState(() => _duration = DateTime.now().difference(started));
    });

    if (_callId != null) {
      await supabase.from('call_sessions').update({
        'status': 'accepted',
        'accepted_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', _callId!);
    }
    if (mounted) setState(() => _status = 'متصل');
  }

  Future<void> _showAudioFilters() async {
    var echoCancellation = _echoCancellation;
    var noiseSuppression = _noiseSuppression;
    var autoGainControl = _autoGainControl;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('بهبود صدای تماس', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text('برای صدای واضح‌تر؛ پشتیبانی این گزینه‌ها به دستگاه و مرورگر بستگی دارد.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: noiseSuppression,
                  title: const Text('کاهش صدای محیط'),
                  subtitle: const Text('کم‌کردن صدای باد، فن و نویز پس‌زمینه'),
                  onChanged: (value) => setSheetState(() => noiseSuppression = value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: echoCancellation,
                  title: const Text('حذف اکو'),
                  subtitle: const Text('کاهش برگشت صدای طرف مقابل به میکروفون'),
                  onChanged: (value) => setSheetState(() => echoCancellation = value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: autoGainControl,
                  title: const Text('تنظیم خودکار بلندی صدا'),
                  subtitle: const Text('متعادل‌کردن بلندی صدای میکروفون'),
                  onChanged: (value) => setSheetState(() => autoGainControl = value),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _audioFiltersBusy ? null : () async {
                      Navigator.of(sheetContext).pop();
                      await _applyAudioFilters(
                        echoCancellation: echoCancellation,
                        noiseSuppression: noiseSuppression,
                        autoGainControl: autoGainControl,
                      );
                    },
                    icon: _audioFiltersBusy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.graphic_eq_rounded),
                    label: Text(_audioFiltersBusy ? 'در حال اعمال...' : 'اعمال تنظیمات'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _applyAudioFilters({
    required bool echoCancellation,
    required bool noiseSuppression,
    required bool autoGainControl,
  }) async {
    if (_ending || _audioFiltersBusy) return;
    final currentStream = _localStream;
    final peer = _peer;
    if (currentStream == null || peer == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ابتدا تماس را برقرار کنید.')));
      return;
    }

    setState(() => _audioFiltersBusy = true);
    MediaStream? replacementStream;
    try {
      replacementStream = await navigator.mediaDevices.getUserMedia({
        'audio': {
          'echoCancellation': echoCancellation,
          'noiseSuppression': noiseSuppression,
          'autoGainControl': autoGainControl,
        },
        'video': false,
      });
      final replacementTrack = replacementStream.getAudioTracks().isNotEmpty
          ? replacementStream.getAudioTracks().first
          : null;
      if (replacementTrack == null) throw Exception('میکروفون در دسترس نیست.');

      final senders = await peer.getSenders();
      RTCRtpSender? audioSender;
      for (final sender in senders) {
        if (sender.track?.kind == 'audio') {
          audioSender = sender;
          break;
        }
      }
      if (audioSender == null) throw Exception('مسیر صدای تماس پیدا نشد.');
      await audioSender.replaceTrack(replacementTrack);

      for (final oldTrack in currentStream.getAudioTracks()) {
        try { await currentStream.removeTrack(oldTrack); } catch (_) {}
        try { await oldTrack.stop(); } catch (_) {}
      }
      await currentStream.addTrack(replacementTrack);
      replacementStream = null; // The replacement track now belongs to the active call stream.
      _echoCancellation = echoCancellation;
      _noiseSuppression = noiseSuppression;
      _autoGainControl = autoGainControl;
      if (_muted) replacementTrack.enabled = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تنظیمات صدای تماس اعمال شد.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('اعمال فیلتر صدا ناموفق بود: ${e.toString().replaceFirst('Exception: ', '')}')));
      }
    } finally {
      if (replacementStream != null) {
        try { for (final track in replacementStream.getTracks()) { await track.stop(); } } catch (_) {}
        try { await replacementStream.dispose(); } catch (_) {}
      }
      if (mounted) setState(() => _audioFiltersBusy = false);
    }
  }

  Future<void> _toggleMute() async {
    final stream = _localStream;
    if (stream == null) return;
    final next = !_muted;
    for (final track in stream.getAudioTracks()) {
      track.enabled = !next;
    }
    if (mounted) setState(() => _muted = next);
  }

  Future<void> _toggleSpeaker() async {
    try {
      await Helper.setSpeakerphoneOn(!_speaker);
    } catch (_) {}
    if (mounted) setState(() => _speaker = !_speaker);
  }

  Future<void> _toggleCamera() async {
    if (!widget.video) return;
    final stream = _localStream;
    if (stream == null) return;
    final next = !_cameraEnabled;
    for (final track in stream.getVideoTracks()) {
      track.enabled = next;
    }
    if (mounted) setState(() => _cameraEnabled = next);
  }

  Future<void> _switchCamera() async {
    if (!widget.video || _ending || _cleanedUp) return;
    final stream = _localStream;
    final currentTrack = stream?.getVideoTracks().isNotEmpty == true
        ? stream!.getVideoTracks().first
        : null;
    final peer = _peer;
    if (currentTrack == null || peer == null) return;

    try {
      // First use the native WebRTC camera switch. This keeps the existing
      // sender/connection alive and is the fastest path on Android/iOS.
      try {
        await Helper.switchCamera(currentTrack);
      } catch (_) {
        // Fallback for platforms where Helper.switchCamera is unreliable:
        // reacquire the camera with the opposite facing mode and replace the
        // video sender's track without rebuilding the call.
        final nextFront = !_frontCamera;
        final replacement = await navigator.mediaDevices.getUserMedia({
          'audio': false,
          'video': {
            'width': {'ideal': 960, 'max': 960},
            'height': {'ideal': 540, 'max': 540},
            'frameRate': {'ideal': 24, 'max': 24},
            'facingMode': nextFront ? 'user' : 'environment',
          },
        });
        final nextTrack = replacement.getVideoTracks().isNotEmpty
            ? replacement.getVideoTracks().first
            : null;
        if (nextTrack == null) throw Exception('دوربین جدید در دسترس نیست.');

        final senders = await peer.getSenders();
        RTCRtpSender? videoSender;
        for (final sender in senders) {
          if (sender.track?.kind == 'video') {
            videoSender = sender;
            break;
          }
        }
        if (videoSender == null) throw Exception('مسیر ویدئو پیدا نشد.');

        await videoSender.replaceTrack(nextTrack);
        await currentTrack.stop();
        try { await stream?.removeTrack(currentTrack); } catch (_) {}
        _localStream?.addTrack(nextTrack);
        if (_localRenderer != null) _localRenderer!.srcObject = _localStream;
      }

      if (mounted) setState(() => _frontCamera = !_frontCamera);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تغییر دوربین ناموفق بود. دسترسی دوربین را بررسی کنید.')),
        );
      }
    }
  }

  Future<void> _failCall(String message) async {
    if (_ending) return;
    _ending = true;
    if (mounted) {
      setState(() => _status = message);
      Navigator.of(context).pop();
    }
    unawaited(_finishStatus('failed'));
    unawaited(_cleanup());
  }

  Future<void> _finishStatus(String status) async {
    final id = _callId;
    if (id == null) return;
    try {
      await supabase.from('call_sessions').update({
        'status': status,
        'ended_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', id).timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  Future<void> _endCall({bool notifyPeer = true}) async {
    if (_ending) return;
    _ending = true;
    final status = _connected ? 'ended' : 'cancelled';

    // Do not wait for Realtime, Postgres, camera shutdown, or channel removal
    // before dismissing the call UI. Those operations are best-effort cleanup.
    if (notifyPeer) {
      unawaited(_sendSignal({'type': 'hangup'}).timeout(const Duration(seconds: 1)).catchError((_) {}));
    }
    unawaited(_finishStatus(status));
    if (mounted) Navigator.of(context).pop();
    unawaited(_cleanup());
  }

  Future<void> _cleanup() async {
    if (_cleanedUp) return;
    _cleanedUp = true;
    await GapresanSounds.stopRingtone();
    _statusPollTimer?.cancel();
    _statusPollTimer = null;
    _durationTimer?.cancel();
    _durationTimer = null;
    _pendingRemoteCandidates.clear();
    _pendingSignals.clear();
    _seenSignalFingerprints.clear();
    try {
      for (final track in _preacquiredStream?.getTracks() ?? <MediaStreamTrack>[]) {
        await track.stop();
      }
      await _preacquiredStream?.dispose();
    } catch (_) {}
    _preacquiredStream = null;
    try {
      for (final track in _localStream?.getTracks() ?? <MediaStreamTrack>[]) {
        await track.stop();
      }
    } catch (_) {}
    try { await _localStream?.dispose(); } catch (_) {}
    _localStream = null;
    try { await _localRenderer?.dispose(); } catch (_) {}
    try { await _remoteRenderer?.dispose(); } catch (_) {}
    _localRenderer = null;
    _remoteRenderer = null;

    try {
      await _peer?.close();
      await _peer?.dispose();
    } catch (_) {}
    _peer = null;

    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try { await supabase.removeChannel(channel).timeout(const Duration(seconds: 2)); } catch (_) {}
    }
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${d.inHours > 0 ? '${d.inHours.toString().padLeft(2, '0')}:' : ''}$m:$s';
  }

  @override
  void dispose() {
    _statusPollTimer?.cancel();
    unawaited(_cleanup());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, __) {
        if (didPop || _ending || _minimized) return;
        // Android back only minimizes the call UI; it must never hang up.
        setState(() => _minimized = true);
      },
      child: Scaffold(
        backgroundColor: scheme.brightness == Brightness.dark ? const Color(0xFF090A0D) : const Color(0xFFEFF2F7),
        appBar: AppBar(
          title: Text(widget.video ? 'تماس تصویری' : 'تماس صوتی'),
          backgroundColor: Colors.transparent,
          elevation: 0,
          actions: [
            IconButton(
              tooltip: 'فیلتر و بهبود صدا',
              onPressed: _audioFiltersBusy ? null : _showAudioFilters,
              icon: const Icon(Icons.graphic_eq_rounded),
            ),
          ],
        ),
        body: kIsWeb && !_browserMediaReady
            ? _buildBrowserPermissionGate(scheme)
            : _minimized
                ? _buildMinimizedCall(scheme)
                : Stack(
          fit: StackFit.expand,
          children: [
            if (widget.video && _remoteRenderer != null)
              Positioned.fill(
                child: RTCVideoView(_remoteRenderer!, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
              ),
            if (widget.video && _localRenderer != null)
              Positioned(
                top: 18,
                right: 18,
                width: 120,
                height: 170,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: RTCVideoView(_localRenderer!, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                ),
              ),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!widget.video)
                  Container(
                    width: 184,
                    height: 184,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          scheme.primary.withValues(alpha: .24),
                          scheme.tertiary.withValues(alpha: .10),
                        ],
                      ),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: _connected ? .62 : .28),
                        width: _connected ? 2.4 : 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: scheme.primary.withValues(alpha: _connected ? .22 : .10),
                          blurRadius: _connected ? 30 : 18,
                          spreadRadius: _connected ? 3 : 0,
                        ),
                      ],
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.surface.withValues(alpha: .78),
                      ),
                      child: Icon(Icons.person_rounded, size: 86, color: scheme.primary),
                    ),
                  ),
                  if (!widget.video) const SizedBox(height: 22),
                  if (widget.video && !_connected && _status.contains('در انتظار')) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('در حال برقراری تماس تصویری…')),
                  Text(widget.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  Container(
                    margin: const EdgeInsets.only(top: 2),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: .72),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: scheme.outlineVariant.withValues(alpha: .55)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: _connected ? const Color(0xFF20B978) : (_starting ? Colors.orange : scheme.error),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 280),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          child: Text(
                            _connected ? 'متصل • ${_formatDuration(_duration)}' : _status,
                            key: ValueKey<String>(_connected ? 'connected-${_formatDuration(_duration)}' : _status),
                            style: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),

                ],
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: SafeArea(
                top: false,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    if (widget.incoming && !_acceptedIncoming) ...[
                      FilledButton.icon(onPressed: _rejectIncoming, icon: const Icon(Icons.call_end_rounded), label: const Text('رد تماس')),
                      FilledButton.icon(onPressed: _acceptIncoming, icon: const Icon(Icons.call_rounded), label: const Text('پاسخ')),
                    ] else ...[
                    _control(_muted ? Icons.mic_off_rounded : Icons.mic_rounded, _muted, _toggleMute),
                    _control(_speaker ? Icons.volume_up_rounded : Icons.volume_off_rounded, _speaker, _toggleSpeaker),
                    if (widget.video) _control(_cameraEnabled ? Icons.videocam_rounded : Icons.videocam_off_rounded, _cameraEnabled, _toggleCamera),
                    if (widget.video) _control(Icons.cameraswitch_rounded, true, _switchCamera),
                    Material(
                      color: scheme.error,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _endCall(),
                        child: const Padding(
                          padding: EdgeInsets.all(19),
                          child: Icon(Icons.call_end_rounded, color: Colors.white, size: 29),
                        ),
                      ),
                    ),
                    ],
                  ],
                ),
              ),
            ),
            if (_starting)
              Positioned(
                top: 14,
                left: 14,
                right: 14,
                child: SafeArea(
                  bottom: false,
                  child: IgnorePointer(
                    ignoring: true,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0xCC17131F),
                          borderRadius: BorderRadius.all(Radius.circular(18)),
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                              SizedBox(width: 9),
                              Text('در حال اتصال...', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBrowserPermissionGate(ColorScheme scheme) {
    final denied = _browserMediaError != null;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF071B16),
            const Color(0xFF102B27),
            scheme.surface,
          ],
        ),
      ),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: .72, end: 1),
                    duration: const Duration(milliseconds: 650),
                    curve: Curves.elasticOut,
                    builder: (context, value, child) => Transform.scale(scale: value, child: child),
                    child: Container(
                      width: 116,
                      height: 116,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF19B978).withValues(alpha: .14),
                        border: Border.all(color: const Color(0xFF42D99A).withValues(alpha: .65), width: 1.5),
                        boxShadow: [BoxShadow(color: const Color(0xFF20C987).withValues(alpha: .20), blurRadius: 34, spreadRadius: 5)],
                      ),
                      child: Icon(denied ? Icons.no_photography_rounded : Icons.video_call_rounded, size: 54, color: const Color(0xFF55E6A7)),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(widget.video ? 'آماده‌سازی تماس تصویری' : 'آماده‌سازی تماس صوتی',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 12),
                  Text(
                    denied
                      ? _browserMediaError!
                      : 'برای برقراری تماس، اجازه استفاده از ${widget.video ? 'دوربین و میکروفن' : 'میکروفن'} را بدهید. این درخواست فقط با لمس دکمه انجام می‌شود.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFD4E9E1), height: 1.7, fontSize: 14),
                  ),
                  const SizedBox(height: 26),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _starting ? null : _requestBrowserMediaAndStart,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF18B978),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 17),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      ),
                      icon: _starting
                        ? const SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Icon(denied ? Icons.refresh_rounded : Icons.lock_open_rounded),
                      label: Text(_starting ? 'در حال بررسی مجوز...' : denied ? 'تلاش دوباره' : 'فعال‌کردن و شروع تماس',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text('اگر قبلاً مجوز را رد کرده‌اید، از تنظیمات سایت در مرورگر آن را فعال کنید.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white.withValues(alpha: .62), fontSize: 11, height: 1.5)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMinimizedCall(ColorScheme scheme) {
    const callGreen = Color(0xFF159B68);
    return SafeArea(
      child: Column(
        children: [
          Material(
            color: callGreen,
            child: InkWell(
              onTap: () => setState(() => _minimized = false),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    const Icon(Icons.call_rounded, color: Colors.white),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _connected
                                ? 'تماس فعال • ${_formatDuration(_duration)}'
                                : _status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFFE8FFF4), fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.open_in_full_rounded, color: Colors.white),
                  ],
                ),
              ),
            ),
          ),
          const Spacer(),
          Icon(
            _connected ? Icons.call_rounded : Icons.phone_in_talk_rounded,
            size: 58,
            color: callGreen,
          ),
          const SizedBox(height: 12),
          Text(
            _connected ? 'تماس قطع نشده و ادامه دارد' : 'تماس همچنان برقرار است',
            style: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 8),
          Text(
            'برای بازگشت به صفحه تماس، نوار سبز بالا را لمس کنید.',
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.incoming && !_acceptedIncoming) ...[
                  FilledButton.icon(
                    onPressed: _rejectIncoming,
                    style: FilledButton.styleFrom(backgroundColor: scheme.error),
                    icon: const Icon(Icons.call_end_rounded),
                    label: const Text('رد تماس'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: _acceptIncoming,
                    style: FilledButton.styleFrom(backgroundColor: callGreen),
                    icon: const Icon(Icons.call_rounded),
                    label: const Text('پاسخ'),
                  ),
                ] else
                  FilledButton.icon(
                    onPressed: _endCall,
                    style: FilledButton.styleFrom(backgroundColor: scheme.error),
                    icon: const Icon(Icons.call_end_rounded),
                    label: const Text('پایان تماس'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _control(IconData icon, bool active, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: active ? scheme.primary.withValues(alpha: .18) : scheme.surfaceContainerHighest.withValues(alpha: .82),
        shape: BoxShape.circle,
        boxShadow: active ? [BoxShadow(color: scheme.primary.withValues(alpha: .20), blurRadius: 16, spreadRadius: 1)] : const [],
      ),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: Icon(icon, key: ValueKey<IconData>(icon), color: active ? scheme.primary : scheme.onSurface, size: 25),
          ),
        ),
      ),
    ),
    );
  }
}
