library;

import 'action_catalog.dart';

String stripAccents(String s) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ';
  const to = 'aaaaaeeeeiiiiooooouuuucnAAAAAEEEEIIIIOOOOOUUUUCN';
  final b = StringBuffer();
  for (final c in s.toLowerCase().runes) {
    final ch = String.fromCharCode(c);
    final i = from.indexOf(ch);
    b.write(i == -1 ? ch : to[i]);
  }
  return b.toString();
}

List<String> _words(String request) => stripAccents(request).split(RegExp(r'[^a-z0-9]+')).where((p) => p.isNotEmpty).toList();

bool _has(List<String> p, Iterable<String> roots) => p.any((w) => roots.any((r) => w.startsWith(r)));

bool _negative(List<String> p) =>
    _has(p, ['desl', 'desat', 'tira', 'remov', 'sem', 'volt', 'normal', 'cancel', 'nao', 'turn off', 'off', 'remove', 'reset', 'no']) &&
    !_has(p, ['nao enxerg']);

String _extractTarget(String raw, List<String> triggers, List<String> prepositions) {
  final trimmed = raw.trim();
  final lower = trimmed.toLowerCase();
  for (final prep in prepositions) {
    final pattern = ' $prep ';
    final idx = lower.indexOf(pattern);
    if (idx != -1) {
      final remainder = trimmed.substring(idx + pattern.length).trim();
      final words = remainder.split(RegExp(r'\s+'));
      if (words.isNotEmpty && words.first.isNotEmpty) {
        return words.first.replaceAll(RegExp(r'[^\w\-]'), '');
      }
    }
  }
  for (final trigger in triggers) {
    final pattern = '$trigger ';
    final idx = lower.indexOf(pattern);
    if (idx != -1) {
      final remainder = trimmed.substring(idx + pattern.length).trim();
      final words = remainder.split(RegExp(r'\s+'));
      if (words.isNotEmpty && words.first.isNotEmpty && !prepositions.contains(words.first.toLowerCase())) {
        return words.first.replaceAll(RegExp(r'[^\w\-]'), '');
      }
    }
  }
  return '';
}

String _extractServerName(String raw) {
  final lower = raw.toLowerCase();
  for (final kw in ['servidor', 'server']) {
    final idx = lower.indexOf(kw);
    if (idx != -1) {
      final remainder = raw.substring(idx + kw.length).trim();
      if (remainder.isNotEmpty) {
        return remainder.replaceAll(RegExp(r'[^\w\s\-]'), '').trim();
      }
    }
  }
  return '';
}

