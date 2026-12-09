# visivel: comandos do agente numa janela flutuante

## Por quê

O `visivel` mostrava o comando como sub-item na sidebar. Clicar abria um peek, e
um prompt de senha virava pane à direita. Eram duas superfícies para a mesma
coisa, e o dono não sabia onde o comando ia aparecer.

## O que muda

- Todo comando do `visivel` nasce com o label `visivel=run`. Com `--ask` ou
  diante de um prompt de senha, o label vira `visivel=ask`. O `terminal.keep` sai.
- A sidebar não lista esses terminais nem os sub-agentes. A linha do agente
  ganha um ícone de terminal com a contagem do que roda na janela dele, na cor
  de "blocked" quando algo precisa do dono. Clicar no ícone abre a janela.
- `Ctrl+/` (comando `setup.commands`) abre e fecha a janela do agente em foco,
  ou do agente raiz quando o foco está num sub-agente ou comando.
- A janela (`openOverlay` kind `window`, 90% x 88%) tem uma aba por agente: a
  do agente raiz, se ele rodou comandos, e uma para cada sub-agente vivo. Cada
  comando é um pane na aba de quem o rodou. A aba de um sub-agente mostra o
  próprio sub-agente como primeiro pane. Os panes ficam em grade de até três
  colunas, cada um com uma faixa com o nome.
- `prefix n`/`prefix p` (e `prefix ctrl-n`/`ctrl-p`) trocam de aba com a janela
  aberta; fechada, fazem o que faziam antes.
- A janela é refeita quando um comando ou sub-agente começa ou termina e fecha
  com o último.
- Um comando `visivel=ask` abre a janela na aba do seu agente, uma vez.

## Abordagens

1. **Janela por agente em foco (escolhida pelo dono).** Fica no contexto de quem
   está sendo olhado.
2. Janela global com os comandos de todos os agentes. Mistura sessões.

## Limites medidos

- `pane.focus {terminal}` não alcança terminal dentro de janela ("no such
  pane"): o dono clica na janela para digitar.
- `Ctrl+/` global deixa de chegar aos programas (0x1f, o "desfazer" do readline).
