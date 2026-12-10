#!/usr/bin/env bash
set -u
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
visivel=$here/../../home/.local/bin/visivel
FAKE=$(mktemp -d)
export FAKE
trap 'rm -rf "$FAKE"' EXIT
mkdir "$FAKE/bin"

cat > "$FAKE/bin/hc" <<'EOF'
#!/usr/bin/env bash
{ printf '%q ' hc "$@"; echo; } >> "$FAKE/calls"
case $1 in
  run)
    echo '{"address":"t9"}'
    for ((i = 1; i < $#; i++)); do
      j=$((i + 1))
      [[ ${!i} == --nonce ]] && echo "${!j}" > "$FAKE/nonce"
    done
    if [[ " $* " == *" --no-parent "* ]]; then
      while [[ $1 != -- ]]; do shift; done
      shift
      "$@"
    fi
    ;;
  read)
    n=$(( $(cat "$FAKE/reads" 2>/dev/null || echo 0) + 1 ))
    echo "$n" > "$FAKE/reads"
    while (( n > 1 )) && [[ ! -f $FAKE/screen.$n ]]; do n=$((n - 1)); done
    text=$(sed "s/@N@/$(cat "$FAKE/nonce" 2>/dev/null)/" "$FAKE/screen.$n" 2>/dev/null)
    if [[ " $* " == *" --lines "* ]]; then echo "$text"; else tail -n 3 <<<"$text"; fi
    ;;
  get)
    [[ $2 == t1 ]] && { echo '{"state":"live","labels":{"herdr.space":"sp1"}}'; exit 0; }
    [[ $2 == t2 ]] && { echo '{"state":"live","parent":"t1","labels":{}}'; exit 0; }
    [[ -e $FAKE/gone ]] && exit 3
    if [[ -e $FAKE/finished ]]; then echo '{"state":"finished","exit_code":null}'; else echo '{"state":"live"}'; fi
    ;;
esac
EOF
cat > "$FAKE/bin/herdr-app" <<'EOF'
#!/usr/bin/env bash
echo "herdr-app $*" >> "$FAKE/calls"
case "$1 $2" in
  "do terminal.keep")
    n=$(( $(cat "$FAKE/keeps" 2>/dev/null || echo 0) + 1 ))
    echo "$n" > "$FAKE/keeps"
    if (( n <= $(cat "$FAKE/keep_misses" 2>/dev/null || echo 0) )); then
      echo '{"error":"no running terminal \"t9\""}'
      exit 1
    fi
    echo '{"pending":true,"terminal":"t9","tab":"tb1"}'
    ;;
  "status ") echo '{"focused_pane":"p0"}' ;;
esac
EOF
chmod +x "$FAKE/bin/hc" "$FAKE/bin/herdr-app"

fail=0
check() {
  local name=$1
  shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fail=1; fi
}
scenario() {
  rm -f "$FAKE"/calls "$FAKE"/reads "$FAKE"/screen.* "$FAKE"/gone "$FAKE"/finished "$FAKE"/nonce "$FAKE"/err "$FAKE"/keeps "$FAKE"/keep_misses
  : > "$FAKE/calls"
}
screen() { cat > "$FAKE/screen.$1"; }
run() {
  out=$(HC_TERMINAL_ID=${HC_ID-t1} VISIVEL_POLL=0 PATH=$FAKE/bin:$PATH \
    timeout 10 "$visivel" "$@" 2> "$FAKE/err")
  rc=$?
}
called() { grep -qF -- "$1" "$FAKE/calls"; }
not_called() { ! called "$1"; }
times_called() { [[ $(grep -cF -- "$2" "$FAKE/calls") == "$1" ]]; }
eq() { [[ $1 == "$2" ]]; }
keep='herdr-app do terminal.keep {"terminal":"t9","place":"tab"}'
rename='herdr-app do tab.rename {"id":"tb1","name":"make build"}'
refocus='herdr-app do pane.focus {"pane":"p0"}'

scenario
screen 1 <<'EOF'
out line

[visivel:@N@:exit:0]
EOF
run -- make build
check "success prints the command output" eq "$out" "out line"
check "success exits 0" eq "$rc" 0
check "success removes the terminal" called "hc rm t9"
check "every run opens a tab" called "$keep"
check "the tab is named after the command" called "$rename"
check "a waited run leaves the keyboard in the tab" not_called "$refocus"
first_keep=$(grep -nF -- "$keep" "$FAKE/calls" | head -1 | cut -d: -f1)
first_read=$(grep -n '^hc read' "$FAKE/calls" | head -1 | cut -d: -f1)
check "the tab opens before the first read" test "${first_keep:-99}" -lt "${first_read:-0}"
check "the child is labelled run" called "--label visivel=run"
first_space=$(grep -nF -- 'herdr-app do space.select {"id":"sp1"}' "$FAKE/calls" | head -1 | cut -d: -f1)
check "the tab opens in the agent's space" test "${first_space:-99}" -lt "${first_keep:-0}"

scenario
screen 1 <<'EOF'

[visivel:@N@:exit:0]
EOF
HC_ID=t2 run -- make build
check "a sub-agent's tab opens in its parent's space" called 'herdr-app do space.select {"id":"sp1"}'

scenario
screen 1 <<'EOF'
boom

[visivel:@N@:exit:3]
Failed (exit 3). Press Enter to close.
EOF
run -- make build
check "failure prints the command output" eq "$out" "boom"
check "failure exits with the command's code" eq "$rc" 3
check "failure leaves the terminal for the owner" not_called "hc rm t9"
check "failure does not kill the terminal" not_called "hc kill t9"

