import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../../core/realtime/peer_link.dart';
import '../models/media_settings.dart';
import '../widgets/screen_self_view.dart';
import '../widgets/screen_source_picker.dart';
import 'call_media.dart';
import 'noise_reduction.dart';
import '../../../core/realtime/candidate_filter.dart';
import '../../../core/realtime/peer_connection_release.dart';

String? _negotiatedMid(RTCRtpTransceiver transceiver) {
  try {
    final mid = transceiver.mid;
    return mid.isEmpty ? null : mid;
  } catch (_) {
    return null;
  }
}

Future<RTCRtpTransceiver?> adoptOfferedVideo(RTCPeerConnection connection, RTCRtpTransceiver own) async {
  if (_negotiatedMid(own) != null) return null;
  for (final transceiver in await connection.getTransceivers()) {
    if (_negotiatedMid(transceiver) == null || transceiver.receiver.track?.kind != 'video' || transceiver.sender.track != null) continue;
    await transceiver.setDirection(TransceiverDirection.SendRecv);
    await transceiver.sender.replaceTrack(own.sender.track);
    try {
      await own.stop();
    } on Object {
      await own.sender.replaceTrack(null);
    }
    return transceiver;
  }
  return null;
}

class RemoteStream {
  Future<MediaStream>? _stream;
  MediaStream? current;

  Future<MediaStream> add(RTCTrackEvent event) async {
    if (kIsWeb && _stream == null && event.streams.isNotEmpty) _stream = Future.value(event.streams.first);
    final stream = await (_stream ??= createLocalMediaStream('remote'));
    final track = event.track;
    if (!stream.getTracks().any((existing) => existing.id == track.id)) await stream.addTrack(track);
    return current = stream;
  }

  List<MediaStreamTrack> get audioTracks => current?.getAudioTracks() ?? const [];

  Future<void> dispose() async {
    final stream = _stream;
    _stream = null;
    current = null;
    await (await stream)?.dispose();
  }
}

Future<RTCRtpTransceiver> _addStreamAudio(RTCPeerConnection connection, MediaStream microphone) => connection.addTransceiver(
  kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
  init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv, streams: [microphone]),
);

Future<RTCRtpTransceiver?> adoptOfferedStreamAudio(RTCPeerConnection connection, RTCRtpTransceiver own, Set<String?> voice) async {
  if (_negotiatedMid(own) != null) return null;
  final List<RTCRtpTransceiver> transceivers;
  try {
    transceivers = await connection.getTransceivers();
  } on Object {
    return null;
  }
  for (final transceiver in transceivers) {
    if (_negotiatedMid(transceiver) == null || transceiver.receiver.track?.kind != 'audio' || transceiver.sender.track != null) continue;
    if (voice.contains(transceiver.sender.track?.id)) continue;
    await transceiver.setDirection(TransceiverDirection.SendRecv);
    await transceiver.sender.replaceTrack(own.sender.track);
    try {
      await own.stop();
    } on Object {
      await own.sender.replaceTrack(null);
    }
    return transceiver;
  }
  return null;
}

Future<void> _applyVolumes(RTCPeerConnection connection, MediaStream microphone, {required double voice, required double stream}) async {
  final List<RTCRtpTransceiver> transceivers;
  try {
    transceivers = await connection.getTransceivers();
  } on Object {
    return;
  }
  final own = {for (final track in microphone.getAudioTracks()) track.id};
  for (final transceiver in transceivers) {
    final track = transceiver.receiver.track;
    if (track == null || track.kind != 'audio') continue;
    try {
      await Helper.setVolume(own.contains(transceiver.sender.track?.id) ? voice : stream, track);
    } on Object {
      continue;
    }
  }
}

Future<bool> _screenAudioState({bool? microphoneMuted}) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
  try {
    return await WebRTC.invokeMethod<bool, Map<String, dynamic>>('screenAudioState', {'micMuted': ?microphoneMuted}) ?? false;
  } on Object {
    return false;
  }
}

bool get _sharesSystemAudio => !kIsWeb && (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux);

