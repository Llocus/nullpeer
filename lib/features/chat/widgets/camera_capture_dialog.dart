import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';

class CameraCaptureResult {
  final File? file;
  final Uint8List? bytes;
  final String fileName;

  CameraCaptureResult({this.file, this.bytes, required this.fileName});
}

abstract class CameraSession {
  Future<void> open();
  Widget preview();
  Future<Uint8List?> photo();
  bool get canRecordVideo;
  bool get canFlip;
  Future<void> flip();
  Future<void> startRecording(String path);
  Future<File?> stopRecording();
  Future<void> close();
}

class WebRtcCameraSession implements CameraSession {
  final RTCVideoRenderer _renderer = RTCVideoRenderer();
  MediaStream? _stream;
  bool _front = true;
  MediaRecorder? _recorder;
  String? _recordingPath;

  @override
  Future<void> open() async {
    await _renderer.initialize();
    await _openStream();
  }

  Future<void> _openStream() async {
    if (kDebugMode) debugPrint('[Camera] opening stream...');
    _stream = await navigator.mediaDevices.getUserMedia({
      'audio': false,
      'video': {
        'facingMode': _front ? 'user' : 'environment',
        'width': {'ideal': 1280},
        'height': {'ideal': 720},
      },
    });
    _renderer.srcObject = _stream;
    if (kDebugMode) {
      debugPrint('[Camera] stream opened (${_stream?.getVideoTracks().length} video track)');
    }
  }

  Future<void> _closeStream() async {
    for (final t in _stream?.getTracks() ?? <MediaStreamTrack>[]) {
      await t.stop();
    }
    await _stream?.dispose();
    _stream = null;
  }

  @override
  Widget preview() => RTCVideoView(_renderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover, mirror: _front);

  @override
  Future<Uint8List?> photo() async {
    final tracks = _stream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return null;
    return (await tracks.first.captureFrame()).asUint8List();
  }

  @override
  bool get canRecordVideo => !kIsWeb && (Platform.isAndroid || Platform.isIOS);
  @override
  bool get canFlip => true;

  @override
  Future<void> flip() async {
    _front = !_front;
    await _closeStream();
    await _openStream();
  }

  @override
  Future<void> startRecording(String path) async {
    final tracks = _stream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) {
      throw Exception(tx(en: 'Camera unavailable.', pt: 'Câmera indisponível.', es: 'Cámara no disponible.'));
    }
    _recorder = MediaRecorder();
    _recordingPath = path;
    await _recorder!.start(path, videoTrack: tracks.first, audioChannel: RecorderAudioChannel.INPUT);
  }

  @override
  Future<File?> stopRecording() async {
    final path = _recordingPath;
    _recordingPath = null;
    await _recorder?.stop();
    _recorder = null;
    if (path == null) return null;
    final f = File(path);
    return (await f.exists() && await f.length() > 0) ? f : null;
  }

  @override
  Future<void> close() async {
    if (_recorder != null) await stopRecording();
    await _closeStream();
    await _renderer.dispose();
  }
}

final cameraSessionFactoryProvider = Provider<CameraSession Function()>((ref) => WebRtcCameraSession.new);

class CameraCaptureDialog extends ConsumerStatefulWidget {
  const CameraCaptureDialog({super.key});

  static Future<CameraCaptureResult?> show(BuildContext context) {
    return Navigator.of(context).push<CameraCaptureResult>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const CameraCaptureDialog()));
  }

  @override
  ConsumerState<CameraCaptureDialog> createState() => _CameraCaptureDialogState();
}

