import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import 'link_safety.dart';

Future<void> confirmAndOpenLink(BuildContext context, Uri uri, {Future<bool> Function(Uri)? open}) async {
  final suspicious = suspiciousAddress(uri);
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey('link_confirmar'),
      backgroundColor: AppColors.dialogBackground,
      title: Text(tx(en: 'Open this link?', pt: 'Abrir este link?', es: '¿Abrir este enlace?')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            domainToShow(uri),
            key: const ValueKey('link_dominio'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          SelectableText(
            uri.toString(),
            key: const ValueKey('link_endereco'),
            style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
          ),
          if (uri.scheme == 'http')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tx(
                  en: 'This address is not secure (http): what you type there can be read by others.',
                  pt: 'Este endereço não é protegido (http): o que você digitar nele pode ser lido por terceiros.',
                  es: 'Esta dirección no es segura (http): lo que escribas puede ser leído por terceros.',
                ),
                key: const ValueKey('link_aviso_http'),
                style: const TextStyle(fontSize: 12.5, color: Colors.orangeAccent),
              ),
            ),
          if (suspicious)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tx(
                  en: 'Careful: the site name uses special letters and may imitate another known site.',
                  pt: 'Cuidado: o nome do site usa letras especiais e pode imitar outro site conhecido.',
                  es: 'Cuidado: el nombre del sitio usa letras especiales y puede imitar a otro sitio conocido.',
                ),
                key: const ValueKey('link_aviso_suspeito'),
                style: const TextStyle(fontSize: 12.5, color: Colors.redAccent, fontWeight: FontWeight.w600),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            tx(
              en: 'Whoever sent the link may not be who they seem. Only open it if you trust it.',
              pt: 'Quem mandou o link pode não ser quem parece. Só abra se você confia nele.',
              es: 'Quien envió el enlace puede no ser quien parece. Ábrelo solo si confías.',
            ),
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('link_cancelar'),
          onPressed: () => Navigator.pop(ctx, 'cancel'),
          child: Text(tx(en: 'Cancel', pt: 'Cancelar', es: 'Cancelar')),
        ),
        TextButton(
          key: const ValueKey('link_copiar'),
          onPressed: () => Navigator.pop(ctx, 'copy'),
          child: Text(tx(en: 'Copy', pt: 'Copiar', es: 'Copiar')),
        ),
        FilledButton(
          key: const ValueKey('link_abrir'),
          onPressed: () => Navigator.pop(ctx, 'open'),
          child: Text(tx(en: 'Open', pt: 'Abrir', es: 'Abrir')),
        ),
      ],
    ),
  );
  if (choice == 'copy') {
    await Clipboard.setData(ClipboardData(text: uri.toString()));
  } else if (choice == 'open') {
    try {
      await (open ?? (u) => launchUrl(u, mode: LaunchMode.externalApplication))(uri);
    } catch (_) {}
  }
}
