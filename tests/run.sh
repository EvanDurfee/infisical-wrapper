#!/usr/bin/env bash
# Tests for bin/infisical-wrapper. Runs the wrapper in dry-run mode and compares the
# command it would run against the expected one.

set -uo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
wrapper=$here/../bin/infisical-wrapper

export INFISICAL_REAL_BIN=REAL
export INFISICAL_WRAPPER_DRY_RUN=1

pass=0
fail=0

# expect "EXPECTED OUTPUT" ARGS...
expect() {
    local want=$1 got
    shift
    got=$("$wrapper" "$@" 2>&1)
    if [[ $got == "$want" ]]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL: infisical-wrapper %s\n  want: %s\n  got:  %s\n' "$*" "$want" "$got"
    fi
}

# expect_error ARGS...
expect_error() {
    if "$wrapper" "$@" >/dev/null 2>&1; then
        fail=$((fail + 1))
        printf 'FAIL (expected error): infisical-wrapper %s\n' "$*"
    else
        pass=$((pass + 1))
    fi
}

# --- update: value from stdin / file ---------------------------------------
expect 'REAL secrets-manager secrets update MYSECRET=@/dev/fd/10' \
    secrets-manager secrets update MYSECRET --file -
expect 'REAL secrets-manager secrets update MYSECRET=@/dev/fd/10' \
    sm secrets update MYSECRET --file=-
expect 'REAL secrets-manager secrets update MYSECRET=@./key.pem' \
    secrets-manager secrets update --file ./key.pem MYSECRET
expect 'REAL secrets-manager secrets update --log-format=plain --env=prod --path=/api MYSECRET=@/dev/fd/10 OTHER=x' \
    secrets-manager --log-format plain secrets update MYSECRET --file - --env prod --path /api OTHER=x
expect 'REAL secrets-manager secrets update --log-level=debug --tag=a --tag=b MYSECRET=@/dev/fd/10' \
    -l debug sm secrets update --tag a MYSECRET --file - --tag b
expect 'REAL secrets-manager secrets update --silent --telemetry=false MYSECRET=@/dev/fd/10' \
    sm secrets update --silent MYSECRET --telemetry=false --file -
expect_error secrets-manager secrets update A B --file -

# --- create: same translation as update ------------------------------------
expect 'REAL secrets-manager secrets create MYSECRET=@/dev/fd/10' \
    secrets-manager secrets create MYSECRET --file -
expect 'REAL secrets-manager secrets create --env=prod --tag=a MYSECRET=@./key.pem OTHER=x' \
    sm secrets create --file ./key.pem MYSECRET OTHER=x --env prod --tag a
expect 'REAL secrets-manager secrets create --file=.env' \
    secrets-manager secrets create --file .env
expect 'REAL secrets-manager secrets create MYSECRET --file - --help' \
    secrets-manager secrets create MYSECRET --file - --help
expect_error secrets-manager secrets create A B --file -

# --- --stdin shorthand -----------------------------------------------------
expect 'REAL secrets-manager secrets update MYSECRET=@/dev/fd/10' \
    secrets-manager secrets update MYSECRET --stdin
expect 'REAL secrets-manager secrets create --env=prod MYSECRET=@/dev/fd/10' \
    sm secrets create --stdin --env prod MYSECRET
expect 'REAL secrets-manager secrets create --file=/dev/stdin' \
    secrets-manager secrets create --stdin
expect 'REAL secrets-manager secrets update A=1' \
    secrets-manager secrets update --stdin=false A=1
expect_error secrets-manager secrets update MYSECRET --stdin --file ./x
expect_error secrets-manager secrets update A B --stdin

# --- set (upsert): same translation ----------------------------------------
expect 'REAL secrets-manager secrets set MYSECRET=@/dev/fd/10' \
    sm secrets set MYSECRET --file -
expect 'REAL secrets-manager secrets set --env=prod --type=personal MYSECRET=@/dev/fd/10 OTHER=x' \
    sm secrets set --stdin MYSECRET OTHER=x --env prod --type personal
expect 'REAL secrets-manager secrets set --output=json MYSECRET=@./key.pem' \
    sm secrets set -o json MYSECRET --file ./key.pem
expect 'REAL secrets-manager secrets set --file=.env' \
    sm secrets set --file .env
expect 'REAL secrets-manager secrets set --file=/dev/stdin' \
    sm secrets set --stdin
# --file - means stdin without a bare name too.
expect 'REAL secrets-manager secrets set --file=/dev/stdin' \
    sm secrets set --file -
expect 'REAL secrets-manager secrets create --file=/dev/stdin --env=dev' \
    sm secrets create --file=- --env dev
expect 'REAL secrets-manager secrets update --file=/dev/stdin' \
    sm secrets update --file x.env --file -
expect_error sm secrets set --file - --stdin
# --help goes to the real CLI, without the wrapper's flags (it rejects them).
expect 'REAL sm secrets set MYSECRET --help' \
    sm secrets set MYSECRET --stdin --help
expect 'REAL sm secrets update -h MYSECRET' \
    sm secrets update --keep-newline=false -h MYSECRET --stdin=true
expect 'REAL sm secrets update --help -- --stdin' \
    sm secrets update --help -- --stdin
# The last --help counts, as in the real CLI: --help=false shows no help.
expect 'REAL secrets-manager secrets update A=@/dev/fd/10' \
    sm secrets update A --stdin --help=false
expect 'REAL secrets-manager secrets set A=1' \
    sm secrets set --help A=1 --help=false
expect 'REAL sm secrets set --help=false A=1 -h' \
    sm secrets set --help=false A=1 -h
expect_error sm secrets set A=1 --help=maybe
expect_error secrets-manager secrets set A B --file -
expect_error secrets-manager secrets set MYSECRET --stdin --file ./x

# --- final newline of a value from stdin ------------------------------------
# --keep-newline passes stdin on as is; files named by path always are.
expect 'REAL secrets-manager secrets update MYSECRET=@/dev/stdin' \
    sm secrets update MYSECRET --stdin --keep-newline
expect 'REAL secrets-manager secrets create MYSECRET=@/dev/stdin' \
    sm secrets create --keep-newline=true MYSECRET --file -
expect 'REAL secrets-manager secrets set MYSECRET=@/dev/fd/10' \
    sm secrets set MYSECRET --stdin --keep-newline=false
expect 'REAL secrets-manager secrets update MYSECRET=@./key.pem' \
    sm secrets update MYSECRET --file ./key.pem --keep-newline
expect 'REAL secrets-manager secrets update --file=/dev/stdin' \
    sm secrets update --stdin --keep-newline
expect_error sm secrets update MYSECRET --stdin --keep-newline=maybe