typedef ScreenChooser = Future<ScreenChoice?> Function(List<DesktopCapturerSource> sources, bool offerAudio);

bool get _windowsListable => defaultTargetPlatform != TargetPlatform.linux || Platform.environment['XDG_SESSION_TYPE'] == 'x11';

bool get _windowsFromSystem => defaultTargetPlatform == TargetPlatform.linux && Platform.environment['XDG_SESSION_TYPE'] == 'wayland';

class WebRtcCallMedia implements CallMedia {
  const WebRtcCallMedia({this.settings = _defaults, this.chooseScreen});

  final MediaSettings Function() settings;
  final ScreenChooser? chooseScreen;

  static MediaSettings _defaults() => const MediaSettings();

  @override
  bool get canShareScreen =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  Future<LocalMedia> local({required bool video}) async {
    final current = settings();
    final microphone = await _openMicrophone(current);
    final renderer = RTCVideoRenderer();
    await renderer.initialize();
    final local = _WebRtcLocal(microphone, renderer, current, chooseScreen);
    if (video) await local.setCamera(true);
    return local;
  }

  @override
  Future<CallLink> open(IceConfig ice, {required bool video}) async {
    final current = settings();
    final microphone = await _openMicrophone(current);
    final local = RTCVideoRenderer();
    final remote = RTCVideoRenderer();
    await Future.wait([local.initialize(), remote.initialize()]);
    final connection = await _connection(ice);
    final link = _WebRtcCallLink(connection, microphone, local, remote, current, chooseScreen);
    await link._setup(video);
    return link;
  }
}

class _WebRtcCallLink implements CallLink {
  _WebRtcCallLink(this._connection, this._microphone, this._local, this._remote, this._settings, this._chooseScreen);

  static const _gatherTimeout = Duration(seconds: 4);
  static const _reconnectGrace = Duration(seconds: 15);

  final RTCPeerConnection _connection;
  final MediaStream _microphone;
  final RTCVideoRenderer _local;
  final RTCVideoRenderer _remote;
  final MediaSettings _settings;
  final ScreenChooser? _chooseScreen;
  final _states = StreamController<CallLinkState>.broadcast();
  final _screenEnded = StreamController<void>.broadcast();
  late RTCRtpTransceiver _videoTransceiver;
  late RTCRtpSender _videoSender;
  RTCRtpTransceiver? _streamAudio;
  double _voiceVolume = 1.0;
  double _streamVolume = 1.0;
  MediaStream? _camera;
  MediaStream? _screen;
  bool _screenIsWindow = false;
  bool _microphoneOn = true;
  bool _screenMixed = false;
  final _remoteStream = RemoteStream();
  bool _deafened = false;
  bool _closed = false;
  Timer? _grace;
  Timer? _screenMonitor;
  ScreenQuality _currentScreenLevel = ScreenQuality.medium;
  int _badScreenStats = 0;
  int _goodScreenStats = 0;

