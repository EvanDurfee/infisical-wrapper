# infisical-wrapper

A bash wrapper around the [Infisical CLI](https://infisical.com/docs/cli/overview)
that adds conveniences the CLI lacks, such as reading secret values from stdin.

## Requirements

- bash 4.4+
- GNU getopt (util-linux)
- the real `infisical` CLI

## Install

Put `bin/` ahead of the real CLI on your `PATH`:

```sh
export PATH="$PWD/bin:$PATH"
```

The wrapper runs the next `infisical` on `PATH` that isn't itself. Set
`INFISICAL_REAL_BIN` to point it at a specific binary instead.

## Features

### Secret values from stdin or a file

```sh
pass show db/password | infisical secrets-manager secrets update DB_PASSWORD --file -
infisical sm secrets create TLS_KEY --file ./key.pem
```

With a single bare secret name (no `=`), `--file` gives that secret's value,
and `-` means stdin. These run, respectively:

```sh
infisical secrets-manager secrets update DB_PASSWORD=@/dev/stdin
infisical secrets-manager secrets create TLS_KEY=@./key.pem
```

`--stdin` is shorthand for `--file=/dev/stdin`, so
`... update DB_PASSWORD --stdin` is the same as `... update DB_PASSWORD --file -`.
A lone `--stdin` (no bare name) reads a .env or YAML file of secrets from stdin.

### Prompting for values

```sh
infisical sm secrets update DB_PASSWORD API_KEY
Value for DB_PASSWORD:
Value for API_KEY:
```

If a bare secret name has no value source (`--file` or `--stdin`) and stdin
is a terminal, you're prompted for each value with echo turned off. Each value
is passed to the CLI as `NAME=@/dev/fd/N` through a pipe. It never appears in
the command line or in `ps`. An empty value aborts.

All of the above works for `secrets-manager secrets create`, `update`, and
`set` (the upsert form).

Without a bare name, `--file` keeps its usual meaning (a .env or YAML file).

## How it works

Commands with a handler are parsed with GNU getopt and rewritten; everything
else, including anything getopt rejects (such as flags the wrapper doesn't
know yet), is passed to the real CLI unchanged.

To add a command, register its flags in `IW_FLAGS`, its path in
`IW_COMMANDS`, and define a handler named `iw_cmd__<path words joined by __>`.

Set `INFISICAL_WRAPPER_DRY_RUN=1` to print the command that would run instead
of running it.

## Tests

```sh
tests/run.sh
```
