import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/translations.dart';
import '../../../core/theme.dart';
import '../../home/widgets/account_menus.dart';
import '../../home/widgets/start_chat_sheet.dart';
import 'sudoku_solo.dart';
import 'word_solo.dart';

enum AppCategory { games, media, peer, security }

String appCategoryName(AppCategory? category) => switch (category) {
  null => tx(en: 'All', pt: 'Todos', es: 'Todos'),
  AppCategory.games => tx(en: 'Games', pt: 'Jogos', es: 'Juegos'),
  AppCategory.media => tx(en: 'Media', pt: 'Mídia', es: 'Medios'),
  AppCategory.peer => 'P2P',
  AppCategory.security => tx(en: 'Security', pt: 'Segurança', es: 'Seguridad'),
};

class _App {
  const _App({
    required this.id,
    required this.title,
    required this.category,
    required this.icon,
    required this.color,
    required this.description,
    required this.action,
    this.badge,
    this.onOpen,
  });

  final String id;
  final String title;
  final AppCategory category;
  final IconData icon;
  final Color color;
  final String description;
  final String action;
  final String? badge;
  final VoidCallback? onOpen;
}

class AppsDashboard extends ConsumerStatefulWidget {
  const AppsDashboard({super.key, required this.onOpenChat, required this.onOpenServers});

  final ValueChanged<String> onOpenChat;
  final VoidCallback onOpenServers;

  @override
  ConsumerState<AppsDashboard> createState() => _AppsDashboardState();
}

class _AppsDashboardState extends ConsumerState<AppsDashboard> {
  final _search = TextEditingController();
  AppCategory? _category;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _pickFriend(String hint) async {
    final messenger = ScaffoldMessenger.of(context);
    await showStartChatSheet(
      context,
      onOpen: (id) {
        widget.onOpenChat(id);
        messenger.showSnackBar(SnackBar(content: Text(hint)));
      },
    );
  }