  void _startScreenMonitor() {
    _stopScreenMonitor();
    if (_settings.screen != ScreenQuality.auto) return;
    _currentScreenLevel = ScreenQuality.medium;
    _badScreenStats = 0;
    _goodScreenStats = 0;
    _screenMonitor = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (_screen == null) {
        _stopScreenMonitor();
        return;
      }
      String? reason;
      try {
        final reports = await _connection.getStats();
        for (final report in reports) {
          if (report.type == 'outbound-rtp' && report.values['kind'] == 'video') {
            reason = report.values['qualityLimitationReason']?.toString() ?? reason;
          }
        }
      } catch (_) {}
      if (isTransmissionLimited(reason)) {
        _badScreenStats++;
        _goodScreenStats = 0;
      } else {
        _goodScreenStats++;
        _badScreenStats = 0;
      }
      final next = nextAdaptiveScreenQuality(current: _currentScreenLevel, badConsecutive: _badScreenStats, goodConsecutive: _goodScreenStats);
      if (next != _currentScreenLevel) {
        _currentScreenLevel = next;
        _badScreenStats = 0;
        _goodScreenStats = 0;
        await _applyScreenBitrate(_connection, next.bitrate);
      }
    });
  }

  void _stopScreenMonitor() {
    _screenMonitor?.cancel();
    _screenMonitor = null;
  }

  @override
  Stream<CallLinkState> get states => _states.stream;

  @override
  Stream<void> get screenEnded => _screenEnded.stream;

  Future<void> _setup(bool video) async {
    for (final track in _microphone.getAudioTracks()) {
      await _connection.addTrack(track, _microphone);
    }
    final transceiver = await _connection.addTransceiver(
      kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv, streams: [_microphone]),
    );
    _videoTransceiver = transceiver;
    _videoSender = transceiver.sender;
    _streamAudio = await _addStreamAudio(_connection, _microphone);
    _connection.onTrack = (event) async {
      final stream = await _remoteStream.add(event);
      _remote.srcObject = stream;
      _applyDeafened();
      unawaited(_volumes());
      if (_settings.speaker.isNotEmpty) {
        try {
          unawaited(Helper.selectAudioOutput(_settings.speaker));
        } catch (_) {}
      }
    };
    _connection.onConnectionState = (state) {
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _grace?.cancel();
          _emit(CallLinkState.connected);
          unawaited(_limitBitrates(_connection, _settings, screen: _screen != null));
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          _grace?.cancel();
          _grace = Timer(_reconnectGrace, () => _emit(CallLinkState.failed));
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          _emit(CallLinkState.failed);
        default:
          break;
      }
    };
    if (video) await setCamera(true);
  }

  void _emit(CallLinkState state) {
    if (!_states.isClosed && !_closed) _states.add(state);
  }

  Future<String> _description() async {
    final gathered = Completer<void>();
    _connection.onIceGatheringState = (state) {
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
    };
    if (_connection.iceGatheringState == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
    await gathered.future.timeout(_gatherTimeout, onTimeout: () {});
    final sdp = await localSdp(_connection);
    if (sdp == null) throw StateError('missing local description');
    return CandidateFilter.sdp(sdp);
  }

  @override
  Future<String> offer() async {
    await _connection.setLocalDescription(await _connection.createOffer());
    return _description();
  }

  @override
  Future<String> answer(String offer) async {
    await _connection.setRemoteDescription(RTCSessionDescription(offer, 'offer'));
    final adopted = await adoptOfferedVideo(_connection, _videoTransceiver);
    if (adopted != null) {
      _videoTransceiver = adopted;
      _videoSender = adopted.sender;
    }
    final own = _streamAudio;
    final adoptedAudio = own == null ? null : await adoptOfferedStreamAudio(_connection, own, _voiceTracks);
    if (adoptedAudio != null) _streamAudio = adoptedAudio;
    await _connection.setLocalDescription(await _connection.createAnswer());
    unawaited(_volumes());
    return _description();
  }

  @override
  Future<void> complete(String answer) async {
    await _connection.setRemoteDescription(RTCSessionDescription(answer, 'answer'));
    unawaited(_volumes());
  }

  Set<String?> get _voiceTracks => {for (final track in _microphone.getAudioTracks()) track.id};

  Future<void> _volumes() => _applyVolumes(_connection, _microphone, voice: _voiceVolume, stream: _streamVolume);

  @override
  Future<void> setVolume(double volume) async {
    _voiceVolume = volume.clamp(0.0, 2.0);
    await _volumes();
  }

  @override
  Future<void> setStreamVolume(double volume) async {
    _streamVolume = volume.clamp(0.0, 2.0);
    await _volumes();
  }

  @override
  Future<void> setMicrophone(bool enabled) async {
    _microphoneOn = enabled;
    await _applyMicrophone();
  }

  Future<void> _applyMicrophone() async {
    for (final track in _microphone.getAudioTracks()) {
      track.enabled = _microphoneOn || _screenMixed;
    }
    if (_screenMixed) await _screenAudioState(microphoneMuted: !_microphoneOn);
  }

  Future<void> _unmix() async {
    if (!_screenMixed) return;
    _screenMixed = false;
    await _applyMicrophone();
  }

  Future<void> _stop(MediaStream? stream) async {
    if (stream == null) return;
    for (final track in stream.getTracks()) {
      await track.stop();
    }
    await stream.dispose();
  }

  Future<void> _showLocal() async {
    _local.srcObject = _screen ?? _camera;
    await _videoSender.replaceTrack((_screen ?? _camera)?.getVideoTracks().firstOrNull);
    await _streamAudio?.sender.replaceTrack(_screen?.getAudioTracks().firstOrNull);
    await _limitBitrates(_connection, _settings, screen: _screen != null);
  }

  @override
  Future<bool> setCamera(bool enabled) async {
    if (!enabled) {
      final camera = _camera;
      _camera = null;
      await _showLocal();
      await _stop(camera);
      return true;
    }
    if (_camera != null) return true;
    try {
      _camera = await navigator.mediaDevices.getUserMedia({'audio': false, 'video': _settings.cameraConstraints(mobile: _mobile)});
    } on Object {
      return false;
    }
    await _showLocal();
    return true;
  }

  @override
  Future<bool> setScreen(bool enabled) async {
    if (!enabled) {
      _stopScreenMonitor();
      final screen = _screen;
      _screen = null;
      await _showLocal();
      await _stop(screen);
      await _stopAndroidScreenCapture();
      await _unmix();
      return true;
    }
    if (_screen != null) return true;
    try {
      final chosen = await _screenConstraints(_settings.screen, _chooseScreen);
      if (chosen == null) return false;
      _screenIsWindow = chosen.window;
      _screen = await navigator.mediaDevices.getDisplayMedia(chosen.constraints);
    } on Object {
      await _stopAndroidScreenCapture();
      return false;
    }
    final track = _screen!.getVideoTracks().firstOrNull;
    if (track == null) {
      await setScreen(false);
      return false;
    }
    _screenMixed = await _screenAudioState(microphoneMuted: !_microphoneOn);
    await _applyMicrophone();
    track.onEnded = () {
      _stopAndroidScreenCapture();
      _stopScreenMonitor();
      unawaited(_unmix());
      if (!_screenEnded.isClosed) _screenEnded.add(null);
    };
    await _showLocal();
    _startScreenMonitor();
    return true;
  }

  void _applyDeafened() {
    for (final track in _remoteStream.audioTracks) {
      track.enabled = !_deafened;
    }
  }

  @override
  void setDeafened(bool deafened) {
    _deafened = deafened;
    _applyDeafened();
  }

  @override
  Widget localView() => switch (_screen?.getVideoTracks().firstOrNull) {
    final track? when !_screenIsWindow => ScreenSelfView(key: ValueKey(track.id), track: track),
    _ => RTCVideoView(_local, mirror: _screen == null, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
  };

  @override
  Widget remoteView({required bool contain}) =>
      RTCVideoView(_remote, objectFit: contain ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover);

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _stopScreenMonitor();
    _grace?.cancel();
    await _states.close();
    await _screenEnded.close();
    final camera = _camera;
    final screen = _screen;
    _camera = null;
    _screen = null;
    _local.srcObject = null;
    _remote.srcObject = null;
    for (final sender in await _connection.getSenders()) {
      await sender.replaceTrack(null);
      await _connection.removeTrack(sender);
    }
    await Future.wait([_stop(camera), _stop(screen), _stop(_microphone)]);
    await _stopAndroidScreenCapture();
    await releasePeerConnection(_connection);
    await Future.wait([_local.dispose(), _remote.dispose()]);
    await _remoteStream.dispose();
  }
}