class _CameraCaptureDialogState extends ConsumerState<CameraCaptureDialog> {
  CameraSession? _camera;
  String? _error;
  bool _videoMode = false;
  bool _recording = false;
  bool _busy = false;
  Uint8List? _capturedPhoto;
  File? _recordedVideo;
  final Stopwatch _stopwatch = Stopwatch();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final camera = ref.read(cameraSessionFactoryProvider)();
      await camera.open();
      if (!mounted) {
        await camera.close();
        return;
      }
      setState(() => _camera = camera);
    } catch (e) {
      debugPrint('Error opening camera: $e');
      if (mounted) {
        setState(
          () => _error = tx(
            en: 'Camera not found or permission not granted.',
            pt: 'Câmera não encontrada ou permissão não concedida.',
            es: 'Cámara no encontrada o permiso no concedido.',
          ),
        );
      }
    }
  }

  Future<String> _newPath(String ext) async {
    final dir = await getTemporaryDirectory();
    return '${dir.path}/camera_${DateTime.now().millisecondsSinceEpoch}.$ext';
  }

  Future<void> _capture() async {
    final camera = _camera;
    if (camera == null || _busy) return;
    setState(() => _busy = true);
    try {
      if (!_videoMode) {
        final bytes = await camera.photo();
        if (bytes != null && mounted) setState(() => _capturedPhoto = bytes);
      } else if (!_recording) {
        await camera.startRecording(await _newPath('mp4'));
        _stopwatch
          ..reset()
          ..start();
        _tick = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
        if (mounted) setState(() => _recording = true);
      } else {
        _tick?.cancel();
        _stopwatch.stop();
        final video = await camera.stopRecording();
        if (mounted) {
          setState(() {
            _recording = false;
            _recordedVideo = video;
            if (video == null) {
              _error = tx(en: 'Could not record the video.', pt: 'Não foi possível gravar o vídeo.', es: 'No se pudo grabar el video.');
            }
          });
        }
      }
    } catch (e) {
      debugPrint('Camera error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tx(en: 'Camera error: $e', pt: 'Falha na câmera: $e', es: 'Error de la cámara: $e')),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _use() async {
    if (_recordedVideo != null) {
      Navigator.of(context).pop(CameraCaptureResult(file: _recordedVideo, fileName: 'video_${DateTime.now().millisecondsSinceEpoch}.mp4'));
      return;
    }
    final bytes = _capturedPhoto;
    if (bytes == null) return;
    final name = 'camera_${DateTime.now().millisecondsSinceEpoch}.jpg';
    File? file;
    if (!kIsWeb) {
      try {
        file = File(await _newPath('jpg'));
        await file.writeAsBytes(bytes);
      } catch (_) {}
    }
    if (mounted) {
      Navigator.of(context).pop(CameraCaptureResult(file: file, bytes: bytes, fileName: name));
    }
  }

  void _redo() => setState(() {
    _capturedPhoto = null;
    _recordedVideo = null;
    _error = null;
  });

  @override
  void dispose() {
    _tick?.cancel();
    _camera?.close();
    super.dispose();
  }

  String get _time {
    final s = _stopwatch.elapsed.inSeconds;
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Widget _mode(String label, bool video) {
    final active = _videoMode == video;
    return GestureDetector(
      key: ValueKey(video ? 'camera_modo_video' : 'camera_modo_foto'),
      onTap: _recording ? null : () => setState(() => _videoMode = video),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Text(
          label,
          style: TextStyle(color: active ? const Color(0xFFFFD54F) : Colors.white70, fontWeight: active ? FontWeight.bold : FontWeight.normal, fontSize: 15),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final hasResult = _capturedPhoto != null || _recordedVideo != null;

    Widget content;
    if (_error != null && camera == null) {
      content = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
        ),
      );
    } else if (_capturedPhoto != null) {
      content = Image.memory(_capturedPhoto!, fit: BoxFit.contain, width: double.infinity, height: double.infinity);
    } else if (_recordedVideo != null) {
      content = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_rounded, color: Colors.white70, size: 64),
            const SizedBox(height: 8),
            Text(
              tx(en: 'Video recorded ($_time)', pt: 'Vídeo gravado ($_time)', es: 'Video grabado ($_time)'),
              style: const TextStyle(color: Colors.white),
            ),
          ],
        ),
      );
    } else if (camera == null) {
      content = const Center(child: CircularProgressIndicator());
    } else {
      content = camera.preview();
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: content),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Row(
                children: [
                  IconButton(
                    tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                    key: const ValueKey('camera_fechar'),
                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                    onPressed: () => Navigator.of(context).pop(null),
                  ),
                  const Spacer(),
                  if (_recording)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(12)),
                      child: Text(
                        '● $_time',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ),
                  const Spacer(),
                  if (camera != null && camera.canFlip && !hasResult && !_recording)
                    IconButton(
                      key: const ValueKey('camera_flip'),
                      tooltip: tx(en: 'Switch camera', pt: 'Trocar de câmera', es: 'Cambiar de cámara'),
                      icon: const Icon(Icons.flip_camera_ios_rounded, color: Colors.white, size: 28),
                      onPressed: () async {
                        await camera.flip();
                        if (mounted) setState(() {});
                      },
                    )
                  else
                    const SizedBox(width: 48),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16, top: 8),
                child: hasResult
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          OutlinedButton.icon(
                            key: const ValueKey('camera_refazer'),
                            onPressed: _redo,
                            icon: const Icon(Icons.refresh_rounded),
                            label: Text(tx(en: 'Redo', pt: 'Refazer', es: 'Repetir')),
                            style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                          ),
                          ElevatedButton.icon(
                            key: const ValueKey('camera_use'),
                            onPressed: _use,
                            icon: const Icon(Icons.check_rounded),
                            label: Text(tx(en: 'Use', pt: 'Usar', es: 'Usar')),
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFF2A6D), foregroundColor: Colors.white),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (camera != null && camera.canRecordVideo)
                            Row(mainAxisAlignment: MainAxisAlignment.center, children: [_mode('PHOTO', false), _mode('VIDEO', true)]),
                          const SizedBox(height: 8),
                          GestureDetector(
                            key: const ValueKey('camera_disparar'),
                            onTap: camera == null ? null : _capture,
                            child: Container(
                              width: 74,
                              height: 74,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 4),
                              ),
                              alignment: Alignment.center,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                width: _recording ? 28 : 58,
                                height: _recording ? 28 : 58,
                                decoration: BoxDecoration(
                                  color: _videoMode ? Colors.redAccent : Colors.white,
                                  borderRadius: BorderRadius.circular(_recording ? 6 : 29),
                                ),
                                child: _busy && !_recording
                                    ? const Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator(strokeWidth: 2))
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