scenario
screen 1 <<'EOF'
step 1
EOF
screen 4 <<'EOF'
step 1
step 2

[visivel:@N@:exit:0]
EOF
run -- make build
check "slow command is waited for" eq "$rc" 0
check "slow command output is complete" eq "$out" $'step 1\nstep 2'

scenario
screen 1 <<'EOF'
[visivel:1234:exit:0]
after
EOF
screen 2 <<'EOF'
[visivel:1234:exit:0]
after

[visivel:@N@:exit:3]
EOF
run -- cat old-visivel-log
check "another run's end marker in the output does not end the wait" eq "$rc" 3
check "another run's end marker stays in the output" eq "$out" $'[visivel:1234:exit:0]\nafter'
check "another run's end marker does not remove the terminal" not_called "hc rm t9"

scenario
{ seq 1 40; printf '\n[visivel:@N@:exit:0]\n'; } | screen 1
run -- seq 1 40
check "output scrolled above the screen is still printed" eq "$out" "$(seq 1 40)"

scenario
echo 2 > "$FAKE/keep_misses"
screen 1 <<'EOF'

[visivel:@N@:exit:0]
EOF
run -- make build
check "a terminal the app doesn't know yet still gets its tab" times_called 3 "$keep"
check "a late tab still exits 0" eq "$rc" 0

scenario
echo 99 > "$FAKE/keep_misses"
run -- make build
check "no tab means failure" eq "$rc" 1
check "no tab removes the terminal" called "hc rm t9"
check "no tab gives the keyboard back" called "$refocus"
check "no tab does not wait" not_called "hc read"

scenario
screen 1 <<'EOF'
running
EOF
HC_TERMINAL_ID=t1 VISIVEL_POLL=0 PATH=$FAKE/bin:$PATH timeout -s TERM 1 "$visivel" -- sleep 100 > /dev/null 2>&1
check "a stopped wait removes the terminal" called "hc rm t9"

scenario
screen 1 <<'EOF'

[visivel:@N@:exit:0]
EOF
run -- bash -c $'echo one\necho two'
check "a multi-line command names the tab by its first line" called 'herdr-app do tab.rename {"id":"tb1","name":"bash -c echo one"}'

scenario
run --ask -- true
check "--ask is rejected" eq "$rc" 2

scenario
screen 1 <<'EOF'

[visivel:@N@:exit:0]
EOF
run -- printf %s 'a b' '$HOME'
check "arguments reach the child unchanged" called '-- printf %s a\ b \$HOME'
check "the child does not type notes into the agent" called "hc run --bg --json --no-notify"

scenario
run --bg -- npm run dev
check "--bg opens a tab" called 'herdr-app do terminal.keep {"terminal":"t9","place":"tab"}'
check "--bg gives the keyboard back" called "$refocus"
check "--bg tells the child not to report blocked" called "--bg -- npm run dev"
check "--bg prints the terminal address" eq "$out" "t9"
check "--bg exits 0" eq "$rc" 0
check "--bg does not wait" not_called "hc read"
check "--bg does not remove" not_called "hc rm"

scenario
screen 1 <<'EOF'
half way
EOF
touch "$FAKE/gone"
run -- make build
check "terminal closed mid-run exits 1" eq "$rc" 1
check "terminal closed mid-run names it on stderr" grep -q t9 "$FAKE/err"

scenario
screen 1 <<'EOF'
half way
EOF
touch "$FAKE/finished"
run -- make build
check "command killed without finishing exits non-zero" test "$rc" -ne 0 -a "$rc" -ne 124
check "command killed without finishing names the terminal on stderr" grep -q t9 "$FAKE/err"
check "command killed without finishing still prints what it wrote" eq "$out" "half way"

scenario
HC_ID='' run -- sh -c 'echo hi; exit 4'
check "outside herdr prints the output" eq "$out" "hi"
check "outside herdr keeps the exit code" eq "$rc" 4
check "outside herdr touches no terminal" test ! -s "$FAKE/calls"

inner=$(VISIVEL_LINGER=0.2 timeout 2 "$visivel" --inner --nonce abc -- sh -c 'echo x' < <(sleep 3))
rc=$?
check "inner success ends with the marker" eq "$(tail -1 <<<"$inner")" "[visivel:abc:exit:0]"
check "inner success ends on its own when nobody collects it" eq "$rc" 0

inner=$("$visivel" --inner --nonce abc -- sh -c 'exit 5' < /dev/null)
rc=$?
check "inner failure prints the marker" grep -qxF "[visivel:abc:exit:5]" <<<"$inner"
check "inner failure exits with the command's code" eq "$rc" 5

scenario
HC_TERMINAL_ID=t7 VISIVEL_POLL=0 PATH=$FAKE/bin:$PATH "$visivel" --inner --nonce abc -- sh -c 'exit 5' < /dev/null > /dev/null
check "inner failure removes its terminal after Enter" called "hc rm t7"

inner=$("$visivel" --inner --nonce abc -- true < /dev/null)
check "inner reports blocked first" eq "${inner:0:22}" $'\033]7501;state=blocked\033\\'

inner=$("$visivel" --inner --nonce abc --bg -- true < /dev/null)
check "inner --bg does not report blocked" eq "${inner:0:1}" $'\n'

exit "$fail"