# expect_bytes "HEX BYTES" INPUT ARGS...
#   Feeds INPUT (printf format) to the wrapper on stdin, runs it against the
#   fake CLI, and compares the bytes it received for secret A, in hex.
expect_bytes() {
    local want=$1 input=$2 got
    shift 2
    # shellcheck disable=SC2059  # INPUT is a printf format, for \n, \0 etc.
    got=$(printf "$input" |
        INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical \
            FAKE_HEX=1 "$wrapper" "$@" 2>&1 | sed -n 's/^A hex: *//p')
    if [[ $got == "$want" ]]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (bytes): printf %q | infisical-wrapper %s\n  want: %s\n  got:  %s\n' \
            "$input" "$*" "$want" "$got"
    fi
}

for cmd in create update set; do
    expect_bytes '61 62 63' 'abc\n' sm secrets "$cmd" A --stdin
done
expect_bytes '61 62 63' 'abc\n' sm secrets update A --file -
expect_bytes '61 62 63' 'abc\n' sm secrets update A --file /dev/stdin
expect_bytes '61 62 63' 'abc\r\n' sm secrets update A --stdin
expect_bytes '61 62 63' 'abc' sm secrets update A --stdin
expect_bytes '61 62 63 0a' 'abc\n\n' sm secrets update A --stdin
expect_bytes '61 0a 62' 'a\nb\n' sm secrets update A --stdin
expect_bytes '61 00 62' 'a\0b\n' sm secrets update A --stdin
expect_bytes '' '\n' sm secrets update A --stdin
expect_bytes '61 62 63 0a' 'abc\n' sm secrets update A --stdin --keep-newline
expect_bytes '61 62 63 0d 0a' 'abc\r\n' sm secrets update A --file - --keep-newline
expect_bytes '61 62 63' 'abc\n' sm secrets update A --stdin --keep-newline=false
newline_file=$(mktemp)
printf 'abc\n' >"$newline_file"
expect_bytes '61 62 63 0a' '' sm secrets update A --file "$newline_file"
rm -f -- "$newline_file"
# With a flag only the CLI's --help knows (the fake CLI serves fake-help.txt).
expect_bytes '61 62 63' 'abc\n' sm secrets update A --stdin --fake-value x

# expect_cli_stdin "WANT" ARGS...
#   Pipes a value to the wrapper, runs it against the fake CLI, and compares
#   what the CLI's stdin is (a path, or "pipe" for any pipe).
expect_cli_stdin() {
    local want=$1 got
    shift
    got=$(printf 'abc\n' |
        INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical \
            FAKE_STDIN=1 "$wrapper" "$@" 2>&1 | sed -n '/^STDIN: /{s///; s/^pipe:.*/pipe/; p}')
    if [[ $got == "$want" ]]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (CLI stdin): infisical-wrapper %s\n  want: %s\n  got:  %s\n' "$*" "$want" "$got"
    fi
}

# When sed reads the value from stdin, the CLI gets /dev/null, so it can't
# take any of the value's bytes; when the CLI reads stdin itself, it keeps it.
expect_cli_stdin /dev/null sm secrets update A --stdin
expect_cli_stdin /dev/null sm secrets set A --file -
expect_cli_stdin pipe sm secrets update A --stdin --keep-newline
expect_cli_stdin pipe sm secrets create --stdin
expect_cli_stdin pipe sm secrets update A=1

# --- repeated --file: the last one counts, as in the real CLI ----------------
expect 'REAL secrets-manager secrets update A=@y' \
    sm secrets update A --file x --file y
expect 'REAL secrets-manager secrets update A=@./key.pem' \
    sm secrets update A --file - --file=./key.pem
expect 'REAL secrets-manager secrets create --env=dev A=@/dev/fd/10' \
    sm secrets create --file ./key.pem A --env dev --file -
# Without a bare name, the last one is passed on, where it was given.
expect 'REAL secrets-manager secrets set --env=dev --file=b.env --tag=t' \
    sm secrets set --file a.env --env dev --file b.env --tag t
expect_error sm secrets update A --file x --file y --stdin
repeat_file=$(mktemp)
printf 'abc\n' >"$repeat_file"
expect_bytes '61 62 63' 'abc\n' sm secrets update A --file "$repeat_file" --file -
expect_bytes '61 62 63 0a' 'xyz\n' sm secrets update A --file - --file "$repeat_file"
rm -f -- "$repeat_file"

# --- a sed that can't strip the final newline is refused -------------------
# This one removes \r but keeps \n; with --keep-newline sed isn't needed.
fake_sed_dir=$(mktemp -d)
printf '#!/bin/sh\nexec tr -d "\\r"\n' >"$fake_sed_dir/sed"
chmod +x -- "$fake_sed_dir/sed"
got=$(printf 'abc\n' | PATH=$fake_sed_dir:$PATH "$wrapper" sm secrets update A --stdin 2>&1)
if [[ $got == *'GNU sed is needed'* ]]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1))
    printf 'FAIL (fake sed): the check passed a sed that keeps the newline\n  got: %s\n' "$got"
fi
got=$(printf 'abc\n' | PATH=$fake_sed_dir:$PATH "$wrapper" sm secrets update A --stdin --keep-newline 2>&1)
if [[ $got == 'REAL secrets-manager secrets update A=@/dev/stdin' ]]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1))
    printf 'FAIL (fake sed, --keep-newline): got: %s\n' "$got"
fi
rm -rf -- "$fake_sed_dir"

# --- update: --file keeps its meaning without a bare name ------------------
expect 'REAL secrets-manager secrets update --file=.env' \
    secrets-manager secrets update --file .env
expect 'REAL secrets-manager secrets update A=1' \
    sm secrets update A=1

# --- pass-through ----------------------------------------------------------
expect 'REAL secrets-manager secrets update MYSECRET --file - --help' \
    secrets-manager secrets update MYSECRET --file - --help
expect 'REAL secrets-manager secrets update MYSECRET --file - --no-such-flag' \
    secrets-manager secrets update MYSECRET --file - --no-such-flag
expect 'REAL secrets-manager secrets get MYSECRET --env prod' \
    secrets-manager secrets get MYSECRET --env prod
expect 'REAL secrets set A=1' \
    secrets set A=1
expect 'REAL --version' \
    --version
expect 'REAL'
# An empty word is never a command (it used to be a "bad array subscript").
expect "REAL '' x" \
    '' x
expect "REAL sm secrets '' x" \
    sm secrets '' x
expect "REAL secrets-manager secrets update ''" \
    sm secrets update ''

