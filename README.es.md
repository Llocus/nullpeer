<p align="center">
  <img src="assets/images/logo.svg" alt="NullPeer" width="120">
</p>

<h1 align="center">NullPeer</h1>

<p align="center">🌐 <a href="README.md">English</a> · <a href="README.pt-BR.md">Português</a> · <b>Español</b></p>

<p align="center">
  <b>Mensajes, llamadas y comunidades que viajan directo entre dispositivos.</b><br>
  Una mezcla de WhatsApp y Discord, donde ningún servidor ve tus mensajes.
</p>

<p align="center">
  <a href="https://buymeacoffee.com/llocus"><img alt="Invítame un café" src="https://img.shields.io/badge/Inv%C3%ADtame%20un%20caf%C3%A9-FFDD00?style=for-the-badge&logo=buymeacoffee&logoColor=black"></a>
</p>

<p align="center">
  <a href="https://nullpeer.com">Sitio web</a> ·
  <a href="https://nullpeer.com/downloads">Descargas</a> ·
  <a href="https://web.nullpeer.com">Abrir en el navegador</a>
</p>

<p align="center">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-0175C2?logo=dart&logoColor=white">
  <img alt="WebRTC" src="https://img.shields.io/badge/WebRTC-333333?logo=webrtc&logoColor=white">
  <img alt="Plataformas" src="https://img.shields.io/badge/Android%20%C2%B7%20Windows%20%C2%B7%20Linux%20%C2%B7%20macOS%20%C2%B7%20Web-0f1523">
  <img alt="CI" src="https://github.com/Llocus/nullpeer/actions/workflows/release.yml/badge.svg">
  <a href="LICENSE.md"><img alt="Licencia: PolyForm Shield 1.0.0" src="https://img.shields.io/badge/licencia-PolyForm%20Shield%201.0.0-00e5ff"></a>
</p>

