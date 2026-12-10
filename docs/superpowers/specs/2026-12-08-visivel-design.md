# visivel: comando do agente em terminal do herdr

> Superseded in part by `2026-12-10-visivel-tab-design.md`: commands now open in a
> session tab, and `--ask` and the password-prompt pane are gone.

## Por quê

O agente roda tudo no shell interno dele. O dono não vê um build ou uma suíte
andando, e um `sudo` falha por não ter onde digitar a senha. O Rex resolve isso
abrindo um pane para o trabalho de CLI do agente. O herdr já tem as peças
(`hc run`, `hc wait`, `terminal.keep`, OSC 7501); falta um comando que as junte
e uma regra dizendo quando usar.

## Objetivo

- O dono acompanha, na sidebar, comando longo que o agente disparou.
- Comando que precisa do dono vira pane ao lado do agente, com o aviso de
  "blocked" que o herdr já dá para agente esperando.
- O agente recebe saída e código de saída como num comando comum.

Fora do escopo: interceptar comandos do agente automaticamente, rodar em outra
máquina (`--on`), mandar todo comando de shell para um terminal.

Seria fracasso: a tela mudar de layout a cada build, ou o agente travar
esperando uma tecla do dono depois que o comando já terminou.

## Abordagens

1. **Comando mais regra (escolhida pelo dono).** Um script e um parágrafo no
   `AGENTS.md`. Testável sozinho, vale para omp e Claude Code. O agente pode
   esquecer de usar.
2. Extensão do omp que desvia `sudo` e comandos longos. Não depende do agente
   lembrar, mas só vale no omp e adivinha "longo" por texto.
3. Só a regra, com o agente montando `hc` na mão. Sem código, erra mais.

## Comportamento

`visivel [--ask] [--bg] -- <comando...>`, chamado de dentro de um terminal do
herdr (o do agente).

| Caso | O que acontece |
|---|---|
| sem flag | terminal filho do agente, sem pane; aparece na sidebar |
| `--ask` | o filho já nasce como pane à direita, marcado "blocked" |
| prompt de senha sem `--ask` | o script detecta e promove o filho a pane à direita, marcado "blocked" |
| `--bg` | inicia e devolve o endereço na hora (servidor de dev); o agente lê com `hc read` |
| saída 0 | imprime a saída, remove o terminal, sai 0 |
| saída diferente de 0 | imprime a saída e sai com o mesmo código; o terminal fica mostrando o erro até o dono apertar Enter, depois é removido |
| fora do herdr (`HC_TERMINAL_ID` vazio) | roda o comando direto |

Regras:

- O comando roda no diretório de onde `visivel` foi chamado.
- O agente nunca espera o Enter do dono: o resultado volta assim que o comando
  termina.
- Prompt de senha é linha final da saída contendo `password`, `passphrase` ou
  `senha`, sem diferenciar maiúsculas.
- A saída impressa é só a do comando, sem o marcador interno de fim.
- "blocked" sai quando o comando volta a escrever ou termina.

## Fatos medidos (herdr-core 0.1.23, herdr-app 0.1.20)

- `hc run --bg --json -- <cmd>` de dentro de um terminal cria o filho com
  `parent` preenchido; `hc wait <t> --json` devolve `exit_code`.
- Com `--rm` o terminal some antes de `hc read`: ler antes de remover.
- `herdr-app do terminal.keep --terminal <t> --place right` cria o pane e a
  digitação chega no programa.
- O pane fecha quando o programa termina, mesmo com erro: para o erro ficar
  visível, o filho segura a saída esperando Enter.
- Um programa comum vira "blocked" escrevendo `ESC ] 7501 ; state=blocked ESC \`.
- `hc wait --output <texto>` termina quando o texto aparece na saída.

## Onde mora

- Script: `home/.local/bin/visivel` neste repo (o `install.sh` já faz o stow de
  `home/`).
- Regra: seção em `~/.dotfiles/ai/AGENTS.md`: usar `visivel` para build, suíte
  de testes, instalação de pacote e servidor de dev (`--bg`); `--ask` para
  `sudo` e login interativo. O resto fica no shell interno.

## Decisões de quem escreveu (não do dono)

- Bash, sem dependência além de `hc`, `herdr-app` e `python3` ou `jq` para ler
  JSON, o que já existir no repo.
- Teste com `hc` e `herdr-app` falsos no `PATH`, mais uma conferência ao vivo.
- Terminal terminado guarda só cerca de 1100 linhas de histórico: a saída
  inteira é lida com o filho ainda vivo, que espera ser recolhido.
- `hc get` de terminal morto devolve `state: finished` com código 0; só
  terminal removido faz o comando falhar.
- O core digita uma nota no terminal pai a cada filho que termina;
  `--no-notify` desliga.
