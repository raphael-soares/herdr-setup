# visivel: comandos do agente numa janela flutuante

## Por quê

O `visivel` mostrava o comando como sub-item na sidebar. Clicar abria um peek, e
um prompt de senha virava pane à direita. Eram duas superfícies para a mesma
coisa, e o dono não sabia onde o comando ia aparecer.

## O que muda

- Todo comando do `visivel` nasce com o label `visivel=run`. Com `--ask` ou
  diante de um prompt de senha, o label vira `visivel=ask`. O `terminal.keep` sai.
- A sidebar não lista esses terminais. A linha do agente ganha um ícone de
  terminal (com a contagem, se for mais de um), na cor de "blocked" quando algum
  precisa do dono. Clicar no ícone abre a janela.
- `Ctrl+/` (comando `setup.commands`) abre e fecha a janela do agente em foco.
  Com o foco dentro da janela, o dono do comando é o agente pai.
- A janela (`openOverlay` kind `window`, 90% x 88%) mostra todos os comandos
  daquele agente ao mesmo tempo, em grade de até três colunas, cada um com uma
  faixa com o comando. É refeita quando um comando começa ou termina e fecha
  com o último.
- Um comando `visivel=ask` abre a janela do seu agente sozinho, uma vez.

## Abordagens

1. **Janela por agente em foco (escolhida pelo dono).** Fica no contexto de quem
   está sendo olhado.
2. Janela global com os comandos de todos os agentes. Mistura sessões.

## Limites medidos

- `pane.focus {terminal}` não alcança terminal dentro de janela ("no such
  pane"): o dono clica na janela para digitar.
- `Ctrl+/` global deixa de chegar aos programas (0x1f, o "desfazer" do readline).
