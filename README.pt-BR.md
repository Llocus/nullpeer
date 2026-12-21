<p align="center">
  <img src="assets/images/logo.svg" alt="NullPeer" width="120">
</p>

<h1 align="center">NullPeer</h1>

<p align="center">🌐 <a href="README.md">English</a> · <b>Português</b> · <a href="README.es.md">Español</a></p>

<p align="center">
  <b>Mensagens, chamadas e comunidades que vão direto entre os aparelhos.</b><br>
  Uma mistura de WhatsApp com Discord, em que nenhum servidor vê as suas mensagens.
</p>

<p align="center">
  <a href="https://buymeacoffee.com/llocus"><img alt="Me pague um café" src="https://img.shields.io/badge/Me%20pague%20um%20caf%C3%A9-FFDD00?style=for-the-badge&logo=buymeacoffee&logoColor=black"></a>
</p>

<p align="center">
  <a href="https://nullpeer.com">Site</a> ·
  <a href="https://nullpeer.com/downloads">Downloads</a> ·
  <a href="https://web.nullpeer.com">Abrir no navegador</a>
</p>

<p align="center">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-0175C2?logo=dart&logoColor=white">
  <img alt="WebRTC" src="https://img.shields.io/badge/WebRTC-333333?logo=webrtc&logoColor=white">
  <img alt="Plataformas" src="https://img.shields.io/badge/Android%20%C2%B7%20Windows%20%C2%B7%20Linux%20%C2%B7%20macOS%20%C2%B7%20Web-0f1523">
  <img alt="CI" src="https://github.com/Llocus/nullpeer/actions/workflows/release.yml/badge.svg">
  <a href="LICENSE.md"><img alt="Licença: PolyForm Shield 1.0.0" src="https://img.shields.io/badge/licen%C3%A7a-PolyForm%20Shield%201.0.0-00e5ff"></a>
</p>