bool get _mobile => kIsWeb || defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

Future<MediaStream> _openMicrophone(MediaSettings settings) async {
  await noiseReduction.apply(settings);
  try {
    return await navigator.mediaDevices.getUserMedia({'audio': settings.audioConstraints(), 'video': false});
  } on Object {
    if (settings.microphone.isEmpty) throw const CallMediaException('microphone');
  }
  try {
    return await navigator.mediaDevices.getUserMedia({'audio': settings.copyWith(microphone: '').audioConstraints(), 'video': false});
  } on Object {
    throw const CallMediaException('microphone');
  }
}

Future<void> _limitBitrates(RTCPeerConnection connection, MediaSettings settings, {required bool screen}) async {
  final List<RTCRtpSender> senders;
  try {
    senders = await connection.getSenders();
  } on Exception {
    return;
  }
  for (final sender in senders) {
    final kind = sender.track?.kind;
    final limit = switch (kind) {
      'audio' => settings.audio.bitrate,
      'video' => screen ? settings.screen.bitrate : settings.camera.bitrate,
      _ => null,
    };
    final encodings = sender.parameters.encodings;
    if (limit == null || encodings == null || encodings.isEmpty) continue;
    for (final encoding in encodings) {
      encoding.maxBitrate = limit;
    }
    try {
      await sender.setParameters(sender.parameters..encodings = encodings);
    } on Exception {
      continue;
    }
  }
}