> [!NOTE]
> **NullPeer es un proyecto de portafolio.** Lo creé para aprender y para mostrar lo que sé hacer con Flutter, redes en tiempo real y criptografía aplicada. Funciona de verdad en [nullpeer.com](https://nullpeer.com), pero se ofrece tal cual, sin garantía y sin fines comerciales. No está afiliado, respaldado ni relacionado con WhatsApp, Meta, Discord ni ninguna otra empresa; esos nombres solo describen el tipo de app que es.

## Míralo en acción

<p align="center">
  <img src="docs/media/trailer.gif" alt="Tráiler de NullPeer" width="720">
</p>

### A tu manera

17 temas, el color de acento que quieras, 9 fuentes, más de 20 fondos de chat y estilos distintos para notas de voz, fotos y el reproductor de video. Tus elecciones te siguen a tus otros dispositivos.

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/media/themes.png" alt="Temas y colores de acento"><br><sub>Temas y colores de acento</sub></td>
    <td align="center" width="50%"><img src="docs/media/media-looks.png" alt="Estilos para notas de voz y fotos"><br><sub>Estilos para notas de voz y fotos</sub></td>
  </tr>
</table>

## Apoya el proyecto

NullPeer es gratis, sin anuncios, sin rastreo y sin planes de pago. Si te gusta, o si algo de este código te resultó útil, puedes [invitarme un café](https://buymeacoffee.com/llocus). Ayuda a mantener el servidor funcionando. ☕

## Qué es

NullPeer reúne los chats del día a día de WhatsApp y las comunidades de Discord en una sola app, hecha para que **tus conversaciones vivan en tus dispositivos y en ningún otro lugar**.

* **Chats** con amigos y grupos: fotos, videos, archivos, notas de voz con efectos de voz, stickers, GIFs, respuestas, reenvíos, contenido de visualización única y mensajes temporales.
* **Llamadas de voz y video**, individuales o en grupo, con pantalla compartida y un panel de sonidos que todos en la llamada escuchan, incluso con tus propios audios.
* **Servidores** con canales de texto, voz y multimedia, roles, permisos, invitaciones y perfiles de miembros.
* **Historias** que desaparecen a las 24 horas, con su propia privacidad.
* **Actividades dentro del chat**: ajedrez, damas, sudoku y un juego de palabras para jugar con amigos.
* **Todos tus dispositivos sincronizados**: chats, mensajes guardados y tu perfil pasan directo entre tu teléfono y tus computadoras.
* **Sin número de teléfono.** Crea una identidad anónima o entra con tu correo.
* **Español, inglés y portugués**, según el idioma del dispositivo.

Y hay más: transcripción de notas de voz en el propio dispositivo, un asistente que entiende pedidos escritos con tus propias palabras, envío de contenido a televisores (Chromecast y DLNA), una biblioteca con todo lo compartido en tus chats, bloqueo de la app, verificación en dos pasos, números de seguridad para verificar contactos, importación de chats exportados de WhatsApp y actualizaciones desde la propia app en todas las plataformas.

## Cómo funciona

La mayoría de las apps de mensajería envían tu mensaje al servidor de una empresa, que lo guarda y luego se lo entrega a la otra persona. **NullPeer no.** Tu dispositivo habla **directamente** con el dispositivo de la otra persona:

```
 ┌───────────────┐   conexión directa, cifrada de extremo a extremo   ┌──────────────┐
 │ Tu teléfono   │ ◄────────────────────────────────────────────────► │ PC del amigo │
 └──────┬────────┘                                                    └──────┬───────┘
        │                                                                    │
        └──────────────►   Servidor NullPeer: solo ayuda a que los  ◄────────┘
                           dos dispositivos se encuentren
```

1. **El servidor solo presenta un dispositivo al otro.** Sabe quién eres, quiénes son tus amigos y si están en línea, y transmite los mensajes cortos y sellados que dos dispositivos necesitan para abrir una conexión (señalización WebRTC). Nunca recibe el contenido de un mensaje, una foto, un archivo o una llamada.
2. **La conversación va de dispositivo a dispositivo.** Una vez que los dispositivos se encuentran, los mensajes, archivos y llamadas viajan por una conexión WebRTC directa, cifrados por tu dispositivo antes de salir de él.
3. **Cuando una conexión directa es imposible** (algunas redes móviles o corporativas la bloquean), el tráfico pasa por un relé (TURN). El relé solo reenvía bytes que no puede leer.

### Las dos personas deben estar en línea al mismo tiempo

Como nada se guarda en un servidor, **un mensaje solo se puede entregar mientras ambos dispositivos están en línea**. Es el precio de no guardar tus mensajes en ningún otro lugar, y la app se encarga de ello por ti:

* Un mensaje para alguien que no está en línea se queda en **tu** dispositivo, marcado como pendiente.
* El servidor solo registra un pequeño aviso de que hay algo esperando, sin contenido, para que el otro dispositivo sepa que debe conectarse cuando vuelva.
* En cuanto ambos dispositivos están en línea, la app entrega todo lo que estaba esperando. Sigue reintentando sola, también en segundo plano cuando el sistema lo permite, así que no tienes que reenviar nada.
* Los archivos viajan igual: el otro dispositivo los descarga directamente del tuyo.

Tus propios dispositivos funcionan de la misma forma: tu teléfono y tu computadora sincronizan chats, mensajes guardados y tu perfil entre sí cuando ambos están en línea.

## Por qué es privado

* **Tu contraseña nunca sale de tu dispositivo.** Se transforma con Argon2id en dos claves: una para demostrar quién eres y otra para abrir la bóveda de tu cuenta. El servidor solo guarda un hash de la primera y la bóveda cifrada, así que no puede leer tus claves ni recuperar tu contraseña.
* **Cada dispositivo tiene sus propias claves** (Ed25519 para firmas, X25519 para cifrado), avaladas por la clave maestra de tu cuenta. Tus contactos recuerdan tu clave maestra y reciben un aviso si alguna vez cambia, y los números de seguridad permiten verificar a un contacto en persona.
* **Cada mensaje se cifra de extremo a extremo** para cada dispositivo del destinatario con X25519, HKDF-SHA256 y AES-256-GCM, y lo firma el dispositivo que lo envió. Nadie puede leerlo ni falsificarlo por el camino, ni siquiera el relé.
* **Los archivos se cifran en tu dispositivo** con una clave AES-256-GCM nueva para cada archivo. Quien lo recibe comprueba el SHA-256 del archivo antes de abrirlo. Las fotos se recodifican para quitar los datos EXIF, como la ubicación.
* **Nada se guarda en un servidor.** El historial de chats, los mensajes guardados, el perfil, los stickers y los contactos viven en tus dispositivos, cifrados con una clave guardada en el almacenamiento seguro del sistema (Keychain, Keystore, Credential Manager o Secret Service).
* **Sin número de teléfono y sin subir tu agenda.** Tú eliges un nombre y decides quién puede encontrarte y quién puede escribirte.
* **Los GIFs** se buscan a través de NullPeer, que guarda la clave de GIPHY, y luego se envían a tu amigo como un adjunto cifrado, así que GIPHY nunca sabe con quién hablas.
* **La recuperación de la cuenta** requiere tu código de recuperación o un código enviado a tu correo, y crea una identidad nueva, así que quien robe tu correo no puede ver tus conversaciones anteriores solo con eso.
* **Las actualizaciones están firmadas.** La app comprueba la firma Ed25519, el tamaño y el SHA-256 de cada actualización antes de instalarla, así que un servidor de descargas comprometido no puede instalar una versión falsa.

## Cómo ejecutarlo

Necesitas [Flutter](https://docs.flutter.dev/get-started/install). Por defecto, la app se conecta al servidor público en `https://nullpeer.com`.

```bash
flutter pub get
flutter run -d linux
```

Cambia `linux` por `windows`, `macos`, `chrome` o un dispositivo Android. Para compilar las versiones de release:

```bash
flutter build apk --split-per-abi
flutter build linux
flutter build windows
flutter build macos
flutter build web
```

<details>
<summary>Opciones de compilación</summary>

Pásalas con `--dart-define=NOMBRE=valor` y usa los mismos valores en todas las compilaciones de una versión.

| Define | Significado |
|--------|-------------|
| `SERVER_URL` | Dirección del servidor (por defecto: `https://nullpeer.com`) |
| `RELEASE_PUBLIC_KEY` | Clave Ed25519 con la que debe estar firmada cada actualización |
| `BUILD_TAG` | Etiqueta opcional que se muestra junto a la versión |
| `MAP_TILE_URL`, `MAP_TILE_ATTRIBUTION`, `MAP_TILE_DARKEN` | Mapas usados para compartir la ubicación |

</details>

<details>
<summary>Notas por plataforma</summary>

* **Windows** necesita Visual Studio 2022 (o sus Build Tools) con la carga de trabajo "Desarrollo para el escritorio con C++" y el componente "C++ ATL".
* **Linux** graba audio con `parecord` y `ffmpeg`, y lo reproduce con GStreamer (`gst-plugins-good`).
* **Android** solo actualiza un APK instalado si la clave de firma es la misma. Pon `storeFile`, `storePassword`, `keyAlias` y `keyPassword` en `android/key.properties` (ignorado por git); sin él, las versiones de release usan la clave de depuración.

</details>

## Pruebas

```bash
flutter analyze
flutter test
```

Más de 640 pruebas cubren el cifrado, la entrega directa entre dispositivos, la sincronización, los servidores, las llamadas, las actualizaciones y la interfaz. Un conjunto de pruebas de extremo a extremo (`flutter test --run-skipped --tags e2e`) ejecuta la app contra un servidor NullPeer real.

## Actualizaciones

NullPeer se actualiza solo en todas las plataformas, sin tiendas de apps:

* **Las correcciones pequeñas** en Android y Linux reemplazan solo el código compilado de la app. Se descargan en segundo plano y se aplican al siguiente inicio; si una corrección falla al iniciar dos veces, la app la descarta y sigue con la versión anterior.
* **Las actualizaciones completas** instalan un APK nuevo en Android, reemplazan la carpeta de la app en Linux, abren el instalador en Windows y macOS, y recargan la página en la web.

Cada cambio que entra en `main` se prueba, compila y publica solo. El pipeline mira qué cambió y elige entre una corrección pequeña y una actualización completa. Ver [RELEASING.md](RELEASING.md) (en inglés).

## Cómo contribuir

Las ideas, los reportes de errores, las traducciones y los pull requests son muy bienvenidos. Lee [CONTRIBUTING.es.md](CONTRIBUTING.es.md) antes de empezar: abre un issue para hablar de cambios grandes, mantén las pruebas pasando y recuerda que NullPeer nunca guarda conversaciones en un servidor.

## Licencia

El código está abierto para leerlo, aprender de él y mejorarlo, pero es **de código disponible, no de uso libre para cualquier cosa**. Se publica bajo la [PolyForm Shield License 1.0.0](LICENSE.md).

| ✅ Puedes | ❌ No puedes |
|-----------|-------------|
| Leer y estudiar el código | Usarlo para crear u operar una app o servicio de mensajería, chat, llamadas o comunidades que compita, de pago o gratis |
| Ejecutarlo y modificarlo para ti | Publicar un clon o una copia con otra marca de NullPeer |
| Usar partes en proyectos que no compitan con NullPeer | Usar el nombre, el logo o el icono de NullPeer en tu versión |
| Hacer un fork para enviar pull requests y ayudar a que el proyecto crezca | Quitar los avisos de copyright y de licencia |

El nombre y el logo de NullPeer tienen sus propias reglas en [TRADEMARKS.es.md](TRADEMARKS.es.md). Esta tabla es un resumen; el texto que vale legalmente es [LICENSE.md](LICENSE.md), en inglés. Si no estás seguro de que tu uso esté permitido, abre un issue y pregunta.

## Apoyo

Si NullPeer te resultó útil o divertido de explorar, [un café](https://buymeacoffee.com/llocus) siempre se agradece. ¡Gracias! ☕
