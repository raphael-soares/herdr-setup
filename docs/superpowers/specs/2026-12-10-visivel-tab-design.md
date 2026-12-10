# visivel: what needs the owner opens in a session tab

## Why

PR #5 moved the agent's commands into a floating window. That window never gets
the keyboard on its own (`pane.focus` on a terminal inside it answers
`no such pane` in herdr-app 0.1.21, and no other command does it), so the owner
had to click before typing a password. The owner wants whatever needs him, and
whatever keeps running, in a normal tab of the session: he sees it, types in it,
stops it with Ctrl+C and closes it like any other tab.

## Goals

- An interactive command (password, `sudo`, login, `rbw unlock`) opens in a tab
  of the agent's session with the keyboard, and the agent waits for it to end.
- A dev server (Spring Boot, Vite) opens in a tab of the agent's session without
  taking the keyboard, and the agent keeps working.
- The omp agent gets a tool for this, whose description says when to use it.
  Claude Code uses the same script through the `AGENTS.md` rule.

Out of scope: builds, test suites and package installs. They go back to the
agent's own shell, with no visible terminal.

Failure would be: the tab shows up but doesn't take typing; the agent hangs after
the command already ended; a tab whose command succeeded is left behind.

## Approaches

1. **omp tool on top of `visivel` (chosen by the owner).** The script keeps the
   logic and its tests; the extension only exposes the tool.
2. Script plus rule only. Less code, but the agent forgets to use it.
3. Tool only, talking to `hc` directly. Claude Code loses it and the tested logic
   gets rewritten.

The floating window (PR #5) goes away. The sidebar stays as on `main`, with
sub-agents as sub-rows, as it was before `visivel` (owner's decision).

## Behavior

`visivel [--bg] -- <command...>`, called from inside a herdr terminal.

| Case | What happens |
|---|---|
| no flag | new tab in the agent's session, with the keyboard, marked "blocked"; the agent gets output and exit code when the command ends |
| `--bg` | new tab without the keyboard; prints the terminal address at once; the agent reads it with `hc read` and stops it with `hc kill` |
| exit 0 | the tab closes on its own |
| non-zero exit | the tab keeps showing the error until the owner presses Enter |
| owner closes the tab or presses Ctrl+C | the command ends; without a flag, the agent gets its exit code as usual |
| outside herdr | runs the command directly |

The `--ask` flag and the password-prompt detection go away: no flag is already
the interactive case. The tab is named after the command.

## Parts

- `home/.local/bin/visivel` (this repo): `hc run` as today, then `terminal.keep`
  with place tab to give it a tab. Tests in `src/visivel/test.sh`.
- omp extension in `~/.dotfiles/ai/.omp/agent/extensions/`: a tool with
  `command`, `background` and optional `cwd` that calls `visivel`.
- `~/.dotfiles/ai/AGENTS.md`: the rule covers only interactive commands and dev
  servers. The `cofre` skill keeps `visivel -- sh -c 'rbw stop-agent; rbw unlock'`.
- PR #5 closed without merging.
- All code, comments, docs and setup text in English.

## Writer's calls (not the owner's)

- The terminal stays a child of the agent and dies with its session, as today.
- The sidebar doesn't list `visivel` terminals as sub-rows, since they already
  show as tabs.
- If `terminal.keep` can't open a tab without taking the owner's keyboard,
  `--bg` uses `tab.new` with `focus: false`; the implementer measures first.