Future<void> _applyScreenBitrate(RTCPeerConnection connection, int bitrate) async {
  final List<RTCRtpSender> senders;
  try {
    senders = await connection.getSenders();
  } on Exception {
    return;
  }
  for (final sender in senders) {
    if (sender.track?.kind != 'video') continue;
    final encodings = sender.parameters.encodings;
    if (encodings == null || encodings.isEmpty) continue;
    for (final encoding in encodings) {
      encoding.maxBitrate = bitrate;
    }
    try {
      await sender.setParameters(sender.parameters..encodings = encodings);
    } on Exception {
      continue;
    }
  }
}

Future<RTCPeerConnection> _connection(IceConfig ice) => createPeerConnection({
  'iceServers': [
    if (ice.urls.isNotEmpty) {'urls': ice.urls, 'username': ?ice.username, 'credential': ?ice.credential},
  ],
  'sdpSemantics': 'unified-plan',
});

Future<String> _gathered(RTCPeerConnection connection) async {
  final gathered = Completer<void>();
  connection.onIceGatheringState = (state) {
    if (state == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
  };
  if (connection.iceGatheringState == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
  await gathered.future.timeout(const Duration(seconds: 4), onTimeout: () {});
  final sdp = await localSdp(connection);
  if (sdp == null) throw const CallMediaException('connection');
  return CandidateFilter.sdp(sdp);
}

Future<void> _stopStream(MediaStream? stream) async {
  if (stream == null) return;
  for (final track in stream.getTracks()) {
    await track.stop();
  }
  await stream.dispose();
}

Future<void> _startAndroidScreenCapture() async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await const MethodChannel('nullpeer/calls').invokeMethod('startScreenCapture');
    } catch (_) {}
  }
}

Future<void> _stopAndroidScreenCapture() async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await const MethodChannel('nullpeer/calls').invokeMethod('stopScreenCapture');
    } catch (_) {}
  }
}

Future<bool> _askScreenCapture() async {
  try {
    return await Helper.requestCapturePermission();
  } on Object {
    return false;
  }
}

Future<({Map<String, dynamic> constraints, bool window})?> _screenConstraints(ScreenQuality quality, ScreenChooser? choose) async {
  if (kIsWeb || defaultTargetPlatform == TargetPlatform.android) {
    if (!kIsWeb && !await _askScreenCapture()) return null;
    await _startAndroidScreenCapture();
    return (
      window: false,
      constraints: <String, dynamic>{
        'audio': !kIsWeb,
        'video': {
          'width': {'ideal': quality.width},
          'height': {'ideal': quality.height},
          'frameRate': {'ideal': quality.frameRate},
        },
      },
    );
  }
  final sources = [
    ...await desktopCapturer.getSources(
      types: [SourceType.Screen, if (choose != null && _windowsListable) SourceType.Window],
      thumbnailSize: ThumbnailSize(320, 180),
    ),
    if (choose != null && _windowsFromSystem) SystemWindowSource(),
  ];
  final screens = sources.where((source) => source.type == SourceType.Screen).toList();
  if (sources.isEmpty) return null;
  final ScreenChoice? choice = choose == null
      ? (source: screens.firstOrNull ?? sources.first, audio: _sharesSystemAudio, windowOnly: false)
      : await choose(sources, _sharesSystemAudio);
  if (choice == null) return null;
  final source = choice.source;
  return (
    window: source.type == SourceType.Window,
    constraints: <String, dynamic>{
      'audio': !_sharesSystemAudio || !choice.audio
          ? false
          : choice.windowOnly
          ? {'window': true}
          : true,
      'video': {
        'deviceId': {'exact': source.id},
        'mandatory': {'frameRate': quality.frameRate, 'maxWidth': quality.width, 'maxHeight': quality.height},
      },
    },
  );
}

