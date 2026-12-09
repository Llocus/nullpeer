import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/crypto/master_key.dart';
import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../auth/providers/auth_providers.dart';
import '../services/key_verification_service.dart';

class SafetyNumberDialog extends StatefulWidget {
  final String mySignPubB64;
  final String peerId;
  final String peerName;
  final String? peerKeyB64;
  final VoidCallback? onVerified;

  const SafetyNumberDialog({super.key, required this.mySignPubB64, required this.peerId, required this.peerName, this.peerKeyB64, this.onVerified});

  static Future<void> show(
    BuildContext context, {
    required String mySignPubB64,
    required String peerId,
    required String peerName,
    String? peerKeyB64,
    VoidCallback? onVerified,
  }) => showDialog<void>(
    context: context,
    builder: (_) => SafetyNumberDialog(mySignPubB64: mySignPubB64, peerId: peerId, peerName: peerName, peerKeyB64: peerKeyB64, onVerified: onVerified),
  );

  static Future<void> showForPeer(
    BuildContext context,
    WidgetRef ref, {
    required String peerId,
    required String peerName,
    String? peerKey,
    VoidCallback? onVerified,
  }) async {
    final session = ref.read(authControllerProvider).session;
    if (session == null) return;
    final mySignPub = await MasterKey.fromBase64(session.masterPrivateKey).publicKey();
    String? resolvedKey = peerKey;
    if (resolvedKey == null || resolvedKey.isEmpty) {
      resolvedKey = await KeyVerificationService.pins.read(peerId);
    }
    if ((resolvedKey == null || resolvedKey.isEmpty) && context.mounted) {
      try {
        final res = await ref.read(apiClientProvider).getJson('/api/auth/keys/$peerId');
        resolvedKey = res['master_public_key'] as String?;
      } catch (_) {}
    }
    if (!context.mounted) return;
    await show(context, mySignPubB64: mySignPub, peerId: peerId, peerName: peerName, peerKeyB64: resolvedKey, onVerified: onVerified);
  }

  @override
  State<SafetyNumberDialog> createState() => _SafetyNumberDialogState();
}

class _SafetyNumberDialogState extends State<SafetyNumberDialog> {
  String? _safetyNumber;
  bool _isVerified = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final number = await KeyVerificationService.safetyNumber(widget.mySignPubB64, widget.peerId, contactKey: widget.peerKeyB64);
    final verified = await KeyVerificationService.isVerified(widget.mySignPubB64, widget.peerId);
    if (!mounted) return;
    setState(() {
      _safetyNumber = number;
      _isVerified = verified;
      _loading = false;
    });
  }

  Future<void> _toggleVerified() async {
    if (_isVerified) {
      await KeyVerificationService.unmarkVerified(widget.peerId);
      if (mounted) setState(() => _isVerified = false);
    } else {
      final success = await KeyVerificationService.markAsVerified(widget.mySignPubB64, widget.peerId, contactKey: widget.peerKeyB64);
      if (mounted && success) {
        setState(() => _isVerified = true);
        widget.onVerified?.call();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.dialogBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Colors.white12, width: 0.8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(_isVerified ? Icons.verified_user : Icons.security_rounded, color: _isVerified ? Colors.greenAccent : AppColors.neonCyan, size: 22),
                const SizedBox(width: 10),
                Text(
                  tx(en: 'Safety Number', pt: 'Código de Segurança', es: 'Número de Seguridad'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Colors.white),
                ),
                const Spacer(),
                IconButton(
                  tooltip: tx(en: 'Close', pt: 'Fechar', es: 'Cerrar'),
                  icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              tx(
                en: 'Verify that messages and calls with ${widget.peerName} are end-to-end encrypted.',
                pt: 'Verifique se as mensagens e chamadas com ${widget.peerName} são cifradas de ponta a ponta.',
                es: 'Verifica que los mensajes y llamadas con ${widget.peerName} están cifrados de extremo a extremo.',
              ),
              style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(color: AppColors.neonCyan, strokeWidth: 2.5),
              )
            else if (_safetyNumber == null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  tx(
                    en: 'No verified keys available for this contact yet.',
                    pt: 'Nenhuma chave verificada disponível para este contato ainda.',
                    es: 'Aún no hay claves verificadas disponibles para este contacto.',
                  ),
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
                  textAlign: TextAlign.center,
                ),
              )
            else ...[
              CustomPaint(size: const Size(120, 120), painter: _SecurityMatrixPainter(_safetyNumber!)),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white12),
                ),
                child: SelectableText(
                  _safetyNumber!,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 1.5, color: Colors.white),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: _safetyNumber!));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(tx(en: 'Safety number copied', pt: 'Código copiado', es: 'Número copiado')),
                          backgroundColor: AppColors.surface,
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16, color: AppColors.neonCyan),
                    label: Text(
                      tx(en: 'Copy', pt: 'Copiar', es: 'Copiar'),
                      style: const TextStyle(color: AppColors.neonCyan, fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    key: const ValueKey('safety_verify_button'),
                    onPressed: _toggleVerified,
                    icon: Icon(_isVerified ? Icons.check_circle : Icons.check, size: 16),
                    label: Text(
                      _isVerified
                          ? tx(en: 'Marked as verified', pt: 'Marcado como verificado', es: 'Marcado como verificado')
                          : tx(en: 'Mark as verified', pt: 'Marcar como verificado', es: 'Marcar como verificado'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SecurityMatrixPainter extends CustomPainter {
  final String safetyNumber;

  _SecurityMatrixPainter(this.safetyNumber);

  @override
  void paint(Canvas canvas, Size size) {
    const grid = 8;
    final cellSize = size.width / grid;
    final cleanDigits = safetyNumber.replaceAll(' ', '');
    final activePaint = Paint()..color = AppColors.neonCyan;
    final inactivePaint = Paint()..color = const Color(0xFF14242A);
    final bgPaint = Paint()..color = AppColors.surface;

    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)), bgPaint);

    var charIdx = 0;
    for (var row = 0; row < grid; row++) {
      for (var col = 0; col < grid ~/ 2; col++) {
        final val = charIdx < cleanDigits.length ? cleanDigits.codeUnitAt(charIdx) : row * 7 + col;
        charIdx++;
        final on = (val % 2) == 1;
        final paint = on ? activePaint : inactivePaint;

        final leftRect = Rect.fromLTWH(col * cellSize + 2, row * cellSize + 2, cellSize - 4, cellSize - 4);
        canvas.drawRRect(RRect.fromRectAndRadius(leftRect, const Radius.circular(3)), paint);

        final mirrorCol = grid - 1 - col;
        final rightRect = Rect.fromLTWH(mirrorCol * cellSize + 2, row * cellSize + 2, cellSize - 4, cellSize - 4);
        canvas.drawRRect(RRect.fromRectAndRadius(rightRect, const Radius.circular(3)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SecurityMatrixPainter oldDelegate) => oldDelegate.safetyNumber != safetyNumber;
}
