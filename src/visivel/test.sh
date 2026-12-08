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
    cat "$FAKE/screen.$n" 2>/dev/null
    ;;
  get) [[ ! -e $FAKE/gone ]] ;;
esac
EOF
cat > "$FAKE/bin/herdr-app" <<'EOF'
#!/usr/bin/env bash
{ printf '%q ' herdr-app "$@"; echo; } >> "$FAKE/calls"
EOF
chmod +x "$FAKE/bin/hc" "$FAKE/bin/herdr-app"

fail=0
check() {
  local name=$1
  shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; fail=1; fi
}
scenario() {
  rm -f "$FAKE"/calls "$FAKE"/reads "$FAKE"/screen.* "$FAKE"/gone "$FAKE"/err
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
keep='terminal.keep --terminal t9 --place right'

scenario
screen 1 <<'EOF'
out line

[visivel:exit:0]
EOF
run -- make build
check "success prints the command output" eq "$out" "out line"
check "success exits 0" eq "$rc" 0
check "success removes the terminal" called "hc rm t9"
check "success opens no pane" not_called "terminal.keep"

scenario
screen 1 <<'EOF'
boom

[visivel:exit:3]
Failed (exit 3). Press Enter to close.
EOF
run -- make build
check "failure prints the command output" eq "$out" "boom"
check "failure exits with the command's code" eq "$rc" 3
check "failure leaves the terminal for the owner" not_called "hc rm t9"
check "failure does not kill the terminal" not_called "hc kill t9"

scenario
screen 1 <<'EOF'
[sudo] password for x:
EOF
screen 4 <<'EOF'
[sudo] password for x:
done

[visivel:exit:0]
EOF
run -- sudo true
check "password prompt promotes to a pane exactly once" times_called 1 "$keep"
check "password prompt run still exits 0" eq "$rc" 0

scenario
screen 1 <<'EOF'
test password reset ... ok
more
EOF
screen 2 <<'EOF'
test password reset ... ok
more

[visivel:exit:0]
EOF
run -- make test
check "the word password mid-output opens no pane" not_called "terminal.keep"

scenario
screen 1 <<'EOF'
step 1
EOF
screen 4 <<'EOF'
step 1
step 2

[visivel:exit:0]
EOF
run -- make build
check "slow command is waited for" eq "$rc" 0
check "slow command output is complete" eq "$out" $'step 1\nstep 2'

scenario
screen 1 <<'EOF'
[visivel:exit:7]
after

[visivel:exit:0]
EOF
run -- cat log
check "last end marker decides the exit code" eq "$rc" 0
check "an earlier marker-like line stays in the output" eq "$out" $'[visivel:exit:7]\nafter'

scenario
screen 1 <<'EOF'

[visivel:exit:0]
EOF
run --ask -- sudo true
first_keep=$(grep -nF -- "$keep" "$FAKE/calls" | head -1 | cut -d: -f1)
first_read=$(grep -n '^hc read' "$FAKE/calls" | head -1 | cut -d: -f1)
check "--ask opens the pane before reading" test "${first_keep:-99}" -lt "${first_read:-0}"
check "--ask tells the child to report blocked" called "--inner --ask --"

scenario
screen 1 <<'EOF'

[visivel:exit:0]
EOF
run -- printf %s 'a b' '$HOME'
check "arguments reach the child unchanged" called '--inner -- printf %s a\ b \$HOME'
check "the child does not type notes into the agent" called "hc run --bg --json --no-notify"

scenario
run --bg -- npm run dev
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
HC_ID='' run -- sh -c 'echo hi; exit 4'
check "outside herdr prints the output" eq "$out" "hi"
check "outside herdr keeps the exit code" eq "$rc" 4
check "outside herdr touches no terminal" test ! -s "$FAKE/calls"

inner=$(timeout 2 "$visivel" --inner -- sh -c 'echo x' < <(sleep 3))
rc=$?
check "inner success ends with the marker" eq "$(tail -1 <<<"$inner")" "[visivel:exit:0]"
check "inner success does not wait for Enter" eq "$rc" 0

inner=$("$visivel" --inner -- sh -c 'exit 5' < /dev/null)
rc=$?
check "inner failure prints the marker" grep -qxF "[visivel:exit:5]" <<<"$inner"
check "inner failure exits with the command's code" eq "$rc" 5

scenario
HC_TERMINAL_ID=t7 VISIVEL_POLL=0 PATH=$FAKE/bin:$PATH "$visivel" --inner -- sh -c 'exit 5' < /dev/null > /dev/null
check "inner failure removes its terminal after Enter" called "hc rm t7"

inner=$("$visivel" --inner --ask -- true < /dev/null)
check "inner --ask reports blocked first" eq "${inner:0:22}" $'\033]7501;state=blocked\033\\'

exit "$fail"
