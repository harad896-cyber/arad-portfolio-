import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
  static const _turnUrl = String.fromEnvironment('TURN_URL', defaultValue: '');
  static const _turnUser = String.fromEnvironment('TURN_USERNAME', defaultValue: '');
  static const _turnCredential = String.fromEnvironment('TURN_CREDENTIAL', defaultValue: '');

  RTCPeerConnection? _peer;
  MediaStream? _localStream;
  RealtimeChannel? _channel;
  String? _callId;
  String? _peerUserId;
  Timer? _durationTimer;
  Timer? _statusPollTimer;
  bool _cleanedUp = false;
  DateTime? _connectedAt;
  Duration _duration = Duration.zero;

  bool _starting = true;
  bool _connected = false;
  bool _muted = false;
  bool _speaker = true;
  bool _ending = false;
  RTCVideoRenderer? _localRenderer;
  RTCVideoRenderer? _remoteRenderer;
  bool _acceptedIncoming = false;
  bool _cameraEnabled = true;
  bool _frontCamera = true;
  bool _echoCancellation = true;
  bool _noiseSuppression = true;
  bool _autoGainControl = true;
  bool _audioFiltersBusy = false;
  String? _pendingOfferSdp;
  String _status = 'در حال آماده‌سازی تماس...';

  final List<RTCIceCandidate> _pendingRemoteCandidates = [];
  final Set<String> _seenSignalIds = <String>{};
  bool _remoteDescriptionSet = false;

  @override
  void initState() {
    super.initState();
    if (widget.video) {
      _localRenderer = RTCVideoRenderer();
      _remoteRenderer = RTCVideoRenderer();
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
      if (_callId == null) throw Exception('شناسه تماس نامعتبر است.');
      final row = await supabase.from('call_sessions').select('caller_id,callee_id,status,call_type,offer_sdp').eq('id', _callId!).single();
      if (_ending || !mounted) return;
      _pendingOfferSdp = row['offer_sdp']?.toString();
      _peerUserId = row['caller_id']?.toString();
      if (_peerUserId == null || _peerUserId == uid) throw Exception('تماس‌کننده نامعتبر است.');
      await _createPeerConnection();
      if (_ending || !mounted) return;
      await _setupChannel();
      if (_ending || !mounted) return;
      _startCallStatusMonitor();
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
      if (mounted) {
        setState(() { _starting = false; _status = 'تماس برقرار نشد'; });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
      }
      await _cleanup();
    }
  }

  Future<void> _acceptIncoming() async {
    final peer = _peer;
    if (peer == null || _ending) return;
    try {
      _acceptedIncoming = true;

      // The caller creates the database row before publishing offer_sdp.
      // If the callee answers during that short window, the initial read can
      // legitimately be empty and the one-shot Realtime broadcast may be
      // missed while the channel is subscribing. Re-read the authoritative
      // call row briefly instead of leaving the call stuck on its icon.
      var sdp = _pendingOfferSdp;
      final callId = _callId;
      final deadline = DateTime.now().add(const Duration(seconds: 12));
      while ((sdp == null || sdp.trim().isEmpty) &&
          callId != null && !_ending && mounted &&
          DateTime.now().isBefore(deadline)) {
        final row = await supabase.from('call_sessions')
            .select('offer_sdp,status')
            .eq('id', callId)
            .maybeSingle()
            .timeout(const Duration(seconds: 4));
        final status = row?['status']?.toString();
        if (status == 'rejected' || status == 'cancelled' || status == 'ended' ||
            status == 'failed' || status == 'missed') {
          throw Exception('تماس توسط طرف مقابل پایان یافت.');
        }
        final latest = row?['offer_sdp']?.toString();
        if (latest != null && latest.trim().isNotEmpty) {
          sdp = latest;
          _pendingOfferSdp = latest;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
      if (sdp == null || sdp.trim().isEmpty) {
        throw Exception('اطلاعات تماس از طرف مقابل دریافت نشد. دوباره تماس بگیرید.');
      }
      if (_ending || !mounted) return;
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
      if (_ending || !mounted) {
        unawaited(_finishStatus('cancelled'));
        return;
      }

      await _createPeerConnection();
      if (_ending || !mounted) return;
      await _setupChannel();
      if (_ending || !mounted) return;
      _startCallStatusMonitor();
      await _createAndSendOffer();
      if (_ending || !mounted) return;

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
      if (status == 'ended' || status == 'cancelled' || status == 'rejected' ||
          status == 'failed' || status == 'missed') {
        if (_ending) return;
        _ending = true;
        await _cleanup();
        if (mounted) Navigator.of(context).pop();
      }
    } catch (_) {}
  }

  Future<void> _setupChannel() async {
    final callId = _callId;
    if (callId == null) throw Exception('شناسه تماس ایجاد نشد.');

    // Use durable Postgres signals instead of one-shot Broadcast packets.
    // The callee may open the call screen several seconds after ringing; ICE
    // candidates sent before that point must still be available to it.
    final channel = supabase.channel('call-signals:$callId');
    channel.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'call_signals',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'session_id',
        value: callId,
      ),
      callback: (payload) {
        unawaited(_receivePersistedSignal(payload.newRecord));
      },
    );
    await channel.subscribe();
    if (_ending || !mounted) {
      try { await supabase.removeChannel(channel).timeout(const Duration(seconds: 2)); } catch (_) {}
      return;
    }
    _channel = channel;

    // Subscribe first, then backfill. Signal IDs deduplicate rows that arrive
    // both through Realtime and this initial query, closing the subscribe race.
    final existing = await supabase.from('call_signals')
        .select('id,sender_id,kind,payload,created_at')
        .eq('session_id', callId)
        .order('created_at', ascending: true)
        .limit(200)
        .timeout(const Duration(seconds: 8));
    for (final row in List<Map<String, dynamic>>.from(existing)) {
      if (_ending || !mounted) break;
      await _receivePersistedSignal(row);
    }
  }

  Future<void> _receivePersistedSignal(Map<String, dynamic> row) async {
    final id = row['id']?.toString();
    if (id == null || id.isEmpty || !_seenSignalIds.add(id)) return;
    final uid = supabase.auth.currentUser?.id;
    if (row['sender_id']?.toString() == uid) return;
    final raw = row['payload'];
    if (raw is! Map) return;
    final signal = Map<String, dynamic>.from(raw);
    if (signal['type'] == null) return;
    await _handleSignal(signal);
  }

  Future<void> _createPeerConnection() async {
    final configuration = <String, dynamic>{
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
        {'urls': 'stun:stun1.l.google.com:19302'},
        {'urls': 'stun:stun.cloudflare.com:3478'},
        // Fallback TURN; deployments can override with TURN_* environment variables.
        {'urls': 'turn:openrelay.metered.ca:80', 'username': 'openrelayproject', 'credential': 'openrelayproject'},
        {'urls': 'turn:openrelay.metered.ca:443', 'username': 'openrelayproject', 'credential': 'openrelayproject'},
        if (_turnUrl.isNotEmpty && _turnUser.isNotEmpty && _turnCredential.isNotEmpty)
          {'urls': _turnUrl, 'username': _turnUser, 'credential': _turnCredential},
      ],
      'iceCandidatePoolSize': 10,
      'iceTransportPolicy': 'all',
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
    };

    final peer = await createPeerConnection(configuration);
    if (_ending || !mounted) {
      try { await peer.close(); } catch (_) {}
      try { await peer.dispose(); } catch (_) {}
      return;
    }
    _peer = peer;

    peer.onIceCandidate = (candidate) {
      if (candidate.candidate == null || _callId == null || _ending) return;
      unawaited(_sendSignal({
        'type': 'ice',
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      }).catchError((error) {
        debugPrint('ICE candidate could not be stored: $error');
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

    final localStream = await navigator.mediaDevices.getUserMedia({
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
    if (_ending || !mounted) {
      for (final track in localStream.getTracks()) {
        try { await track.stop(); } catch (_) {}
      }
      try { await localStream.dispose(); } catch (_) {}
      return;
    }
    _localStream = localStream;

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
        if (mounted && !_acceptedIncoming) setState(() => _status = 'تماس ورودی — آماده پاسخ');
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
    final type = payload['type']?.toString();
    if (callId == null || uid == null || type == null || type.isEmpty) return;

    // call_signals.kind intentionally accepts only protocol-level values;
    // a rejected call is represented as a hangup row with type='reject' in
    // its JSON payload so the UI can distinguish it without widening schema.
    final kind = type == 'reject' ? 'hangup' : type;
    try {
      await supabase.from('call_signals').insert({
        'session_id': callId,
        'sender_id': uid,
        'kind': kind,
        'payload': payload,
      }).timeout(const Duration(seconds: 8));
    } catch (error) {
      debugPrint('Durable call signal $type failed: $error');
      rethrow;
    }
  }

  Future<void> _markConnected() async {
    if (_connected) return;
    _connected = true;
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
    _statusPollTimer?.cancel();
    _statusPollTimer = null;
    _durationTimer?.cancel();
    _durationTimer = null;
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
      onPopInvokedWithResult: (_, __) => _endCall(),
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
        body: Stack(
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
                    width: 164,
                    height: 164,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: scheme.primary.withValues(alpha: .12),
                      border: Border.all(color: scheme.primary.withValues(alpha: .25)),
                    ),
                    child: Icon(Icons.person_rounded, size: 86, color: scheme.primary),
                  ),
                  if (!widget.video) const SizedBox(height: 22),
                  if (widget.video && !_connected && _status.contains('در انتظار')) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('در حال برقراری تماس تصویری…')),
                  Text(widget.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  Text(_connected ? _formatDuration(_duration) : _status, style: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),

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

  Widget _control(IconData icon, bool active, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: active ? scheme.primary.withValues(alpha: .14) : scheme.surfaceContainerHighest.withValues(alpha: .78),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Icon(icon, color: active ? scheme.primary : scheme.onSurface, size: 25),
        ),
      ),
    );
  }
}