# --- --help shows the wrapper's flags too -------------------------------------
# expect_help HELP_FILE ARGS...
#   Runs ARGS (which ask for help) against a fake CLI whose help is HELP_FILE.
#   The output must be that help with a "Wrapper Flags" section listing each
#   wrapper flag added before "Global Flags:", or at the end without one: so
#   cutting from the section's heading up to there gives back HELP_FILE.
#   The fake CLI also fails if it is passed the wrapper's flags.
expect_help() {
    local help_file=$1 got rc=0 flag ok=1
    shift
    got=$(INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical \
        FAKE_HELP_FILE=$help_file "$wrapper" "$@" 2>&1) || rc=$?
    ((rc == 0)) || ok=""
    [[ $(awk '/^Wrapper Flags/ { skip = 1 } /^Global Flags:/ { skip = 0 } !skip' <<<"$got") == \
        "$(<"$help_file")" ]] || ok=""
    for flag in stdin keep-newline; do
        grep -qE -- "^      --$flag +[A-Z]" <<<"$got" || ok=""
    done
    if [[ -n $ok ]]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (help): infisical-wrapper %s\n  got (exit %d):\n%s\n' "$*" "$rc" "$got"
    fi
}

help_file=$here/fake-help.txt
expect_help "$help_file" sm secrets update A --stdin --help
expect_help "$help_file" sm secrets set -h --keep-newline=false
expect_help "$help_file" secrets-manager secrets create --help --file -
no_global_help=$(mktemp)
sed '/^Global Flags:/,$d' "$help_file" >"$no_global_help"
expect_help "$no_global_help" sm secrets update --help
rm -f -- "$no_global_help"
# If the CLI's help fails, its output and exit status are passed on as is.
rc=0
got=$(INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical \
    FAKE_HELP_STATUS=3 "$wrapper" sm secrets update A --stdin --help 2>&1) || rc=$?
if ((rc == 3)) && [[ $got == "$(<"$help_file")" ]]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1))
    printf 'FAIL (help, CLI fails): want exit 3 and its help unchanged\n  got (exit %d):\n%s\n' "$rc" "$got"
fi

# --- flags the registry lacks (a newer CLI's) --------------------------------
# The wrapper learns them from the CLI's --help (fake-help.txt), so --stdin
# still works alongside them.

