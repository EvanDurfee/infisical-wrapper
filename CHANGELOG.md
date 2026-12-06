<!-- Follow the common changelog standard -->

## [Unreleased]

### Added

- Tab completion of secret, folder, environment, project and profile names,
  folder paths, and fixed flag values (formats, `--type`, log options) for
  `secrets-manager` commands, through the CLI's `__complete` protocol.
- A secret value read from stdin (`NAME --stdin`, `NAME --file -`) loses its
  final newline, so `echo value | infisical sm secrets update NAME --stdin`
  stores `value`. The new `--keep-newline` flag keeps it. Files named by path
  are stored unchanged.
