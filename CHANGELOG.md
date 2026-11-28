# Changelog

## main (unreleased)

## 0.5.1 (2026-11-28)

### New features

- [#26](https://github.com/bbatsov/super-save/issues/26):
  `super-save-auto-save-when-idle` now respects buffer-local values, so idle
  saving can be disabled per buffer or per mode.
- [#24](https://github.com/bbatsov/super-save/issues/24): Add
  `super-save-in-progress` variable, bound to `t` during auto-save operations.
  Save hook functions can check this to skip expensive processing (e.g., code
  formatters, database syncs) during automatic saves.

### Bug fixes

- [#51](https://github.com/bbatsov/super-save/issues/51): Save the buffer you
  switch away from on buffer and window switches, not the one you switch to.
- [#45](https://github.com/bbatsov/super-save/issues/45): Remove unnecessary
  `save-excursion` in `super-save-buffer` that caused point to jump to the
  beginning of the buffer when `before-save-hook` formatters (e.g.,
  `cider-format-buffer`) replaced buffer content.

## 0.5.0 (2026-03-18)

### New features

- Use `after-focus-change-function` instead of the obsolete `focus-out-hook` for
  detecting frame focus loss.  Controlled by the new `super-save-when-focus-lost`
  option (enabled by default).
- Add a default predicate that checks `verify-visited-file-modtime` to avoid
  overwriting files modified outside Emacs.
- Add a default predicate that checks the parent directory exists before saving,
  to prevent errors when a file's directory has been removed.
- Wrap predicate evaluation in `condition-case` so a broken predicate logs a
  warning instead of disabling all auto-saving.
- Add support for saving `org-src` edit buffers (via `org-edit-src-save`) and
  `edit-indirect` buffers (via `edit-indirect--commit`).  Controlled by
  `super-save-handle-org-src` and `super-save-handle-edit-indirect` (both
  enabled by default).
- Use `window-buffer-change-functions` and `window-selection-change-functions` to
  detect buffer and window switches.  Controlled by the new
  `super-save-when-buffer-switched` option (enabled by default).  This catches all
  buffer switches regardless of how they happen, unlike `super-save-triggers`.

### Bug fixes

- Fix redundant saves in `super-save-focus-change-handler` — previously it called
  `super-save-command` once per unfocused frame instead of once.

### Changes

- Require Emacs 27.1.
- Default `super-save-triggers` to nil, since `super-save-when-buffer-switched`
  now covers all buffer switches via window-system hooks.
- Default `super-save-hook-triggers` to nil, since `super-save-when-focus-lost`
  and `super-save-when-buffer-switched` cover the common triggers.

## 0.4.0 (2023-12-09)

### New features

- Make super-save checks customizable via `super-save-predicates`.
- Introduce defcustom `super-save-max-buffer-size` as a way to avoid auto-saving
  big files.
- Introduce defcustom `super-save-exclude` (a list of regular expressions) as a
  way to filter out certain buffer names from being auto-saved.
- [#43](https://github.com/bbatsov/crux/issues/43): Introduce `super-save-silent`
  to avoid printing messages in the `*Messages*` buffer or in the echo area.
- [#43](https://github.com/bbatsov/crux/issues/43): Introduce
  `super-save-delete-trailing-whitespace` which defaults to `nil` and accepts
  `t` to run `delete-trailing-whitespace` before saving the buffer. This
  variable accepts only the symbol `except-current-line` to delete trailing
  white spaces from all lines except the current one. This can be useful when we
  are in the middle of writing some thing and we add a space at the end, in this
  case, we more likely need the space to stay there instead of deleting it.
- [#44](https://github.com/bbatsov/crux/issues/44) &
  [#20](https://github.com/bbatsov/crux/issues/20): Introduce
  `super-save-all-buffers` to save all modified buffers instead of only the
  current one.

### Changes

- Require Emacs 25.1.

## 0.3.0 (2018-09-29)

### New features

- [#16](https://github.com/bbatsov/crux/issues/16): Make list of hook triggers
  customizable (see `super-save-hook-triggers`).
- [#18](https://github.com/bbatsov/crux/issues/18): Make it possible to disable
  super-save for remote files (see `super-save-remote-files`).

### Changes

- Make `super-save-triggers` a list of symbols (it used to be a list of strings).
- Trigger super-save on `next-buffer` and `previous-buffer`.

## 0.2.0 (2016-02-21)

### New features

- [#3](https://github.com/bbatsov/crux/issues/3): Turn super-save into a global
  minor-mode (`super-save-mode`).
- Add some functionality for auto-saving buffers when Emacs is idle (disabled by
  default).

## 0.1.0 (2016-02-11)

Initial release. Most of super-save was an extraction of a similar functionality I had originally developed for [Emacs Prelude](https://github.com/bbatsov/prelude).