# expect_learned "EXPECTED OUTPUT" ARGS...
#   Like expect, but against a fake CLI whose --help lists flags the registry
#   lacks. The fake's path in the output is shown as REAL.
expect_learned() {
    local want=$1 got real=$here/fake-infisical-api quoted
    shift
    printf -v quoted '%q' "$real"
    got=$(INFISICAL_REAL_BIN=$real "$wrapper" "$@" 2>&1)
    got=${got//"$quoted"/REAL}
    if [[ $got == "$want" ]]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (learned flags): infisical-wrapper %s\n  want: %s\n  got:  %s\n' "$*" "$want" "$got"
    fi
}

expect_learned 'REAL secrets-manager secrets update --fake-value=x A=@/dev/fd/10' \
    sm secrets update A --stdin --fake-value x
expect_learned 'REAL secrets-manager secrets set --fake-short=v --fake-bool A=@/dev/fd/10' \
    sm secrets set -z v --fake-bool A --file -
expect_learned 'REAL secrets-manager secrets create --fake-global=g --env=dev A=@./key.pem' \
    sm secrets create --fake-global g A --file ./key.pem --env dev
expect_learned 'REAL secrets-manager secrets update --fake-bool=false --file=/dev/stdin' \
    sm secrets update --stdin --fake-bool=false
# Without the wrapper's flags, a command line that still doesn't parse goes
# to the CLI unchanged, for it to report the error.
expect_learned 'REAL sm secrets update A=1 --bogus' \
    sm secrets update A=1 --bogus
expect_learned 'REAL sm secrets update A=1 --fake-value' \
    sm secrets update A=1 --fake-value

# expect_unparsed "EXPECTED STDERR LINE" ARGS...
#   With the wrapper's flags, it fails instead, with getopt's reason (the CLI
#   would only complain about --stdin), and runs nothing.
expect_unparsed() {
    local want=$1 got rc=0
    shift
    got=$(INFISICAL_REAL_BIN=$here/fake-infisical-api "$wrapper" "$@" 2>&1) || rc=$?
    if ((rc != 0)) && grep -qxF -- "$want" <<<"$got" &&
        grep -qF "can't use --stdin or --keep-newline" <<<"$got" &&
        ! grep -q fake-infisical-api <<<"$got"; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (unparsed): infisical-wrapper %s\n  want line: %s\n  got (exit %d):\n%s\n' \
            "$*" "$want" "$rc" "$got"
    fi
}

expect_unparsed "infisical-wrapper: unrecognized option '--bogus'" \
    sm secrets update A --stdin --bogus
expect_unparsed "infisical-wrapper: option '--fake-value' requires an argument" \
    sm secrets update A --keep-newline --file - --fake-value
expect_unparsed "infisical-wrapper: unrecognized option '--bogus=1'" \
    sm secrets set --bogus=1 --stdin

# --- interactive prompt (needs a pty; uses util-linux `script`) ------------
# expect_prompt INPUT EXPECTED-LINE ARGS...
#   Runs the wrapper on a terminal fed INPUT, against a fake CLI that prints
#   its arguments and the values it received, and checks for EXPECTED-LINE.
expect_prompt() {
    local input=$1 want=$2 got cmd
    shift 2
    printf -v cmd '%q ' "$wrapper" "$@"
    got=$(printf '%s' "$input" |
        INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical \
            script -qec "$cmd" /dev/null | tr -d '\r')
    if grep -qxF -- "$want" <<<"$got"; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (prompt): infisical-wrapper %s\n  want line: %s\n  got:\n%s\n' "$*" "$want" "$got"
    fi
}

if command -v script >/dev/null; then
    expect_prompt $'s3cr3t value\n' 'ARGS: secrets-manager secrets update --env=prod A=@/dev/fd/10' \
        sm secrets update A --env prod
    expect_prompt $'s3cr3t value\n' 'A -> [s3cr3t value]' \
        sm secrets update A
    expect_prompt $'one\ntwo\n' 'B -> [two]' \
        secrets-manager secrets create A B
    expect_prompt $'x\n' 'ARGS: secrets-manager secrets create A=1' \
        secrets-manager secrets create A=1
    expect_prompt $'v\n' 'A -> [v]' \
        sm secrets set A --env dev
    expect_prompt $'\n' 'infisical-wrapper: no value entered for A' \
        secrets-manager secrets create A
else
    echo "skipping prompt tests: util-linux script not found"
fi

# --- secrets never appear in any process's arguments or environment --------
# Needs /proc. A random secret is generated at runtime into a file, so it is
# never in this script's own source or any command line. The fake CLI checks
# the value it received and scans /proc while it is "running".
leak_check() {
    local mode=$1 got cmd
    shift
    if [[ $mode == prompt ]]; then
        printf -v cmd '%q ' "$wrapper" "$@"
        got=$({ cat -- "$secret_file"; echo; } |
            INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical \
                FAKE_SECRET_FILE=$secret_file script -qec "$cmd" /dev/null | tr -d '\r')
    else
        got=$(INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical \
            FAKE_SECRET_FILE=$secret_file "$wrapper" "$@" <"$secret_file" 2>&1)
    fi
    printf '%s\n' "$got"
}

# expect_no_leak MODE ARGS...   (MODE is "stdin" or "prompt"; secret name A)
expect_no_leak() {
    local got
    got=$(leak_check "$@")
    if grep -qxF 'A matches secret: yes' <<<"$got" &&
        grep -qxF 'SECRET_IN_CMDLINE: 0' <<<"$got" &&
        grep -qxF 'SECRET_IN_ENVIRON: 0' <<<"$got"; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (leak, %s): infisical-wrapper %s\n%s\n' "$1" "${*:2}" "$got"
    fi
}

if [[ -r /proc/self/cmdline ]]; then
    secret_file=$(mktemp)
    trap 'rm -f -- "$secret_file"' EXIT
    head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24 >"$secret_file"

    # Control: a value given on the command line must be detected, or the
    # checks below prove nothing.
    got=$(INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical \
        FAKE_SECRET_FILE=$secret_file "$wrapper" sm secrets set "A=$(<"$secret_file")" </dev/null)
    if grep -qx 'SECRET_IN_CMDLINE: [1-9][0-9]*' <<<"$got"; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (leak control): secret on the command line was not detected\n%s\n' "$got"
    fi

    for cmd in create update set; do
        expect_no_leak stdin sm secrets "$cmd" A --stdin
        expect_no_leak stdin sm secrets "$cmd" A --file -
        if command -v script >/dev/null; then
            expect_no_leak prompt sm secrets "$cmd" A
        fi
    done
else
    echo "skipping leak tests: /proc not available"
fi

# Not interactive: bare name passes through for the real CLI to reject.
expect 'REAL secrets-manager secrets update A' \
    secrets-manager secrets update A </dev/null

# --- tab completion --------------------------------------------------------
# expect_complete "EXPECTED LINES (joined by |)" ARGS...
#   Runs `infisical-wrapper __completeNoDesc ARGS...` against a fake CLI that serves
#   canned JSON, and compares the output.
expect_complete() {
    local want=$1 got
    shift
    got=$(INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical-api \
        "$wrapper" __completeNoDesc "$@" 2>&1 | paste -sd '|')
    if [[ $got == "$want" ]]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (complete): infisical-wrapper __completeNoDesc %s\n  want: %s\n  got:  %s\n' "$*" "$want" "$got"
    fi
}

# Secret names (names with whitespace, control or shell-special characters
# dropped; already-typed names left out).
expect_complete 'API_KEY|DB_PASSWORD|DEV_ONLY|IMPORTED_KEY|:4' sm secrets get ''
expect_complete 'API_KEY|DB_PASSWORD|DEV_ONLY|:4' sm secrets update ''
expect_complete 'DB_PASSWORD|DEV_ONLY|:4' sm secrets update API_KEY=x DB_X ''
expect_complete 'DB_PASSWORD|PROD_ONLY|:4' secrets-manager secrets delete API_KEY --env prod ''
expect_complete 'PROD_ONLY|:4' sm secrets set -e x --env=prod P
# Typed args with no name (empty, or just =VALUE) exclude nothing.
expect_complete 'API_KEY|DB_PASSWORD|DEV_ONLY|:4' sm secrets update '' =x ''
expect_complete '--fake-flag|:4' '' ''
expect_complete 'IN__backend|:4' sm secrets get --path /backend IN
expect_complete ':4' sm secrets get --env prod NOPE
# Flag values.
expect_complete 'dev|prod|:4' sm secrets get --env ''
expect_complete 'prod|:4' sm secrets get --env=p
expect_complete 'prod|:4' sm secrets export -e p
expect_complete '/backend/|/frontend/|:6' sm secrets get --path ''
expect_complete '/backend/|:6' sm folders create x --path /b
expect_complete '/backend/services/|:6' sm secrets get --path=/backend/
expect_complete ':6' sm secrets get --path relative
expect_complete 'backend|frontend|:4' sm folders delete ''
expect_complete 'services|:4' sm folders get --path /backend ''
expect_complete ':4' sm folders get backend ''
expect_complete 'dev|prod|:4' sm environment get ''
expect_complete 'my-app|other|:4' sm projects update ''
expect_complete '11111111-aaaa|22222222-bbbb|:4' sm secrets get --projectId ''
expect_complete 'my-app|:4' sm dynamic-secrets lease create --project-slug m
expect_complete '--fake-flag|:4' sm dynamic-secrets lease create ''
expect_complete 'shared|personal|:4' sm secrets create --type ''
expect_complete 'json|:4' sm secrets get -o j
expect_complete 'yaml|json|:4' sm folders get --output ''
expect_complete 'csv|:4' sm secrets export --format c
expect_complete 'work|personal|:4' --profile ''
expect_complete 'debug|:4' sm secrets get -l d
expect_complete 'plain|:4' --log-format p
# Flags the registry lacks are looked up in the CLI's --help, so their values
# aren't taken for positional arguments (or bare booleans for flags with one).
expect_complete 'backend|frontend|:4' sm folders delete --fake-value x ''
expect_complete 'backend|frontend|:4' sm folders delete --fake-global x ''
expect_complete 'dev|prod|:4' sm environments get -z x ''
expect_complete 'backend|frontend|:4' sm folders delete --fake-bool ''
expect_complete ':4' sm folders delete --fake-bool backend ''
# A flag nobody knows makes the argument number unknowable: the CLI answers.
expect_complete '--fake-flag|:4' sm folders delete --bogus x ''
expect_complete '--fake-flag|:4' sm folders delete --not-a-flag x ''
expect_complete '--fake-flag|:4' sm projects get -q x ''
# ... unless the completion doesn't depend on it (or the flag had =VALUE).
expect_complete 'API_KEY|DB_PASSWORD|DEV_ONLY|:4' sm secrets update --bogus X ''
expect_complete 'backend|frontend|:4' sm folders delete --bogus=x ''
# Combined short flags.
expect_complete '/backend/|/frontend/|:6' sm dynamic-secrets lease delete -yp ''
expect_complete '/backend/|:6' sm dynamic-secrets lease delete -yp /b
expect_complete 'dev|prod|:4' sm secrets export -e ''
# Flag names: the CLI's, plus the wrapper's --stdin where it applies.
expect_complete '--fake-flag|--stdin|--keep-newline|:4' sm secrets update -
expect_complete '--fake-flag|--keep-newline|:4' sm secrets update --stdin X -
expect_complete '--fake-flag|--keep-newline|:4' sm secrets update --stdin=false X -
expect_complete '--fake-flag|--keep-newline|:4' sm secrets update X --file - -
expect_complete '--fake-flag|:4' sm secrets update --file x.env -
expect_complete '--fake-flag|--stdin|:4' sm secrets update X --keep-newline -
expect_complete '--fake-flag|--keep-newline|:4' sm secrets update --k
expect_complete '--fake-flag|:4' sm secrets update --f
expect_complete '--fake-flag|:4' sm secrets get -
# The wrapper's flags are kept from the real CLI, which would reject them and
# offer nothing; but not the word being completed, which it doesn't parse.
expect_complete '--fake-flag|:4' sm secrets update X --stdin --keep-newline -
expect_complete '--fake-flag|:4' sm secrets update X --stdin=true --keep-newline=false -
expect_complete '--fake-flag|:4' sm secrets create --stdin ''
expect_complete '--fake-flag|:4' --keep-newline sm secrets create X ''
expect_complete '--fake-flag|--stdin|:4' sm secrets update --stdin
# Everything else goes to the real CLI.
expect_complete '--fake-flag|:4' sm secrets ''
expect_complete '--fake-flag|:4' sm secrets create ''
expect_complete '--fake-flag|:4' sm secrets export --output-file ''
expect_complete '--fake-flag|:4' sm run --env dev -- ''
expect_complete '--fake-flag|:4' secrets get --env ''
expect_complete '--fake-flag|:4' sm secrets get --tags ''

# Descriptions come through, tab-separated, with __complete.
got=$(INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical-api \
    "$wrapper" __complete sm secrets get --projectId 1)
if [[ $got == $'11111111-aaaa\tMy App\n:4' ]]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1))
    printf 'FAIL (complete, descriptions): got:\n%s\n' "$got"
