# Contributing to NullPeer

🌐 **English** · [Português](CONTRIBUTING.pt-BR.md) · [Español](CONTRIBUTING.es.md)

Thanks for wanting to help NullPeer grow! Bug reports, ideas, translations and code are all welcome.

## Before you start

* **Found a bug?** Open an issue with what you did, what you expected and what happened instead. Include your platform (Android, Windows, Linux, macOS or Web) and the app version from Settings.
* **Have an idea?** Open an issue first so we can talk about it before you spend time on code. Not every idea fits the project, and it's better to find out early.
* **Found a security problem?** Please do **not** open a public issue. Use GitHub's "Report a vulnerability" button on the Security tab so it can be fixed before it's public.

## Sending a pull request

1. Fork the repository and create a branch from `main`.
2. Make your change. Keep it focused: one fix or feature per pull request.
3. Follow the existing style:
   * code, names and commit messages in English;
   * no code comments: name things so the code explains itself;
   * text the user sees goes through `tx(en: ..., pt: ..., es: ...)` in all three languages;
   * format with `dart format`.
4. Make sure everything passes:
   ```bash
   flutter analyze
   flutter test
   ```
   Add or update tests for what you changed.
5. Open the pull request, explain what it changes and why, and link the issue.

## Ground rules

* NullPeer keeps conversations on people's devices. Changes that would store messages, files, contacts or profiles on a server, add tracking or analytics, or weaken encryption won't be accepted.
* Be kind and constructive in issues and reviews.

## License of your contribution

NullPeer is published under the [PolyForm Shield License 1.0.0](LICENSE.md). By sending a contribution (code, translations, images or documentation), you confirm that:

1. you wrote it, or otherwise have the right to submit it;
2. it is licensed under the same terms as the project; and
3. you also grant Llocus a perpetual, worldwide, royalty-free and irrevocable license to use, modify, distribute and sublicense your contribution, including under other license terms in the future.

Point 3 lets the project change or simplify its license later without having to track down every past contributor. You keep the copyright of your work and your name stays in the project's history.