List<AssistantAction> parseIntent(String request, AppGates app, {Map<String, ({String name, int sizeMb})> transcription = const {}}) {
  final p = _words(request);
  if (p.isEmpty) return const [];
  final txt = p.join(' ');
  final candidates = <(int, AssistantAction?)>[];
  void add(int points, AssistantAction? a) {
    if (a != null) candidates.add((points, a));
  }

  final talksAboutText = _has(p, ['letra', 'fonte', 'texto', 'escrita', 'text', 'font', 'letter', 'word']);
  final bigger = _has(p, ['maior', 'aument', 'grande', 'ampli', 'crescer', 'cresc', 'bigger', 'larger', 'increase', 'grow', 'big', 'large', 'up']);
  final smaller = _has(p, ['menor', 'diminu', 'reduz', 'pequen', 'smaller', 'small', 'reduce', 'shrink', 'less', 'down']);
  final cantSee =
      txt.contains('nao enxergo') ||
      txt.contains('nao consigo ler') ||
      txt.contains('enxergo mal') ||
      txt.contains('enxergar') ||
      txt.contains("can't see") ||
      txt.contains('cant see') ||
      txt.contains('cannot see') ||
      txt.contains('see well') ||
      txt.contains('hard to read') ||
      txt.contains('no veo') ||
      txt.contains('no puedo leer');
  final elderly =
      _has(p, ['idos', 'vov', 'avo', 'avos', 'facil', 'simples', 'simplific', 'easy', 'simple', 'senior', 'elderly', 'old']) ||
      txt.contains('minha mae') ||
      txt.contains('meu pai') ||
      txt.contains('pouca pratica') ||
      txt.contains('my mom') ||
      txt.contains('my dad') ||
      txt.contains('little practice');

  if (talksAboutText || cantSee) {
    if (_has(p, ['normal', 'padrao', 'default']) && !bigger) {
      add(9, textSizeAction(app, toNormal: true));
    } else if (smaller && !bigger) {
      final complaint = _has(p, ['pequen', 'small']) && !_has(p, ['diminu', 'reduz', 'menor', 'reduce', 'shrink']);
      add(10, textSizeAction(app, step: complaint ? 1 : -1));
    } else {
      add(bigger ? 10 : 6, textSizeAction(app, step: 1));
    }
  }
  if (cantSee) add(7, toggleAction(app, 'high_contrast', true));

  if (_has(p, ['contraste', 'contrast'])) {
    add(10, toggleAction(app, 'high_contrast', !_negative(p)));
  }
  if (_has(p, ['negrito', 'grosso', 'grossa', 'bold'])) {
    add(10, toggleAction(app, 'bold_text', !_negative(p)));
  }
  if (_has(p, ['botao', 'botoes', 'toque', 'button', 'buttons', 'tap'])) {
    add(10, toggleAction(app, 'large_buttons', !(_negative(p) || smaller)));
  }
  if (txt.contains('modo calmo') || txt.contains('menos estimulo') || txt.contains('calmo') || txt.contains('calm mode') || txt.contains('calm')) {
    add(10, toggleAction(app, 'calm_mode', !_negative(p)));
  }
  if (_has(p, ['animac', 'movimento', 'animation', 'motion'])) {
    add(10, toggleAction(app, 'reduce_motion', !_has(p, ['volt', 'normal', 'religa', 'devolv', 'back', 'default'])));
  }
  if (elderly) add(9, easyModeAction(app));

  if (_has(p, ['conversa', 'chat', 'mensagem', 'msg', 'falar', 'conversar', 'talk', 'message'])) {
    final target = _extractTarget(request, ['chat', 'conversa', 'falar', 'talk'], ['com', 'para', 'with', 'to']);
    if (target.isNotEmpty) {
      add(10, openChatAction(app, target));
    }
  }

  if (_has(p, ['ligar', 'liga', 'chamada', 'ligacao', 'call', 'phone', 'dial'])) {
    final video = _has(p, ['video', 'camera', 'visual']);
    final target = _extractTarget(request, ['ligar', 'liga', 'call', 'dial'], ['para', 'com', 'for', 'to', 'with']);
    if (target.isNotEmpty) {
      add(10, startCallAction(app, target, video: video));
    }
  }

  if (_has(p, ['servidor', 'server']) && _has(p, ['criar', 'cria', 'novo', 'nova', 'create', 'new', 'add', 'make'])) {
    final name = _extractServerName(request);
    add(10, createServerAction(app, name.isEmpty ? 'My Server' : name));
  }

  if (_has(p, ['transcr', 'legenda', 'transcri', 'caption', 'subtitle']) ||
      (txt.contains('audio') && _has(p, ['texto', 'escrever', 'converter', 'ler', 'text', 'write', 'convert', 'read']))) {
    final precise = _has(p, ['precis', 'melhor', 'capricho', 'qualidade', 'precise', 'better', 'quality']);
    final id = precise ? 'small' : 'base';
    final info = transcription[id];
    if (info != null) {
      add(10, downloadTranscriptionAction(app, id, modelName: info.name, sizeMb: info.sizeMb));
    }
  }

  candidates.sort((a, b) => b.$1.compareTo(a.$1));
  final seen = <String>{};
  return [
    for (final c in candidates)
      if (seen.add('${c.$2!.id}|${c.$2!.params}')) c.$2!,
  ];
}