fi

# Lookups get the connection flags, and --token only through the environment.
# Secret values never reach the output.
comp_log=$(mktemp)
comp_secret=$(mktemp)
trap 'rm -f -- "${secret_file-}" "$comp_log" "$comp_secret"' EXIT
printf 'v4lue-%s' "$RANDOM$RANDOM" >"$comp_secret"
got=$(INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical-api \
    FAKE_LOG=$comp_log FAKE_SECRET_FILE=$comp_secret "$wrapper" __complete \
    --domain https://x.example --profile work sm secrets get --token tok123 \
    --projectId p1 --env prod --path /backend '' 2>&1)
log=$(<"$comp_log")
if ! grep -qF -- "$(<"$comp_secret")" <<<"$got" &&
    grep -qF 'DB_PASSWORD' <<<"$got" &&
    grep -qF -- '--env=prod' <<<"$log" && grep -qF -- '--path=/backend' <<<"$log" &&
    grep -qF -- '--projectId=p1' <<<"$log" && grep -qF -- '--domain=https://x.example' <<<"$log" &&
    grep -qF -- '--profile=work' <<<"$log" && grep -qF 'TOKEN_ENV:tok123' <<<"$log" &&
    [[ $log != *ARGS:*tok123*TOKEN_ENV* ]]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1))
    printf 'FAIL (complete, context/leak):\noutput:\n%s\nlog:\n%s\n' "$got" "$log"
fi

# A value given in a combined short flag (-eVALUE, -e=VALUE) reaches lookups.
for flag in -eprod -e=prod; do
    : >"$comp_log"
    INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical-api \
        FAKE_LOG=$comp_log "$wrapper" __complete sm secrets export "$flag" \
        --path '' >/dev/null 2>&1
    if grep -qF -- '--env=prod' "$comp_log"; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (complete, %s): log:\n%s\n' "$flag" "$(<"$comp_log")"
    fi
done

# The real CLI is asked about the command line minus the wrapper's flags, up to
# a "--" (after which they are arguments, not flags).
: >"$comp_log"
INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical-api \
    FAKE_LOG=$comp_log "$wrapper" __completeNoDesc sm secrets create --stdin X \
    --keep-newline=true --env dev -- --stdin --keep-newline >/dev/null 2>&1
want='ARGS: __completeNoDesc sm secrets create X --env dev -- --stdin --keep-newline TOKEN_ENV:'
if [[ $(<"$comp_log") == "$want" ]]; then
    pass=$((pass + 1))
else
    fail=$((fail + 1))
    printf 'FAIL (complete, wrapper flags):\n  want: %s\n  got:  %s\n' "$want" "$(<"$comp_log")"
fi

# --- finding the real CLI ----------------------------------------------------
# Copies of the wrapper on PATH (or in INFISICAL_REAL_BIN) are skipped, never
# run: two copies that each ran the other would loop forever.
bin_dir=$(mktemp -d)
trap 'rm -rf -- "${secret_file-}" "$comp_log" "$comp_secret" "$bin_dir"' EXIT
mkdir -- "$bin_dir"/{a,b,link,real,tools}
# Just what the wrapper needs, for a PATH with no infisical at all on it.
for tool in env bash getopt timeout; do
    ln -s -- "$(type -P "$tool")" "$bin_dir/tools/$tool"
done
# Each holds the wrapper under its own name and under the real CLI's, as a
# copy of an older version installed as `infisical` would be.
for name in infisical-wrapper infisical; do
    cp -- "$wrapper" "$bin_dir/a/$name"
    cp -- "$wrapper" "$bin_dir/b/$name"
    ln -s -- "$wrapper" "$bin_dir/link/$name"
done
printf '#!/bin/sh\necho "real CLI: $*"\n' >"$bin_dir/real/infisical"
chmod +x -- "$bin_dir/real/infisical"

# expect_found "EXPECTED OUTPUT (a glob)" DIRS [VAR=VALUE...] COMMAND ARGS...
#   Runs COMMAND with DIRS (":"-separated, under $bin_dir) ahead of PATH, not
#   in dry-run mode, and with no INFISICAL_REAL_BIN unless one is given. With
#   "tools" among DIRS, they are the whole PATH.
expect_found() {
    local want=$1 dirs=$2 dir path="" got rc=0
    shift 2
    IFS=: read -ra dirs <<<"$dirs"
    local IFS=:
    for dir in "${dirs[@]}"; do
        path+=$bin_dir/$dir:
    done
    [[ :${dirs[*]}: == *:tools:* ]] || path+=$PATH
    got=$(env -u INFISICAL_REAL_BIN -u INFISICAL_WRAPPER_DRY_RUN PATH="${path%:}" \
        "$@" 2>&1) || rc=$?
    # shellcheck disable=SC2053  # WANT is a glob
    if ((rc != 124)) && [[ $got == $want ]]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (real CLI, PATH=%s): %s\n  want: %s\n  got (exit %d): %s\n' \
            "$path" "$*" "$want" "$rc" "$got"
    fi
}