  Future<void> _identity() {
    final own = ref.read(ownIdentityProvider);
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 0.4),
          ),
          const SizedBox(height: 2),
          SelectableText(value, style: const TextStyle(color: Colors.white, fontSize: 13)),
        ],
      ),
    );
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const ValueKey('apps_identity_dialog'),
        backgroundColor: AppColors.surfaceElevated,
        title: Row(
          children: [
            const Icon(Icons.security, color: AppColors.neonGreen, size: 22),
            const SizedBox(width: 8),
            Text(tx(en: 'Cryptographic identity', pt: 'Identidade criptográfica', es: 'Identidad criptográfica')),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tx(
                  en: 'Your session uses end-to-end encryption:',
                  pt: 'Sua sessão usa criptografia de ponta a ponta:',
                  es: 'Tu sesión usa cifrado de extremo a extremo:',
                ),
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 12),
              row(tx(en: 'MESSAGES AND FILES', pt: 'MENSAGENS E ARQUIVOS', es: 'MENSAJES Y ARCHIVOS'), 'X25519 + HKDF-SHA256 + AES-256-GCM'),
              row(tx(en: 'SIGNATURES', pt: 'ASSINATURAS', es: 'FIRMAS'), 'Ed25519'),
              row(tx(en: 'CALLS', pt: 'CHAMADAS', es: 'LLAMADAS'), 'WebRTC DTLS / SRTP'),
              row(tx(en: 'CONNECTED USER', pt: 'USUÁRIO CONECTADO', es: 'USUARIO CONECTADO'), own.handle.isEmpty ? own.name : own.handle),
              Text(
                tx(
                  en: 'Compare the safety number in a friend\'s profile to be sure nobody is in the middle.',
                  pt: 'Compare o código de segurança no perfil de um amigo para ter certeza de que ninguém está no meio.',
                  es: 'Compara el número de seguridad en el perfil de un amigo para asegurarte de que nadie está en medio.',
                ),
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tx(en: 'Close', pt: 'Fechar', es: 'Cerrar')),
          ),
        ],
      ),
    );
  }

  List<_App> get _apps => [
    _App(
      id: 'anydrop',
      title: 'NullDrop',
      category: AppCategory.peer,
      icon: Icons.folder_shared,
      color: AppColors.neonCyan,
      badge: tx(en: 'Active', pt: 'Ativo', es: 'Activo'),
      description: tx(
        en: 'Direct peer-to-peer file transfer with no middlemen or size limits.',
        pt: 'Transferência direta de arquivos ponto a ponto, sem intermediários.',
        es: 'Transferencia directa de archivos de persona a persona, sin intermediarios.',
      ),
      action: tx(en: 'Share a file', pt: 'Compartilhar arquivo', es: 'Compartir archivo'),
      onOpen: () => _pickFriend(
        tx(
          en: 'Tap + in the chat to send files directly.',
          pt: 'Toque no + da conversa para enviar arquivos direto.',
          es: 'Toca + en el chat para enviar archivos directo.',
        ),
      ),
    ),
    _App(
      id: 'word',
      title: tx(en: 'Word of the day', pt: 'Termo do dia', es: 'Palabra del día'),
      category: AppCategory.games,
      icon: Icons.abc_rounded,
      color: const Color(0xFF538D4E),
      badge: tx(en: 'Daily', pt: 'Diário', es: 'Diario'),
      description: tx(
        en: 'Guess the five-letter word in six tries. A new word every day, in three languages.',
        pt: 'Descubra a palavra de cinco letras em seis tentativas. Uma palavra nova por dia, em três idiomas.',
        es: 'Adivina la palabra de cinco letras en seis intentos. Una palabra nueva cada día, en tres idiomas.',
      ),
      action: tx(en: 'Play', pt: 'Jogar', es: 'Jugar'),
      onOpen: () => showWordSolo(context),
    ),
    _App(
      id: 'sudoku',
      title: 'Sudoku',
      category: AppCategory.games,
      icon: Icons.grid_on_rounded,
      color: sudokuColor,
      badge: tx(en: '4 levels', pt: '4 níveis', es: '4 niveles'),
      description: tx(
        en: 'Fill the grid with 1 to 9 without repeats. From easy to expert, with notes and hints.',
        pt: 'Complete a grade de 1 a 9 sem repetir. Do fácil ao especialista, com notas e dicas.',
        es: 'Completa la cuadrícula del 1 al 9 sin repetir. De fácil a experto, con notas y pistas.',
      ),
      action: tx(en: 'Play', pt: 'Jogar', es: 'Jugar'),
      onOpen: () => showSudokuSolo(context),
    ),
    _App(
      id: 'together',
      title: tx(en: 'Games with friends', pt: 'Jogos com amigos', es: 'Juegos con amigos'),
      category: AppCategory.games,
      icon: Icons.sports_esports_rounded,
      color: const Color(0xFFD1B036),
      description: tx(
        en: 'Chess, checkers, tic-tac-toe and the word game, played directly with friends in a chat or a voice room.',
        pt: 'Xadrez, damas, jogo da velha e Termo, jogados direto com amigos numa conversa ou sala de voz.',
        es: 'Ajedrez, damas, tres en raya y la palabra del día, directo con amigos en un chat o sala de voz.',
      ),
      action: tx(en: 'Choose a friend', pt: 'Escolher amigo', es: 'Elegir amigo'),
      onOpen: () => _pickFriend(
        tx(en: 'Tap + in the chat and choose Activity.', pt: 'Toque no + da conversa e escolha Atividade.', es: 'Toca + en el chat y elige Actividad.'),
      ),
    ),
    _App(
      id: 'whiteboard',
      title: tx(en: 'Shared whiteboard', pt: 'Lousa compartilhada', es: 'Pizarra compartida'),
      category: AppCategory.media,
      icon: Icons.draw_outlined,
      color: Colors.amberAccent,
      description: tx(
        en: 'Draw together in real time, peer to peer, in a chat or during a voice room.',
        pt: 'Desenhem juntos em tempo real, ponto a ponto, numa conversa ou sala de voz.',
        es: 'Dibujen juntos en tiempo real, de persona a persona, en un chat o sala de voz.',
      ),
      action: tx(en: 'Choose a friend', pt: 'Escolher amigo', es: 'Elegir amigo'),
      onOpen: () => _pickFriend(
        tx(
          en: 'Tap + in the chat, choose Activity and then Whiteboard.',
          pt: 'Toque no + da conversa, escolha Atividade e depois Lousa.',
          es: 'Toca + en el chat, elige Actividad y luego Pizarra.',
        ),
      ),
    ),
    _App(
      id: 'voice',
      title: tx(en: 'Voice rooms', pt: 'Salas de voz', es: 'Salas de voz'),
      category: AppCategory.peer,
      icon: Icons.headset_mic_rounded,
      color: const Color(0xFF23A55A),
      description: tx(
        en: 'Talk with up to eight people in your servers, with screen sharing and activities.',
        pt: 'Converse com até oito pessoas nos seus servidores, com compartilhamento de tela e atividades.',
        es: 'Habla con hasta ocho personas en tus servidores, con pantalla compartida y actividades.',
      ),
      action: tx(en: 'Open servers', pt: 'Abrir servidores', es: 'Abrir servidores'),
      onOpen: widget.onOpenServers,
    ),
    _App(
      id: 'identity',
      title: tx(en: 'Cryptographic identity', pt: 'Identidade criptográfica', es: 'Identidad criptográfica'),
      category: AppCategory.security,
      icon: Icons.security,
      color: AppColors.neonGreen,
      badge: tx(en: 'Protected', pt: 'Protegido', es: 'Protegido'),
      description: tx(
        en: 'See how your messages, files and calls are protected.',
        pt: 'Veja como suas mensagens, arquivos e chamadas são protegidos.',
        es: 'Mira cómo se protegen tus mensajes, archivos y llamadas.',
      ),
      action: tx(en: 'View', pt: 'Ver', es: 'Ver'),
      onOpen: _identity,
    ),
    _App(
      id: 'bots',
      title: tx(en: 'Local extensions & bots', pt: 'Extensões e bots locais', es: 'Extensiones y bots locales'),
      category: AppCategory.peer,
      icon: Icons.smart_toy_outlined,
      color: AppColors.neonRed,
      badge: tx(en: 'Coming soon', pt: 'Em breve', es: 'Próximamente'),
      description: tx(
        en: 'Custom commands and automations that run on your own device.',
        pt: 'Comandos personalizados e automações que rodam no seu próprio aparelho.',
        es: 'Comandos personalizados y automatizaciones que se ejecutan en tu propio dispositivo.',
      ),
      action: tx(en: 'Coming soon', pt: 'Em breve', es: 'Próximamente'),
    ),
  ];

  static const _cardWidth = 260.0;
  static const _gap = 8.0;
  static const _padding = 12.0;

  static double cardWidthFor(double available) {
    final inner = available - _padding * 2;
    final columns = ((inner + _gap) / (_cardWidth + _gap)).floor().clamp(1, 1 << 10);
    return columns == 1 ? inner : _cardWidth;
  }

  Widget _card(_App app, double width) => SizedBox(
    width: width,
    child: Card(
      key: ValueKey('app_${app.id}'),
      color: AppColors.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Colors.white12),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: app.onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: app.color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
                    child: Icon(app.icon, color: app.color, size: 22),
                  ),
                  const Spacer(),
                  if (app.badge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: (app.onOpen == null ? AppColors.textMuted : app.color).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        app.badge!,
                        style: TextStyle(color: app.onOpen == null ? AppColors.textMuted : app.color, fontSize: 10, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                app.title,
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                app.description,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              app.onOpen == null
                  ? Text(app.action, style: const TextStyle(color: AppColors.textMuted, fontSize: 12))
                  : FilledButton(
                      key: ValueKey('app_open_${app.id}'),
                      style: FilledButton.styleFrom(backgroundColor: AppColors.neonCyan, foregroundColor: Colors.black, visualDensity: VisualDensity.compact),
                      onPressed: app.onOpen,
                      child: Text(app.action),
                    ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final apps = [
      for (final app in _apps)
        if ((_category == null || app.category == _category) &&
            (query.isEmpty || app.title.toLowerCase().contains(query) || app.description.toLowerCase().contains(query)))
          app,
    ];
    return ColoredBox(
      key: const ValueKey('apps_dashboard'),
      color: AppColors.mainBackground,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Wrap(
              spacing: 16,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.apps, color: AppColors.neonCyan, size: 22),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        tx(en: 'Apps & extensions', pt: 'Apps e extensões', es: 'Apps y extensiones'),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                LayoutBuilder(
                  builder: (context, constraints) => SizedBox(
                    width: constraints.maxWidth < 400 ? constraints.maxWidth : 320,
                    child: TextField(
                      key: const ValueKey('apps_search'),
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.search, size: 18),
                        hintText: tx(en: 'Search apps', pt: 'Buscar apps', es: 'Buscar apps'),
                        filled: true,
                        fillColor: AppColors.searchField,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              children: [
                for (final category in <AppCategory?>[null, ...AppCategory.values])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: ValueKey('apps_category_${category?.name ?? 'all'}'),
                      label: Text(appCategoryName(category)),
                      selected: _category == category,
                      selectedColor: AppColors.neonCyan.withValues(alpha: 0.25),
                      onSelected: (_) => setState(() => _category = category),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: apps.isEmpty
                ? Center(
                    child: Text(
                      tx(en: 'No app matches the search.', pt: 'Nenhum app corresponde à busca.', es: 'Ninguna app coincide con la búsqueda.'),
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final width = cardWidthFor(constraints.maxWidth);
                      return SingleChildScrollView(
                        padding: const EdgeInsets.all(_padding),
                        child: Wrap(spacing: _gap, runSpacing: _gap, children: [for (final app in apps) _card(app, width)]),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
