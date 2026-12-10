# infisical-wrapper

A bash wrapper around the [Infisical CLI](https://infisical.com/docs/cli/overview)
that adds conveniences the CLI lacks, such as reading secret values from stdin.

## Warning

I wrote / directed claude to write this wrapper for two purposes, better
security (stdin / prompted secret values instead of args) and better
tab completions. While I've tested it myself and had opus take many
cracks at looking for bugs, it's still a very vibes-based project.

## Requirements

- bash 4.4+
- GNU getopt (util-linux)
- GNU sed (to strip the final newline from values read from stdin)
- the real `infisical` CLI
- jq (for tab completion)

## Install

Put `bin/` on your `PATH`:

```sh
export PATH="$PWD/bin:$PATH"
```

Then run `infisical-wrapper` wherever you would run `infisical`; it takes
the same commands and flags. To keep typing `infisical`, add
`alias infisical=infisical-wrapper` to your shell's startup file.

The wrapper runs the first `infisical` on `PATH` that isn't a copy of the
wrapper (copies are recognized by the marker on line 2 of the script), so an
installed copy and a checkout can both be on `PATH`. Set `INFISICAL_REAL_BIN`
to point it at a specific binary instead.

## Features

### Secret values from stdin or a file

```sh
pass show db/password | infisical-wrapper secrets-manager secrets update DB_PASSWORD --file -
infisical-wrapper sm secrets create TLS_KEY --file ./key.pem
```

With a single bare secret name (no `=`), `--file` gives that secret's value,
and `-` means stdin. These run, respectively:

```sh
infisical secrets-manager secrets update DB_PASSWORD=@/dev/fd/N   # stdin, see below
infisical secrets-manager secrets create TLS_KEY=@./key.pem
```

`--stdin` is shorthand for `--file=/dev/stdin`, so
`... update DB_PASSWORD --stdin` is the same as `... update DB_PASSWORD --file -`.
A lone `--stdin` (no bare name) reads a .env or YAML file of secrets from stdin.

A value read from stdin loses one final newline (`\n` or `\r\n`), the one
`echo` or an editor adds, so `echo s3cret | infisical-wrapper sm secrets
update A --stdin` stores `s3cret`. Only that one newline goes: a value ending in two
keeps one. Pass `--keep-newline` to store stdin exactly as given. The value
streams through `sed` to the CLI on a pipe (`/dev/fd/N`); it isn't written
to disk or held in a variable, so binary data passes through intact.

A file named by path (`--file ./key.pem`) is always stored byte for byte,
final newline included. To strip it from a file, read the file from stdin:
`--stdin <note.txt`.

### Prompting for values

```sh
infisical-wrapper sm secrets update DB_PASSWORD API_KEY
Value for DB_PASSWORD:
Value for API_KEY:
```

If a bare secret name has no value source (`--file` or `--stdin`) and stdin
is a terminal, you're prompted for each value with echo turned off. Each value
is passed to the CLI as `NAME=@/dev/fd/N` through a pipe. It never appears in
the command line or in `ps`. An empty value aborts.

All of the above works for `secrets-manager secrets create`, `update`, and
`set` (the upsert form). Their `--help` shows the CLI's help with a "Wrapper
Flags" section added, describing `--stdin`, `--keep-newline` and the above.

Without a bare name, `--file` keeps its usual meaning (a .env or YAML file);
`--file -` reads that file from stdin, like a lone `--stdin`.

### Tab completion

Load the completion script the wrapper prints:

```sh
source <(infisical-wrapper completion bash)   # or zsh, fish, powershell
```

In zsh, source it after `compinit` (compinit drops completions registered
before it runs), or save it as `_infisical-wrapper` in a directory on
`fpath`.

It is the CLI's own script, registered for `infisical-wrapper` instead of
`infisical`, so it asks `infisical-wrapper __complete ...` for candidates.
For `secrets-manager` commands it adds:

| What                                      | Completes                              |
| ----------------------------------------- | -------------------------------------- |
| `secrets get/update/set/delete NAME...`   | secret names at `--path` in `--env`    |
| `folders get/update/delete NAME`          | folder names at `--path`               |
| `environments get/update/delete SLUG`     | environment slugs                      |
| `projects get/update/delete SLUG`         | project slugs                          |
| `--env`, `-e`                             | environment slugs                      |
| `--path`, `-p`                            | folder paths, one level per TAB        |
| `--projectId`, `--project-slug`           | project IDs / slugs                    |
| `--output`, `-o`; `export --format`       | the formats each command accepts       |
| `--type`                                  | `shared`, `personal`                   |
| `--stdin` (create/update/set)             | the wrapper's own flag                 |

and, for any command, `--profile`, `--log-level`, `--log-format` and
`--log-destination`. Everything else is completed by the CLI.

In bash, zsh and fish, the command after `run ... --` (as in
`infisical-wrapper sm run --env dev -- git checkout ma<TAB>`) is completed by
that command's own completion. In bash this needs the bash-completion
package; without it, only command names are completed, then file names.

Lookups use the `--env`, `--path`, `--projectId`, `--domain`, `--profile`,
`--org` and `--token` already on the command line, so candidates match the
command being typed. Secret names come from `secrets get -o json` piped
straight into jq, which keeps only the names: values are never stored,
printed, or put on a command line. Candidates containing anything but
letters, digits and `_ . : @ % + , -` are dropped, since the shell's
completion script may expand them. A `--token` is passed to lookups as
`INFISICAL_TOKEN` in their environment rather than as an argument. A lookup
never prompts, and gives up after `INFISICAL_WRAPPER_COMPLETION_TIMEOUT`
seconds (default 5).

Lookups run the CLI, which takes the server's domain from a `.infisical.yaml`
in the current directory if it sets one, and sends your credentials there.
When it does, the CLI's warning naming that domain is printed to the terminal
(completion scripts hide stderr), so a TAB in someone else's checkout can't
send them elsewhere unseen.

## How it works

Commands with a handler are parsed with GNU getopt and rewritten; everything
else is passed to the real CLI unchanged.

Flags the wrapper's registry lacks (say, ones a newer CLI added) are learned
from the real CLI's `--help` when needed, so they work alongside the wrapper's
own flags. A command line that still doesn't parse is passed to the CLI
unchanged, for it to report the error, unless it uses `--stdin` or
`--keep-newline`: the CLI would only reject those, so the wrapper reports
getopt's error instead.

To add a command, register its flags in `IW_FLAGS`, its path in
`IW_COMMANDS`, and define a handler named `iw_cmd__<path words joined by __>`.
Flags only the wrapper has also go in `IW_WRAPPER_FLAGS`.

Set `INFISICAL_WRAPPER_DRY_RUN=1` to print the command that would run instead
of running it.

## Tests

```sh
tests/run.sh
```

If the real `infisical` CLI is installed, the tests also check every
registered command's flags (`IW_FLAGS`, `IW_LOCAL_FLAGS`) against its
`--help`, so run them after upgrading the CLI. Set `INFISICAL_TEST_REAL_BIN`
to test against a particular binary; without one the check is skipped.