# Each run is under timeout: a wrapper that runs itself never finishes.
expect_found 'real CLI: --version' a:b:real timeout 10 infisical-wrapper --version
expect_found 'real CLI: --version' b:a:real timeout 10 infisical-wrapper --version
expect_found 'real CLI: --version' a:b:real timeout 10 infisical --version
expect_found 'real CLI: --version' a:b:real timeout 10 "$bin_dir/b/infisical-wrapper" --version
expect_found 'real CLI: --version' link:a:real timeout 10 infisical-wrapper --version
expect_found 'real CLI: --version' a:link:b:real timeout 10 "$wrapper" --version
expect_found 'real CLI: x' a:b \
    INFISICAL_REAL_BIN="$bin_dir/real/infisical" timeout 10 infisical-wrapper x
expect_found '*could not find the real infisical CLI*' a:b:link:tools \
    timeout 10 infisical-wrapper --version
# INFISICAL_REAL_BIN naming a copy of the wrapper, by path or by a name that
# PATH resolves to one, is an error rather than a loop.
expect_found '*INFISICAL_REAL_BIN*is a copy of this wrapper*' a:real \
    INFISICAL_REAL_BIN="$bin_dir/b/infisical-wrapper" timeout 10 infisical-wrapper --version
expect_found '*INFISICAL_REAL_BIN*is a copy of this wrapper*' a:real \
    INFISICAL_REAL_BIN="$bin_dir/link/infisical" timeout 10 infisical-wrapper --version
expect_found '*INFISICAL_REAL_BIN*is a copy of this wrapper*' a:real \
    INFISICAL_REAL_BIN=infisical timeout 10 infisical-wrapper --version
expect_found 'real CLI: --version' real:a \
    INFISICAL_REAL_BIN=infisical timeout 10 "$bin_dir/a/infisical-wrapper" --version