class _WebRtcLocal implements LocalMedia {
  _WebRtcLocal(this._microphone, this._renderer, this._settings, this._chooseScreen);

  final MediaStream _microphone;
  final RTCVideoRenderer _renderer;
  final MediaSettings _settings;
  final ScreenChooser? _chooseScreen;
  final Set<_WebRtcPeer> _peers = {};
  final _screenEnded = StreamController<void>.broadcast();
  MediaStream? _camera;
  MediaStream? _screen;
  bool _screenIsWindow = false;
  bool _microphoneOn = true;
  bool _screenMixed = false;
  bool _deafened = false;
  bool _closed = false;
  Timer? _screenMonitor;
  ScreenQuality _currentScreenLevel = ScreenQuality.medium;
  int _badScreenStats = 0;
  int _goodScreenStats = 0;

  void _startScreenMonitor() {
    _stopScreenMonitor();
    if (_settings.screen != ScreenQuality.auto) return;
    _currentScreenLevel = ScreenQuality.medium;
    _badScreenStats = 0;
    _goodScreenStats = 0;
    _screenMonitor = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (_screen == null) {
        _stopScreenMonitor();
        return;
      }
      String? reason;
      for (final peer in _peers) {
        try {
          final reports = await peer._connection.getStats();
          for (final report in reports) {
            if (report.type == 'outbound-rtp' && report.values['kind'] == 'video') {
              reason = report.values['qualityLimitationReason']?.toString() ?? reason;
            }
          }
        } catch (_) {}
      }
      if (isTransmissionLimited(reason)) {
        _badScreenStats++;
        _goodScreenStats = 0;
      } else {
        _goodScreenStats++;
        _badScreenStats = 0;
      }
      final next = nextAdaptiveScreenQuality(current: _currentScreenLevel, badConsecutive: _badScreenStats, goodConsecutive: _goodScreenStats);
      if (next != _currentScreenLevel) {
        _currentScreenLevel = next;
        _badScreenStats = 0;
        _goodScreenStats = 0;
        for (final peer in _peers) {
          await _applyScreenBitrate(peer._connection, next.bitrate);
        }
      }
    });
  }

  void _stopScreenMonitor() {
    _screenMonitor?.cancel();
    _screenMonitor = null;
  }

  MediaStreamTrack? get _videoTrack => (_screen ?? _camera)?.getVideoTracks().firstOrNull;

  MediaStreamTrack? get _streamAudioTrack => _screen?.getAudioTracks().firstOrNull;

  bool get deafened => _deafened;

  @override
  Stream<void> get screenEnded => _screenEnded.stream;

  @override
  Future<PeerMedia> connect(IceConfig ice) async {
    final connection = await _connection(ice);
    final renderer = RTCVideoRenderer();
    await renderer.initialize();
    final peer = _WebRtcPeer(this, connection, renderer);
    for (final track in _microphone.getAudioTracks()) {
      await connection.addTrack(track, _microphone);
    }
    final transceiver = await connection.addTransceiver(
      kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv, streams: [_microphone]),
    );
    peer._videoTransceiver = transceiver;
    peer._videoSender = transceiver.sender;
    await transceiver.sender.replaceTrack(_videoTrack);
    final streamAudio = await _addStreamAudio(connection, _microphone);
    peer._streamAudio = streamAudio;
    await streamAudio.sender.replaceTrack(_streamAudioTrack);
    peer._listen();
    _peers.add(peer);
    return peer;
  }

  Future<void> _refresh() async {
    _renderer.srcObject = _screen ?? _camera;
    for (final peer in _peers.toList()) {
      await peer._videoSender?.replaceTrack(_videoTrack);
      await peer._streamAudio?.sender.replaceTrack(_streamAudioTrack);
      await _limitBitrates(peer._connection, _settings, screen: _screen != null);
    }
  }

  @override
  Future<void> setMicrophone(bool enabled) async {
    _microphoneOn = enabled;
    await _applyMicrophone();
  }

  Future<void> _applyMicrophone() async {
    for (final track in _microphone.getAudioTracks()) {
      track.enabled = _microphoneOn || _screenMixed;
    }
    if (_screenMixed) await _screenAudioState(microphoneMuted: !_microphoneOn);
  }

  Future<void> _unmix() async {
    if (!_screenMixed) return;
    _screenMixed = false;
    await _applyMicrophone();
  }

  @override
  Future<bool> setCamera(bool enabled) async {
    if (!enabled) {
      final camera = _camera;
      _camera = null;
      await _refresh();
      await _stopStream(camera);
      return true;
    }
    if (_camera != null) return true;
    try {
      _camera = await navigator.mediaDevices.getUserMedia({'audio': false, 'video': _settings.cameraConstraints(mobile: _mobile)});
    } on Object {
      return false;
    }
    await _refresh();
    return true;
  }

  @override
  Future<bool> setScreen(bool enabled) async {
    if (!enabled) {
      _stopScreenMonitor();
      final screen = _screen;
      _screen = null;
      await _refresh();
      await _stopStream(screen);
      await _stopAndroidScreenCapture();
      await _unmix();
      return true;
    }
    if (_screen != null) return true;
    try {
      final chosen = await _screenConstraints(_settings.screen, _chooseScreen);
      if (chosen == null) return false;
      _screenIsWindow = chosen.window;
      _screen = await navigator.mediaDevices.getDisplayMedia(chosen.constraints);
    } on Object {
      await _stopAndroidScreenCapture();
      return false;
    }
    final track = _screen!.getVideoTracks().firstOrNull;
    if (track == null) {
      await setScreen(false);
      return false;
    }
    _screenMixed = await _screenAudioState(microphoneMuted: !_microphoneOn);
    await _applyMicrophone();
    track.onEnded = () {
      _stopAndroidScreenCapture();
      _stopScreenMonitor();
      unawaited(_unmix());
      if (!_screenEnded.isClosed) _screenEnded.add(null);
    };
    await _refresh();
    _startScreenMonitor();
    return true;
  }

  @override
  void setDeafened(bool deafened) {
    _deafened = deafened;
    for (final peer in _peers) {
      peer._applyDeafened();
    }
  }

  @override
  Widget view() => switch (_screen?.getVideoTracks().firstOrNull) {
    final track? when !_screenIsWindow => ScreenSelfView(key: ValueKey(track.id), track: track),
    _ => RTCVideoView(_renderer, mirror: _screen == null, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
  };

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _stopScreenMonitor();
    for (final peer in _peers.toList()) {
      await peer.close();
    }
    await _screenEnded.close();
    final camera = _camera;
    final screen = _screen;
    _camera = null;
    _screen = null;
    _renderer.srcObject = null;
    await Future.wait([_stopStream(camera), _stopStream(screen), _stopStream(_microphone)]);
    await _stopAndroidScreenCapture();
    await _renderer.dispose();
  }
}

