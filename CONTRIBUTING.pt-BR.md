# Como contribuir com o NullPeer

🌐 [English](CONTRIBUTING.md) · **Português** · [Español](CONTRIBUTING.es.md)

> Esta é uma tradução. Em caso de dúvida, vale a versão em inglês ([CONTRIBUTING.md](CONTRIBUTING.md)).

Obrigado por querer ajudar o NullPeer a crescer! Relatos de bugs, ideias, traduções e código são todos bem-vindos.

## Antes de começar

* **Achou um bug?** Abra uma issue contando o que você fez, o que esperava e o que aconteceu. Informe a plataforma (Android, Windows, Linux, macOS ou Web) e a versão do app, que aparece nas Configurações.
* **Tem uma ideia?** Abra uma issue antes, para conversarmos sobre ela antes de você gastar tempo com código. Nem toda ideia combina com o projeto, e é melhor descobrir isso cedo.
* **Achou um problema de segurança?** **Não** abra uma issue pública. Use o botão "Report a vulnerability" na aba Security do GitHub, para que o problema seja corrigido antes de ficar público.

## Enviando um pull request

1. Faça um fork do repositório e crie uma branch a partir da `main`.
2. Faça a sua alteração. Mantenha o foco: uma correção ou funcionalidade por pull request.
3. Siga o estilo do projeto:
   * código, nomes e mensagens de commit em inglês;
   * sem comentários no código: dê nomes que expliquem o que o código faz;
   * todo texto que o usuário vê passa por `tx(en: ..., pt: ..., es: ...)`, nos três idiomas;
   * formate com `dart format`.
4. Confira se tudo passa:
   ```bash
   flutter analyze
   flutter test
   ```
   Adicione ou atualize testes para o que você mudou.
5. Abra o pull request, explique o que ele muda e por quê, e cite a issue.

## Regras básicas

* O NullPeer mantém as conversas nos aparelhos das pessoas. Mudanças que guardem mensagens, arquivos, contatos ou perfis em servidor, adicionem rastreamento ou métricas de uso, ou enfraqueçam a criptografia não serão aceitas.
* Seja gentil e construtivo nas issues e nas revisões.

## Licença da sua contribuição

O NullPeer é publicado sob a [PolyForm Shield License 1.0.0](LICENSE.md). Ao enviar uma contribuição (código, traduções, imagens ou documentação), você confirma que:

1. você a escreveu, ou tem o direito de enviá-la;
2. ela fica licenciada nos mesmos termos do projeto; e
3. você também concede a Llocus uma licença perpétua, mundial, gratuita e irrevogável para usar, modificar, distribuir e sublicenciar a sua contribuição, inclusive sob outros termos de licença no futuro.

O item 3 permite que o projeto mude ou simplifique a licença no futuro sem precisar procurar cada pessoa que já contribuiu. Os direitos autorais do seu trabalho continuam seus, e o seu nome fica no histórico do projeto.