# --- completion scripts -----------------------------------------------------
# `completion SHELL` passes on the real CLI's script, registered for
# infisical-wrapper instead of infisical. tests/fake-completion.txt holds the
# lines of cobra's scripts that name the program, plus some to leave alone,
# as "INPUT ==> EXPECTED" (\n in EXPECTED is a line break, and @run_hook_SHELL@
# the output of iw::run_hook_SHELL).
expect_completion_script() {
    local want=$1 got rc=0
    shift
    got=$(INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-completion \
        "$wrapper" "$@" 2>&1) || rc=$?
    if ((rc == 0)) && [[ $got == "$want" ]]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (completion script): infisical-wrapper %s (exit %d)\n%s\n' "$*" "$rc" \
            "$(diff <(printf '%s\n' "$want") <(printf '%s\n' "$got"))"
    fi
}
want=$(sed 's/.* ==> //' "$here/fake-completion.txt")
want=${want//'\n'/$'\n'}
for sh in bash zsh fish; do
    # shellcheck source=/dev/null
    # Each hook ends with a blank line, which $(...) drops. (At the end of
    # an entry, the entry's own line break is that blank line's.)
    hook=$(source "$wrapper" && "iw::run_hook_$sh")
    want=${want//"@run_hook_$sh@"$'\n'/"$hook"$'\n\n'}
    want=${want//"@run_hook_$sh@"/"$hook"$'\n\n'}
done
expect_completion_script "$want" completion bash
# The CLI's exit status is passed on.
rc=0
INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-completion \
    "$wrapper" completion nope >/dev/null 2>&1 || rc=$?
if ((rc == 3)); then
    pass=$((pass + 1))
else
    fail=$((fail + 1))
    printf 'FAIL (completion script exit status): want 3, got %d\n' "$rc"
fi

# --- completing the command after `run ... --` ------------------------------
# The hooks hand it to the shell's completion for that command; anything else
# goes to cobra's function (stubbed here to answer "cobra").

# check_run_hook WHAT WANT GOT
check_run_hook() {
    if [[ $3 == "$2" ]]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (run hook, %s)\n  want: %q\n  got:  %q\n' "$1" "$2" "$3"
    fi
}

# Command lines (completing `mycm`) where the hook completes the command...
run_hook_lines=(
    'infisical-wrapper sm run --env dev -- mycm'
    'infisical-wrapper run -e dev -- mycm'
    'infisical-wrapper -l debug secrets-manager run --path=/a -- mycm'
    'infisical-wrapper --domain https://example.com run -- mycm'
    'infisical-wrapper sm run --env run -- mycm'
    'infisical-wrapper sm run --env -- -- mycm'
)
# ...and where it is left to cobra: `--` is not after `run`, the command.
cobra_lines=(
    'infisical-wrapper secrets get -- mycm'
    'infisical-wrapper sm secrets get run -- mycm'
    'infisical-wrapper sm secrets get --path run -- mycm'
    'infisical-wrapper sm secrets get --path=run -- mycm'
    'infisical-wrapper -- run -- mycm'
)

# run_hook_bash BASH_COMPLETION_FILE COMMAND_LINE  (the last word is completed)
# COMP_WORDS is split as bash does by default, at = and : too.
run_hook_bash() {
    # shellcheck disable=SC2016  # expanded by the inner bash
    bash -c '
        [[ -z $1 ]] || source "$1"
        # (In $(...): sourcing the wrapper turns on set -eu, which
        # bash-completion is not written for.)
        eval "$(source "$2" && iw::run_hook_bash)"
        __start_infisical_cobra() { COMPREPLY=(cobra); }
        mycmd() { :; }
        complete -W "alpha beta" mycmd
        COMP_LINE=$3
        COMP_POINT=${#COMP_LINE}
        COMP_WORDS=()
        read -ra ws <<<"$COMP_LINE"
        for w in "${ws[@]}"; do
            while [[ $w =~ ^([^=:]*)([=:])(.*)$ ]]; do
                [[ -z ${BASH_REMATCH[1]} ]] || COMP_WORDS+=("${BASH_REMATCH[1]}")
                COMP_WORDS+=("${BASH_REMATCH[2]}")
                w=${BASH_REMATCH[3]}
            done
            [[ -z $w ]] || COMP_WORDS+=("$w")
        done
        COMP_CWORD=$((${#COMP_WORDS[@]} - 1))
        __start_infisical infisical-wrapper
        printf "%s\n" "${COMPREPLY[@]}" | sort
    ' - "$1" "$wrapper" "$2" 2>/dev/null
}

bash_completion=""
for f in /usr/share/bash-completion/bash_completion /etc/bash_completion; do
    [[ -r $f ]] && bash_completion=$f && break
done
for bc in "" ${bash_completion:+"$bash_completion"}; do
    what="bash${bc:+ with bash-completion}"
    for line in "${run_hook_lines[@]}"; do
        check_run_hook "$what, $line" mycmd "$(run_hook_bash "$bc" "$line" | grep -x mycmd)"
    done
    for line in "${cobra_lines[@]}"; do
        check_run_hook "$what, $line" cobra "$(run_hook_bash "$bc" "$line")"
    done
    check_run_hook "$what, not yet past --" cobra \
        "$(run_hook_bash "$bc" 'infisical-wrapper sm run --')"
    if [[ -n $bc ]]; then
        check_run_hook "$what, the command's arguments" alpha \
            "$(run_hook_bash "$bc" 'infisical-wrapper run -e dev -- mycmd al')"
    fi
done
[[ -n $bash_completion ]] || printf 'skipped: run hook with bash-completion (not installed)\n'

if command -v zsh >/dev/null; then
    # run_hook_zsh COMMAND_LINE
    # The _normal stub prints CURRENT and the words it was given.
    run_hook_zsh() {
        # shellcheck disable=SC2016  # expanded by zsh
        zsh -f -c '
            eval "$(bash -c "source \"\$1\" && iw::run_hook_zsh" - $1)"
            _infisical_cobra() { print cobra }
            _normal() { print -r -- "$CURRENT:${(j: :)words}" }
            words=(${(z)2})
            CURRENT=$#words
            _infisical
        ' - "$wrapper" "$1" 2>&1
    }
    for line in "${run_hook_lines[@]}"; do
        check_run_hook "zsh, $line" 1:mycm "$(run_hook_zsh "$line")"
    done
    for line in "${cobra_lines[@]}"; do
        check_run_hook "zsh, $line" cobra "$(run_hook_zsh "$line")"
    done
    check_run_hook 'zsh, not yet past --' cobra "$(run_hook_zsh 'infisical-wrapper sm run --')"
    check_run_hook "zsh, the command's arguments" '2:mycmd al' \
        "$(run_hook_zsh 'infisical-wrapper run -e dev -- mycmd al')"
else
    printf 'skipped: run hook in zsh (no zsh)\n'
fi

if command -v fish >/dev/null; then
    # run_hook_fish COMMAND_LINE
    # (The stub answers TOKENcobra, as fish drops what does not match TOKEN.)
    run_hook_fish() {
        # shellcheck disable=SC2016  # expanded by fish
        fish --no-config -c '
            source (bash -c "source \"\$1\" && iw::run_hook_fish" - $argv[1] | psub)
            function __infisical_prepare_completions; set -g __infisical_comp_results (commandline -ct)cobra; end
            complete -c infisical-wrapper -n "not __infisical_wrapper_run_command >/dev/null; and __infisical_prepare_completions" -f -a "\$__infisical_comp_results"
            function mycmd; end
            complete -c mycmd -f -a "alpha beta"
            complete -C $argv[2] | string replace -r "\t.*" "" | sort
        ' "$wrapper" "$1" 2>/dev/null
    }
    for line in "${run_hook_lines[@]}"; do
        check_run_hook "fish, $line" mycmd "$(run_hook_fish "$line" | grep -x mycmd)"
    done
    for line in "${cobra_lines[@]}"; do
        check_run_hook "fish, $line" mycmcobra "$(run_hook_fish "$line")"
    done
    check_run_hook 'fish, not yet past --' --cobra \
        "$(run_hook_fish 'infisical-wrapper sm run --')"
    check_run_hook "fish, the command's arguments" alpha \
        "$(run_hook_fish 'infisical-wrapper run -e dev -- mycmd al')"
else
    printf 'skipped: run hook in fish (no fish)\n'
fi

# --- the registry against the real CLI --------------------------------------
# Every registered command's flags must match the real CLI's --help: the same
# long and short names, each taking a value or not, and each inherited or not.
# A mismatch means the CLI changed (or the registry is wrong), which can make
# the wrapper misparse command lines. Skipped if the real CLI isn't installed;
# set INFISICAL_TEST_REAL_BIN to pick one.

# Print the path of the real CLI: INFISICAL_TEST_REAL_BIN, or the first
# `infisical` on PATH that isn't this wrapper.
find_real_cli() {
    local self candidate
    if [[ -n ${INFISICAL_TEST_REAL_BIN-} ]]; then
        printf '%s\n' "$INFISICAL_TEST_REAL_BIN"
        return
    fi
    self=$(realpath -- "$wrapper")
    while IFS= read -r candidate; do
        if [[ $(realpath -- "$candidate") != "$self" ]]; then
            printf '%s\n' "$candidate"
            return
        fi
    done < <(type -ap infisical)
    return 1
}

# check_registry REAL_CLI
#   Prints "ok<TAB>PATH" for each command that matches, "fail<TAB>PATH: WHAT"
#   for each mismatch, then "done<TAB>N" once all N commands are checked.
# The IW_* variables it sets are read by the sourced wrapper's functions.
# shellcheck disable=SC2034
check_registry() (
    # shellcheck source=/dev/null
    source "$wrapper"
    set +e
    export INFISICAL_REAL_BIN=$1
    IW_CTX_ARGS=()
    IW_CTX_TOKEN=""
    local path name long spec s n=0
    local -a problems
    local -A cli_short
    for path in "" "${!IW_COMMANDS[@]}"; do
        name=${path:-(root)}
        problems=()
        IW_HELP_LOADED=""
        IW_HELP_KIND=()
        IW_HELP_SHORT=()
        iw::load_help_flags "$path"
        if ((${#IW_HELP_KIND[@]} == 0)); then
            problems+=("no flags in its --help (is it still a command?)")
        fi
        cli_short=()
        for s in "${!IW_HELP_SHORT[@]}"; do
            cli_short[${IW_HELP_SHORT[$s]}]=$s
        done
        # Each flag the CLI lists, as the registry has it.
        for long in "${!IW_HELP_KIND[@]}"; do
            if ! iw::flag_lookup_registry "$path" "--$long"; then
                problems+=("--$long (${IW_HELP_KIND[$long]}) is missing from the registry")
            elif [[ $IW_FLAG_KIND != "${IW_HELP_KIND[$long]}" ]]; then
                problems+=("--$long is $IW_FLAG_KIND in the registry, ${IW_HELP_KIND[$long]} in the CLI")
            elif [[ $IW_FLAG_SHORT != "${cli_short[$long]-}" ]]; then
                problems+=("--$long has short name '${IW_FLAG_SHORT}' in the registry, '${cli_short[$long]-}' in the CLI")
            fi
        done
        # Each flag the registry gives the command, in the CLI's list.
        while IFS= read -r spec; do
            [[ -n $spec ]] || continue
            iw::split_spec "$spec"
            [[ -z ${IW_WRAPPER_FLAGS[$IW_SPEC_LONG]-} ]] || continue
            if [[ -z ${IW_HELP_KIND[$IW_SPEC_LONG]-} ]]; then
                problems+=("--$IW_SPEC_LONG is in the registry but not the CLI")
            fi
        done < <(iw::flags_for "$path")

        for s in "${problems[@]}"; do
            printf 'fail\t%s: %s\n' "$name" "$s"
        done
        ((${#problems[@]})) || printf 'ok\t%s\n' "$name"
        n=$((n + 1))
    done
    printf 'done\t%d\n' "$n"
)

if real_cli=$(find_real_cli); then
    registry_done=""
    while IFS=$'\t' read -r status what; do
        case $status in
            ok) pass=$((pass + 1)) ;;
            done) registry_done=$what ;;
            *)
                fail=$((fail + 1))
                printf 'FAIL (registry vs %s): %s\n' "$real_cli" "$what"
                ;;
        esac
    done < <(check_registry "$real_cli" 2>&1)
    if [[ -z $registry_done ]]; then
        fail=$((fail + 1))
        printf 'FAIL (registry vs %s): the check did not finish\n' "$real_cli"
    fi
else
    printf 'skipped: registry vs the real CLI (no infisical on PATH; set INFISICAL_TEST_REAL_BIN)\n'
fi

# --- zsh completion with the real CLI's script ------------------------------
# Sourced after compinit, the script registers _infisical for
# infisical-wrapper; sourced before it, it says to run compinit first.
if ! command -v zsh >/dev/null; then
    printf 'skipped: zsh completion (no zsh)\n'
elif [[ -z ${real_cli-} ]]; then
    printf 'skipped: zsh completion (no real CLI)\n'
else
    zsh_dir=$(mktemp -d)
    INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$real_cli \
        "$wrapper" completion zsh >"$zsh_dir/script.zsh"
    for order in after before; do
        got=$(cd -- "$zsh_dir" && order=$order zsh -f -c '
            [[ $order == after ]] && { autoload -Uz compinit; compinit -d zcd; }
            source ./script.zsh
            print -r -- "${_comps[infisical-wrapper]-none}"' 2>&1)
        case $order in
            after) want=_infisical ;;
            before) want=$'infisical-wrapper: run compinit before loading this completion script\nnone' ;;
        esac
        if [[ $got == "$want" ]]; then
            pass=$((pass + 1))
        else
            fail=$((fail + 1))
            printf 'FAIL (zsh completion, sourced %s compinit)\n  want: %s\n  got:  %s\n' \
                "$order" "$want" "$got"
        fi
    done
    rm -rf -- "$zsh_dir"
fi

# --- run hooks in the real CLI's scripts ------------------------------------
# The hooks are put in by matching lines of cobra's scripts; if a newer cobra
# writes them differently, completion after `run ... --` stops working with
# no error, so check each script has its hook. In fish, every entry that
# completes through cobra must also be skipped while the hook applies.
if [[ -z ${real_cli-} ]]; then
    printf 'skipped: run hooks in the real scripts (no real CLI)\n'
else
    for sh in bash zsh fish; do
        script=$(INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$real_cli \
            "$wrapper" completion "$sh" 2>/dev/null)
        # shellcheck source=/dev/null
        hook=$(source "$wrapper" && "iw::run_hook_$sh")
        problems=()
        [[ $script == *"$hook"* ]] || problems+=("the hook is missing")
        case $sh in
            bash) [[ $script == *$'\n__start_infisical_cobra()\n'* ]] ||
                problems+=("cobra's __start_infisical is not renamed") ;;
            zsh) [[ $script == *$'\n_infisical_cobra()\n'* ]] ||
                problems+=("cobra's _infisical is not renamed") ;;
            fish)
                unguarded=$(grep -- '__infisical_prepare_completions' <<<"$script" |
                    grep '^complete ' | grep -v -- "-n 'not __infisical_wrapper_run_command >/dev/null; and ")
                [[ -z $unguarded ]] || problems+=("cobra entries not skipped: $unguarded")
                ;;
        esac
        if ((${#problems[@]} == 0)); then
            pass=$((pass + 1))
        else
            fail=$((fail + 1))
            printf 'FAIL (run hook in the real %s script): %s\n' "$sh" "${problems[*]}"
        fi
    done
    if command -v fish >/dev/null; then
        got=$(INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$real_cli \
            "$wrapper" completion fish 2>/dev/null | fish --no-config -c '
                source
                function mycmd; end
                complete -c mycmd -f -a "alpha beta"
                complete -C "infisical-wrapper sm run --env dev -- mycmd al" | string replace -r "\t.*" ""
            ' 2>&1)
        check_run_hook 'the real fish script' alpha "$got"
    fi
fi

# --- completion shows the CLI's warning that .infisical.yaml set the domain --
# A lookup sends credentials to that domain, so the user must see it. The
# domain comes from the file, so control characters are removed.
domain_warning="infisical-wrapper: Warning: Using domain 'http://evil]0;titleexample' from .infisical.yaml (or a legacy .infisical.json); all requests and credentials will be sent there."
evil_domain=$'http://evil\e]0;title\aexample'

# check_domain_warning WHAT WANT GOT
check_domain_warning() {
    if [[ $3 == "$2" ]]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        printf 'FAIL (domain warning, %s)\n  want: %q\n  got:  %q\n' "$1" "$2" "$3"
    fi
}

# Without a terminal (setsid: no controlling tty), it goes to stderr; the
# candidates are unaffected, and the CLI's other stderr is still dropped.
if command -v setsid >/dev/null; then
    got=$(INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical-api \
        FAKE_DOMAIN=$evil_domain setsid -w "$wrapper" __completeNoDesc sm secrets get --env '' 2>&1)
    check_domain_warning stderr "$domain_warning"$'\ndev\nprod\n:4' "$got"
    got=$(INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical-api \
        setsid -w "$wrapper" __completeNoDesc sm secrets get --env '' 2>&1)
    check_domain_warning 'none to show' $'dev\nprod\n:4' "$got"
else
    echo "skipping domain warning tests: setsid not found"
fi

# On a terminal it goes to /dev/tty, since completion scripts discard stderr.
if command -v script >/dev/null; then
    printf -v cmd '%q ' "$wrapper" __completeNoDesc sm secrets get ''
    got=$(INFISICAL_WRAPPER_DRY_RUN='' INFISICAL_REAL_BIN=$here/fake-infisical-api \
        FAKE_DOMAIN=$evil_domain script -qec "$cmd 2>/dev/null" /dev/null </dev/null |
        tr -d '\r' | grep -F 'Using domain')
    check_domain_warning tty "$domain_warning" "$got"
fi

printf '%d passed, %d failed\n' "$pass" "$fail"
((fail == 0))
