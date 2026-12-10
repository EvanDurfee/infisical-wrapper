<!-- Follow the common changelog standard -->

## [Unreleased]

### Changed

- **Breaking:** the wrapper is now `bin/infisical-wrapper` and no longer
  shadows the real `infisical` on `PATH`; run `infisical-wrapper` instead (or
  `alias infisical=infisical-wrapper`). Error messages start with
  `infisical-wrapper:`.

### Added

- `infisical-wrapper completion SHELL` prints the CLI's completion script
  registered for `infisical-wrapper`.
- Tab completion of secret, folder, environment, project and profile names,
  folder paths, and fixed flag values (formats, `--type`, log options) for
  `secrets-manager` commands, through the CLI's `__complete` protocol.
  When a `.infisical.yaml` sets the domain a lookup's requests and
  credentials go to, the CLI's warning is printed to the terminal.
- In bash, zsh and fish, tab completion of the command after `run ... --`
  uses that command's own completion.
- A secret value read from stdin (`NAME --stdin`, `NAME --file -`) loses its
  final newline, so `echo value | infisical-wrapper sm secrets update NAME --stdin`
  stores `value`. The new `--keep-newline` flag keeps it. Files named by path
  are stored unchanged.
- `--help` for `secrets-manager secrets create`, `update` and `set` adds a
  "Wrapper Flags" section describing `--stdin`, `--keep-newline`, `--file`
  with a secret name, and prompting.

### Fixed

- Two copies of the wrapper on `PATH` (an installed one and a checkout, say)
  no longer run each other forever: copies are never taken for the real CLI,
  and `INFISICAL_REAL_BIN` naming one is an error.
- `--stdin` and `--keep-newline` work alongside flags the wrapper's registry
  lacks, which are now learned from the real CLI's `--help`. A command line
  using them that still doesn't parse gets getopt's error instead of being
  passed on for the CLI to reject `--stdin`.
- With `--file` given more than once, the last one counts, as in the real
  CLI; the wrapper used the first.
- The check for GNU sed no longer accepts a sed that leaves the final newline
  in place.
- `--help=false` no longer shows help on `secrets-manager secrets create`,
  `update` and `set`; as in the real CLI, the last `--help` counts.
- `--file -` without a secret name reads the .env/YAML file from stdin, as a
  lone `--stdin` does, instead of being passed on as a file named `-`.
- When the wrapper strips the final newline from a value read from stdin, the
  real CLI's stdin is `/dev/null`, so the CLI can't read part of the value.
- An empty argument (`infisical-wrapper ""`, or completing after `""` or
  `=VALUE`) no longer fails with "bad array subscript".
