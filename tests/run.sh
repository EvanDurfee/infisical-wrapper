#!/usr/bin/env bash
# Tests for bin/infisical. Runs the wrapper in dry-run mode and compares the
# command it would run against the expected one.

set -uo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
wrapper=$here/../bin/infisical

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
        printf 'FAIL: infisical %s\n  want: %s\n  got:  %s\n' "$*" "$want" "$got"
    fi
}

# expect_error ARGS...
expect_error() {
    if "$wrapper" "$@" >/dev/null 2>&1; then
        fail=$((fail + 1))
        printf 'FAIL (expected error): infisical %s\n' "$*"
    else
        pass=$((pass + 1))
    fi
}

# --- update: value from stdin / file ---------------------------------------
expect 'REAL secrets-manager secrets update MYSECRET=@/dev/stdin' \
    secrets-manager secrets update MYSECRET --file -
expect 'REAL secrets-manager secrets update MYSECRET=@/dev/stdin' \
    sm secrets update MYSECRET --file=-
expect 'REAL secrets-manager secrets update MYSECRET=@./key.pem' \
    secrets-manager secrets update --file ./key.pem MYSECRET
expect 'REAL secrets-manager secrets update --log-format=plain --env=prod --path=/api MYSECRET=@/dev/stdin OTHER=x' \
    secrets-manager --log-format plain secrets update MYSECRET --file - --env prod --path /api OTHER=x
expect 'REAL secrets-manager secrets update --log-level=debug --tag=a --tag=b MYSECRET=@/dev/stdin' \
    -l debug sm secrets update --tag a MYSECRET --file - --tag b
expect 'REAL secrets-manager secrets update --silent --telemetry=false MYSECRET=@/dev/stdin' \
    sm secrets update --silent MYSECRET --telemetry=false --file -
expect_error secrets-manager secrets update A B --file -

# --- create: same translation as update ------------------------------------
expect 'REAL secrets-manager secrets create MYSECRET=@/dev/stdin' \
    secrets-manager secrets create MYSECRET --file -
expect 'REAL secrets-manager secrets create --env=prod --tag=a MYSECRET=@./key.pem OTHER=x' \
    sm secrets create --file ./key.pem MYSECRET OTHER=x --env prod --tag a
expect 'REAL secrets-manager secrets create --file=.env' \
    secrets-manager secrets create --file .env
expect 'REAL secrets-manager secrets create MYSECRET --file - --help' \
    secrets-manager secrets create MYSECRET --file - --help
expect_error secrets-manager secrets create A B --file -

# --- --stdin shorthand -----------------------------------------------------
expect 'REAL secrets-manager secrets update MYSECRET=@/dev/stdin' \
    secrets-manager secrets update MYSECRET --stdin
expect 'REAL secrets-manager secrets create --env=prod MYSECRET=@/dev/stdin' \
    sm secrets create --stdin --env prod MYSECRET
expect 'REAL secrets-manager secrets create --file=/dev/stdin' \
    secrets-manager secrets create --stdin
expect 'REAL secrets-manager secrets update A=1' \
    secrets-manager secrets update --stdin=false A=1
expect_error secrets-manager secrets update MYSECRET --stdin --file ./x
expect_error secrets-manager secrets update A B --stdin

# --- set (upsert): same translation ----------------------------------------
expect 'REAL secrets-manager secrets set MYSECRET=@/dev/stdin' \
    sm secrets set MYSECRET --file -
expect 'REAL secrets-manager secrets set --env=prod --type=personal MYSECRET=@/dev/stdin OTHER=x' \
    sm secrets set --stdin MYSECRET OTHER=x --env prod --type personal
expect 'REAL secrets-manager secrets set --output=json MYSECRET=@./key.pem' \
    sm secrets set -o json MYSECRET --file ./key.pem
expect 'REAL secrets-manager secrets set --file=.env' \
    sm secrets set --file .env
expect 'REAL secrets-manager secrets set --file=/dev/stdin' \
    sm secrets set --stdin
expect 'REAL sm secrets set MYSECRET --stdin --help' \
    sm secrets set MYSECRET --stdin --help
expect_error secrets-manager secrets set A B --file -
expect_error secrets-manager secrets set MYSECRET --stdin --file ./x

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
        printf 'FAIL (prompt): infisical %s\n  want line: %s\n  got:\n%s\n' "$*" "$want" "$got"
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
    expect_prompt $'\n' 'infisical: no value entered for A' \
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
        printf 'FAIL (leak, %s): infisical %s\n%s\n' "$1" "${*:2}" "$got"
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

printf '%d passed, %d failed\n' "$pass" "$fail"
((fail == 0))