class _WebRtcPeer implements PeerMedia {
  _WebRtcPeer(this._local, this._connection, this._renderer);

  final _WebRtcLocal _local;
  final RTCPeerConnection _connection;
  final RTCVideoRenderer _renderer;
  final _states = StreamController<CallLinkState>.broadcast();
  RTCRtpTransceiver? _videoTransceiver;
  RTCRtpSender? _videoSender;
  RTCRtpTransceiver? _streamAudio;
  final _remote = RemoteStream();
  Timer? _grace;
  bool _closed = false;
  double _voiceVolume = 1.0;
  double _streamVolume = 1.0;

  @override
  Stream<CallLinkState> get states => _states.stream;

  void _emit(CallLinkState state) {
    if (!_states.isClosed && !_closed) _states.add(state);
  }

  void _listen() {
    _connection.onTrack = (event) async {
      final stream = await _remote.add(event);
      _renderer.srcObject = stream;
      _applyDeafened();
      if (_local._settings.speaker.isNotEmpty) {
        try {
          unawaited(Helper.selectAudioOutput(_local._settings.speaker));
        } catch (_) {}
      }
      unawaited(_volumes());
    };
    _connection.onConnectionState = (state) {
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _grace?.cancel();
          _emit(CallLinkState.connected);
          unawaited(_limitBitrates(_connection, _local._settings, screen: _local._screen != null));
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          _grace?.cancel();
          _grace = Timer(const Duration(seconds: 15), () => _emit(CallLinkState.failed));
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          _emit(CallLinkState.failed);
        default:
          break;
      }
    };
  }

  void _applyDeafened() {
    for (final track in _remote.audioTracks) {
      track.enabled = !_local.deafened;
    }
  }

  @override
  Future<String> offer() async {
    await _connection.setLocalDescription(await _connection.createOffer());
    return _gathered(_connection);
  }

  @override
  Future<String> answer(String offer) async {
    await _connection.setRemoteDescription(RTCSessionDescription(offer, 'offer'));
    final own = _videoTransceiver;
    final adopted = own == null ? null : await adoptOfferedVideo(_connection, own);
    if (adopted != null) {
      _videoTransceiver = adopted;
      _videoSender = adopted.sender;
    }
    final ownAudio = _streamAudio;
    final adoptedAudio = ownAudio == null
        ? null
        : await adoptOfferedStreamAudio(_connection, ownAudio, <String?>{for (final track in _local._microphone.getAudioTracks()) track.id});
    if (adoptedAudio != null) _streamAudio = adoptedAudio;
    await _connection.setLocalDescription(await _connection.createAnswer());
    unawaited(_volumes());
    return _gathered(_connection);
  }

  @override
  Future<void> complete(String answer) async {
    await _connection.setRemoteDescription(RTCSessionDescription(answer, 'answer'));
    unawaited(_volumes());
  }

  Future<void> _volumes() => _applyVolumes(_connection, _local._microphone, voice: _voiceVolume, stream: _streamVolume);

  @override
  Future<void> setVolume(double volume) async {
    _voiceVolume = volume.clamp(0.0, 2.0);
    await _volumes();
  }

  @override
  Future<void> setStreamVolume(double volume) async {
    _streamVolume = volume.clamp(0.0, 2.0);
    await _volumes();
  }

  @override
  Future<AudioLevels> audioLevels() async {
    if (_closed) return (incoming: 0.0, outgoing: 0.0);
    final List<StatsReport> reports;
    try {
      reports = await _connection.getStats();
    } on Exception {
      return (incoming: 0.0, outgoing: 0.0);
    }
    var incoming = 0.0;
    var outgoing = 0.0;
    for (final report in reports) {
      final level = report.values['audioLevel'];
      if (level is! num) continue;
      final remote = report.type == 'inbound-rtp' || (report.type == 'track' && '${report.values['remoteSource']}' == 'true');
      final local = report.type == 'media-source' || (report.type == 'track' && '${report.values['remoteSource']}' != 'true');
      if (remote && level > incoming) incoming = level.toDouble();
      if (local && !remote && level > outgoing) outgoing = level.toDouble();
    }
    return (incoming: incoming, outgoing: outgoing);
  }

  @override
  Widget view({required bool contain}) =>
      RTCVideoView(_renderer, objectFit: contain ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover);

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _local._peers.remove(this);
    _grace?.cancel();
    await _states.close();
    _renderer.srcObject = null;
    for (final sender in await _connection.getSenders()) {
      await sender.replaceTrack(null);
    }
    await releasePeerConnection(_connection);
    await _renderer.dispose();
    await _remote.dispose();
  }
}
