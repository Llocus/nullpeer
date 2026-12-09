# Cómo contribuir a NullPeer

🌐 [English](CONTRIBUTING.md) · [Português](CONTRIBUTING.pt-BR.md) · **Español**

> Esta es una traducción. En caso de duda, vale la versión en inglés ([CONTRIBUTING.md](CONTRIBUTING.md)).

¡Gracias por querer ayudar a que NullPeer crezca! Los reportes de errores, las ideas, las traducciones y el código son bienvenidos.

## Antes de empezar

* **¿Encontraste un error?** Abre un issue con lo que hiciste, lo que esperabas y lo que pasó. Indica tu plataforma (Android, Windows, Linux, macOS o Web) y la versión de la app, que aparece en Ajustes.
* **¿Tienes una idea?** Abre primero un issue para hablarla antes de dedicarle tiempo al código. No todas las ideas encajan en el proyecto, y es mejor saberlo pronto.
* **¿Encontraste un problema de seguridad?** **No** abras un issue público. Usa el botón "Report a vulnerability" de la pestaña Security de GitHub, para que se corrija antes de hacerse público.

## Enviar un pull request

1. Haz un fork del repositorio y crea una rama a partir de `main`.
2. Haz tu cambio. Mantén el foco: una corrección o funcionalidad por pull request.
3. Sigue el estilo del proyecto:
   * código, nombres y mensajes de commit en inglés;
   * sin comentarios en el código: usa nombres que expliquen lo que hace;
   * todo texto que ve el usuario pasa por `tx(en: ..., pt: ..., es: ...)`, en los tres idiomas;
   * formatea con `dart format`.
4. Comprueba que todo pase:
   ```bash
   flutter analyze
   flutter test
   ```
   Agrega o actualiza pruebas para lo que cambiaste.
5. Abre el pull request, explica qué cambia y por qué, y enlaza el issue.

## Reglas básicas

* NullPeer mantiene las conversaciones en los dispositivos de las personas. No se aceptarán cambios que guarden mensajes, archivos, contactos o perfiles en un servidor, que agreguen rastreo o analítica, o que debiliten el cifrado.
* Sé amable y constructivo en los issues y en las revisiones.

## Licencia de tu contribución

NullPeer se publica bajo la [PolyForm Shield License 1.0.0](LICENSE.md). Al enviar una contribución (código, traducciones, imágenes o documentación), confirmas que:

1. la escribiste tú, o tienes derecho a enviarla;
2. queda licenciada bajo los mismos términos que el proyecto; y
3. también otorgas a Llocus una licencia perpetua, mundial, gratuita e irrevocable para usar, modificar, distribuir y sublicenciar tu contribución, incluso bajo otros términos de licencia en el futuro.

El punto 3 permite que el proyecto cambie o simplifique su licencia más adelante sin tener que buscar a cada persona que contribuyó. Los derechos de autor de tu trabajo siguen siendo tuyos y tu nombre queda en el historial del proyecto.