> [!NOTE]
> **O NullPeer é um projeto de portfólio.** Eu o criei para aprender e para mostrar o que sei fazer com Flutter, redes em tempo real e criptografia aplicada. Ele funciona de verdade em [nullpeer.com](https://nullpeer.com), mas é oferecido no estado em que se encontra, sem garantia e sem fins comerciais. Não tem ligação com WhatsApp, Meta, Discord ou qualquer outra empresa, nem é apoiado por elas; esses nomes só descrevem o tipo de app que ele é.

## Veja funcionando

<p align="center">
  <img src="docs/media/trailer.gif" alt="Trailer do NullPeer" width="720">
</p>

### Do seu jeito

17 temas, qualquer cor de destaque que você quiser, 9 fontes, mais de 20 fundos de conversa e visuais diferentes para áudios, fotos e o player de vídeo. Suas escolhas vão junto para os seus outros aparelhos.

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/media/themes.png" alt="Temas e cores de destaque"><br><sub>Temas e cores de destaque</sub></td>
    <td align="center" width="50%"><img src="docs/media/media-looks.png" alt="Visuais para áudios e fotos"><br><sub>Visuais para áudios e fotos</sub></td>
  </tr>
</table>

## Apoie o projeto

O NullPeer é gratuito, sem anúncios, sem rastreamento e sem planos pagos. Se você gostou dele, ou se algo neste código foi útil, você pode [me pagar um café](https://buymeacoffee.com/llocus). Isso ajuda a manter o servidor no ar. ☕

## O que é

O NullPeer junta as conversas do dia a dia do WhatsApp e as comunidades do Discord num só app, feito para que **as suas conversas fiquem nos seus aparelhos e em nenhum outro lugar**.

* **Conversas** com amigos e grupos: fotos, vídeos, arquivos, áudios com efeitos de voz, figurinhas, GIFs, respostas, encaminhamentos, mídia de visualização única e mensagens temporárias.
* **Chamadas de voz e vídeo**, individuais ou em grupo, com compartilhamento de tela e um painel de sons que todos na chamada ouvem, inclusive com os seus próprios áudios.
* **Servidores** com canais de texto, voz e mídia, cargos, permissões, convites e perfis de membros.
* **Stories** que somem depois de 24 horas, com privacidade própria.
* **Atividades dentro da conversa**: xadrez, damas, sudoku e um jogo de palavras para jogar com os amigos.
* **Todos os seus aparelhos sincronizados**: conversas, mensagens salvas e perfil passam direto entre o seu celular e os seus computadores.
* **Sem número de telefone.** Crie uma identidade anônima ou entre com e-mail.
* **Português, inglês e espanhol**, seguindo o idioma do aparelho.

E tem mais: transcrição de áudios no próprio aparelho, um assistente que atende pedidos escritos do jeito que você fala, transmissão de mídia para TVs (Chromecast e DLNA), uma biblioteca com tudo o que foi compartilhado nas conversas, bloqueio do app, verificação em duas etapas, números de segurança para conferir contatos, importação de conversas exportadas do WhatsApp e atualizações pelo próprio app em todas as plataformas.

## Como funciona

A maioria dos mensageiros manda a sua mensagem para o servidor de uma empresa, que guarda a mensagem e depois entrega para a outra pessoa. **O NullPeer não faz isso.** O seu aparelho conversa **direto** com o aparelho da outra pessoa:

```
 ┌──────────────┐   conexão direta, criptografada de ponta a ponta  ┌──────────────┐
 │ Seu celular  │ ◄───────────────────────────────────────────────► │ PC do amigo  │
 └──────┬───────┘                                                   └──────┬───────┘
        │                                                                  │
        └──────────────►   Servidor NullPeer: só ajuda os dois  ◄──────────┘
                           aparelhos a se encontrarem
```

1. **O servidor só apresenta um aparelho ao outro.** Ele sabe quem você é, quem são os seus amigos e se eles estão online, e repassa as mensagens curtas e lacradas de que dois aparelhos precisam para abrir uma conexão (sinalização WebRTC). Ele nunca recebe o conteúdo de uma mensagem, foto, arquivo ou chamada.
2. **A conversa em si vai de aparelho para aparelho.** Depois que os aparelhos se encontram, mensagens, arquivos e chamadas passam por uma conexão WebRTC direta, criptografados pelo seu aparelho antes de saírem dele.
3. **Quando a conexão direta é impossível** (algumas redes móveis ou corporativas bloqueiam), o tráfego passa por um retransmissor (TURN). Ele só repassa bytes que não consegue ler.

### As duas pessoas precisam estar online ao mesmo tempo

Como nada fica guardado num servidor, **uma mensagem só é entregue enquanto os dois aparelhos estão online**. Esse é o preço de não guardar as suas mensagens em nenhum outro lugar, e o app cuida disso para você:

* Uma mensagem para alguém que está offline fica no **seu** aparelho, marcada como pendente.
* O servidor só registra um pequeno aviso de que há algo esperando, sem nenhum conteúdo, para que o outro aparelho saiba que deve se conectar quando voltar.
* Assim que os dois aparelhos estão online, o app entrega tudo o que estava esperando. Ele continua tentando sozinho, inclusive em segundo plano quando o sistema permite, então você não precisa reenviar nada.
* Arquivos seguem o mesmo caminho: o outro aparelho baixa direto do seu.

Os seus próprios aparelhos funcionam do mesmo jeito: o celular e o computador sincronizam conversas, mensagens salvas e perfil entre si sempre que os dois estão online.

## Por que é privado

* **A sua senha nunca sai do seu aparelho.** Ela é transformada com Argon2id em duas chaves: uma para provar quem você é e outra para abrir o cofre da sua conta. O servidor guarda só um hash da primeira e o cofre criptografado, então ele não consegue ler as suas chaves nem descobrir a sua senha.
* **Cada aparelho tem as próprias chaves** (Ed25519 para assinaturas, X25519 para criptografia), garantidas pela chave mestra da sua conta. Os seus contatos memorizam a sua chave mestra e são avisados se ela mudar, e os números de segurança permitem conferir um contato pessoalmente.
* **Cada mensagem é criptografada de ponta a ponta** para cada aparelho do destinatário com X25519, HKDF-SHA256 e AES-256-GCM, e assinada pelo aparelho que enviou. Ninguém consegue ler nem falsificar a mensagem no caminho, nem o retransmissor.
* **Arquivos são criptografados no seu aparelho** com uma chave AES-256-GCM nova para cada arquivo. Quem recebe confere o SHA-256 do arquivo antes de abrir. As fotos são recodificadas para remover dados EXIF, como a localização.
* **Nada fica guardado em servidor.** Histórico de conversas, mensagens salvas, perfil, figurinhas e contatos ficam nos seus aparelhos, criptografados com uma chave guardada no armazenamento seguro do sistema (Keychain, Keystore, Credential Manager ou Secret Service).
* **Sem número de telefone e sem envio da sua agenda.** Você escolhe um nome e decide quem pode te encontrar e quem pode te mandar mensagem.
* **GIFs** são buscados pelo NullPeer, que guarda a chave da GIPHY, e depois enviados ao seu amigo como anexo criptografado, então a GIPHY nunca fica sabendo com quem você está conversando.
* **A recuperação da conta** exige o seu código de recuperação ou um código enviado ao seu e-mail, e cria uma identidade nova, então quem roubar o seu e-mail não consegue ver as suas conversas antigas só com ele.
* **As atualizações são assinadas.** O app confere a assinatura Ed25519, o tamanho e o SHA-256 de cada atualização antes de instalar, então um servidor de downloads invadido não consegue instalar uma versão falsa.

## Como rodar

Você precisa do [Flutter](https://docs.flutter.dev/get-started/install). Por padrão, o app se conecta ao servidor público em `https://nullpeer.com`.

```bash
flutter pub get
flutter run -d linux
```

Troque `linux` por `windows`, `macos`, `chrome` ou um aparelho Android. Para gerar as versões de release:

```bash
flutter build apk --split-per-abi
flutter build linux
flutter build windows
flutter build macos
flutter build web
```

<details>
<summary>Opções de compilação</summary>

Passe com `--dart-define=NOME=valor` e use os mesmos valores em todas as compilações de uma versão.

| Define | Significado |
|--------|-------------|
| `SERVER_URL` | Endereço do servidor (padrão: `https://nullpeer.com`) |
| `RELEASE_PUBLIC_KEY` | Chave Ed25519 que precisa assinar todas as atualizações |
| `BUILD_TAG` | Rótulo opcional mostrado ao lado da versão |
| `MAP_TILE_URL`, `MAP_TILE_ATTRIBUTION`, `MAP_TILE_DARKEN` | Mapas usados no compartilhamento de localização |

</details>

<details>
<summary>Observações por plataforma</summary>

* **Windows** precisa do Visual Studio 2022 (ou das Build Tools) com a carga de trabalho "Desenvolvimento para desktop com C++" e o componente "C++ ATL".
* **Linux** grava áudio com `parecord` e `ffmpeg`, e reproduz com GStreamer (`gst-plugins-good`).
* **Android** só atualiza um APK instalado se a chave de assinatura for a mesma. Coloque `storeFile`, `storePassword`, `keyAlias` e `keyPassword` em `android/key.properties` (ignorado pelo git); sem ele, as versões de release usam a chave de depuração.

</details>

## Testes

```bash
flutter analyze
flutter test
```

Mais de 640 testes cobrem criptografia, entrega direta entre aparelhos, sincronização, servidores, chamadas, atualizações e a interface. Um conjunto de testes de ponta a ponta (`flutter test --run-skipped --tags e2e`) roda o app contra um servidor NullPeer de verdade.

## Atualizações

O NullPeer se atualiza sozinho em todas as plataformas, sem lojas de apps:

* **Correções pequenas** no Android e no Linux trocam só o código compilado do app. Elas são baixadas em segundo plano e aplicadas na próxima abertura; se uma correção falhar ao abrir duas vezes, o app a descarta e continua com a versão anterior.
* **Atualizações completas** instalam um APK novo no Android, trocam a pasta do app no Linux, abrem o instalador no Windows e no macOS e recarregam a página na Web.

Toda mudança que entra na `main` é testada, compilada e publicada sozinha. O pipeline olha o que mudou e escolhe entre uma correção pequena e uma atualização completa. Veja [RELEASING.md](RELEASING.md) (em inglês).

## Como contribuir

Ideias, relatos de bugs, traduções e pull requests são muito bem-vindos. Leia o [CONTRIBUTING.pt-BR.md](CONTRIBUTING.pt-BR.md) antes de começar: abra uma issue para conversar sobre mudanças maiores, mantenha os testes passando e lembre que o NullPeer nunca guarda conversas em servidor.

## Licença

O código é aberto para ler, aprender e melhorar, mas é **de código disponível, não de uso livre para qualquer coisa**. Ele é publicado sob a [PolyForm Shield License 1.0.0](LICENSE.md).

| ✅ Você pode | ❌ Você não pode |
|-------------|-----------------|
| Ler e estudar o código | Usá-lo para criar ou operar um mensageiro, chat, app de chamadas ou de comunidades concorrente, pago ou gratuito |
| Rodar e modificar para uso próprio | Publicar um clone ou uma cópia com outra marca do NullPeer |
| Usar partes dele em projetos que não concorrem com o NullPeer | Usar o nome, a logo ou o ícone do NullPeer na sua versão |
| Fazer fork para enviar pull requests e ajudar o projeto a crescer | Remover os avisos de copyright e de licença |

O nome e a logo do NullPeer têm regras próprias no [TRADEMARKS.pt-BR.md](TRADEMARKS.pt-BR.md). Esta tabela é um resumo; o texto que vale juridicamente é o [LICENSE.md](LICENSE.md), em inglês. Se não tiver certeza de que o seu uso é permitido, abra uma issue e pergunte.

## Apoio

Se o NullPeer foi útil ou divertido de explorar, [um café](https://buymeacoffee.com/llocus) é sempre bem-vindo. Obrigado! ☕
