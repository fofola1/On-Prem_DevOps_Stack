# Documentation

This directory contains the project documentation. English is the default and
canonical language; translations mirror the same structure in a language
subdirectory.

## Languages

| Language | Directory | Status |
| --- | --- | --- |
| English (default) | [`en/`](en/README.md) | Current |
| Czech | [`cs/`](cs/README.md) | Full translation |

## Adding a language

1. Copy `docs/en/` to `docs/<language-code>/` using an
   [ISO 639-1](https://en.wikipedia.org/wiki/List_of_ISO_639-1_codes) code
   such as `cs`, `de`, or `fr`.
2. Translate the content and keep the same file names so links remain
   predictable.
3. Add the language to the table above and to the language section in
   `docs/en/README.md`.
4. Keep English as the source of truth. When the English page changes,
   open a follow-up translation update rather than editing the English text
   in the translated copy.
5. Root README translations use `README.<language-code>.md` and link to each
   other; `README.md` stays English.

Technical identifiers, commands, file paths, and code blocks stay in English.
Do not translate values such as `config/infra.yaml` or workflow names.

## Start here

- [English documentation index](en/README.md)
- [Czech README](../README.cs.md)
- [Project README](../README.md)
