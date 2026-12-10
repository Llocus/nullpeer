import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/config/app_config.dart';
import '../../core/platform/network_cost.dart';
import '../auth/providers/auth_providers.dart';
import 'update_models.dart';
import 'update_platform.dart';
import 'update_service.dart';

enum UpdatePhase { idle, checking, upToDate, available, downloading, ready, installed, failed }

class UpdateState {
  const UpdateState({
    this.phase = UpdatePhase.idle,
    this.installed,
    this.offer,
    this.progress = 0,
    this.error,
    this.waitingForWifi = false,
    this.mode = InstallMode.immediate,
  });

  final UpdatePhase phase;
  final InstalledVersion? installed;
  final UpdateOffer? offer;
  final double progress;
  final String? error;
  final bool waitingForWifi;
  final InstallMode mode;

  UpdateState copyWith({
    UpdatePhase? phase,
    InstalledVersion? installed,
    UpdateOffer? offer,
    double? progress,
    String? error,
    bool? waitingForWifi,
    InstallMode? mode,
  }) => UpdateState(
    phase: phase ?? this.phase,
    installed: installed ?? this.installed,
    offer: offer ?? this.offer,
    progress: progress ?? this.progress,
    error: error,
    waitingForWifi: waitingForWifi ?? this.waitingForWifi,
    mode: mode ?? this.mode,
  );
}

final updatePlatformProvider = Provider<UpdatePlatform>((ref) => createUpdatePlatform());

final updateServiceProvider = Provider<UpdateService>(
  (ref) => UpdateService(api: ref.watch(apiClientProvider), publicKey: appConfig.releasePublicKey, platform: ref.watch(updatePlatformProvider)),
);

class UpdateController extends Notifier<UpdateState> {
  static const checkInterval = Duration(hours: 1);
  static const resumeInterval = Duration(minutes: 10);
  static const healthyAfter = Duration(seconds: 20);
  Timer? _timer;
  Timer? _healthy;
  AppLifecycleListener? _lifecycle;
  DateTime? _lastCheck;
  bool _foreground = true;

  UpdateService get _service => ref.read(updateServiceProvider);

  UpdatePlatform get _platform => ref.read(updatePlatformProvider);

  @override
  UpdateState build() {
    ref.onDispose(() {
      _timer?.cancel();
      _healthy?.cancel();
      _lifecycle?.dispose();
    });
    Future.microtask(start);
    return const UpdateState();
  }

  bool _applying = false;
  bool _triedIdle = false;

  void start() {
    if (_timer != null) return;
    _healthy = Timer(healthyAfter, () => _platform.markHealthy());
    _timer = Timer.periodic(checkInterval, (_) => check());
    _lifecycle = AppLifecycleListener(onStateChange: lifecycleChanged);
    check();
  }

  void lifecycleChanged(AppLifecycleState lifecycle) {
    final foreground = lifecycle == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (foreground) {
      if (_triedIdle && state.phase == UpdatePhase.ready && state.mode == InstallMode.whenIdle) {
        state = state.copyWith(mode: InstallMode.confirm);
      }
      resumed();
    } else {
      unawaited(_installIfIdle());
    }
  }

  void resumed() {
    if (state.phase == UpdatePhase.available && state.waitingForWifi) {
      unawaited(apply(automatic: true));
      return;
    }
    final last = _lastCheck;
    if (last == null || DateTime.now().difference(last) >= resumeInterval) unawaited(check());
  }

  Future<void> _installIfIdle() async {
    if (_foreground || state.phase != UpdatePhase.ready || state.mode != InstallMode.whenIdle) return;
    _triedIdle = true;
    await confirmInstall();
  }

  Future<void> check() async {
    if (const {UpdatePhase.checking, UpdatePhase.downloading, UpdatePhase.ready, UpdatePhase.installed}.contains(state.phase)) return;
    if (state.phase == UpdatePhase.available && state.waitingForWifi && state.offer != null) {
      _lastCheck = DateTime.now();
      await apply(automatic: true);
      return;
    }
    _lastCheck = DateTime.now();
    state = state.copyWith(phase: UpdatePhase.checking);
    try {
      final installed = await ref.read(updatePlatformProvider).installed();
      final offer = await _service.check(installed);
      if (offer == null || (offer.isPatch && await ref.read(updatePlatformProvider).isRejected(offer.release))) {
        state = UpdateState(phase: UpdatePhase.upToDate, installed: installed);
        return;
      }
      state = UpdateState(phase: UpdatePhase.available, installed: installed, offer: offer);
      if (_platform.canDownload) await apply(automatic: true);
    } on UpdateException catch (error) {
      state = state.copyWith(phase: UpdatePhase.failed, error: error.code);
    } on ApiException catch (error) {
      state = state.copyWith(phase: UpdatePhase.failed, error: error.errorCode);
    }
  }

  Future<void> apply({bool automatic = false}) async {
    final offer = state.offer;
    if (offer == null || _applying || state.phase == UpdatePhase.downloading) return;
    _applying = true;
    try {
      await _apply(offer, automatic);
    } finally {
      _applying = false;
    }
  }

  Future<void> _apply(UpdateOffer offer, bool automatic) async {
    if (automatic && await NetworkCost.metered() && await _platform.stored(offer) < offer.release.size) {
      state = state.copyWith(phase: UpdatePhase.available, waitingForWifi: true);
      return;
    }
    state = state.copyWith(phase: UpdatePhase.downloading, progress: 0, waitingForWifi: false);
    try {
      await _service.install(offer, (received, total) {
        if (total > 0) state = state.copyWith(phase: UpdatePhase.downloading, progress: received / total);
      });
      final mode = await _platform.installMode(offer);
      state = state.copyWith(phase: mode == InstallMode.immediate ? UpdatePhase.installed : UpdatePhase.ready, progress: 1, mode: mode);
      await _installIfIdle();
    } on UpdateException catch (error) {
      state = state.copyWith(phase: UpdatePhase.failed, error: error.code);
    } on ApiException catch (error) {
      state = state.copyWith(phase: UpdatePhase.failed, error: error.errorCode);
    } on Exception {
      state = state.copyWith(phase: UpdatePhase.failed, error: 'ERR_UPDATE_DOWNLOAD');
    }
  }

  Future<void> confirmInstall() async {
    if (state.phase != UpdatePhase.ready) return;
    try {
      await _platform.finishInstall();
      state = state.copyWith(phase: UpdatePhase.ready);
    } on UpdateException catch (error) {
      state = state.copyWith(phase: UpdatePhase.ready, error: error.code);
    } on PlatformException {
      state = state.copyWith(phase: UpdatePhase.ready, error: 'ERR_UPDATE_INSTALL');
    }
  }

  Future<void> restart({bool hidden = false}) => ref.read(updatePlatformProvider).restart(hidden: hidden);
}

final updateControllerProvider = NotifierProvider<UpdateController, UpdateState>(UpdateController.new);
