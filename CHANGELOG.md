# Changelog

All notable changes to agent-lens will be documented here. Format loosely
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the
project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- `Lens::Description`: the default `SKILL.md` description is now derived
  from the cast body's own `if X, have you Y?` trigger clauses ("Use when
  the conversation involves X1; X2; ..."), capped under the 1024-char spec
  limit, with the framing appended. Deterministic, no second LLM call, no
  prompt change; `--description` still overrides and bodies with no
  parseable clause fall back to the previous name-and-framing text (#19).
- `Lens::Checklist`: a deterministic structural scorer for a cast body
  against the format `EXTRACTION_PROMPT` demands (10-15 numbered items, each
  with a bold name, a `MUST verify:` marker, an `if X, have you Y?`
  conditional, and no source citation). No I/O, no LLM; it does not change
  what `lens shape` writes.
- `bin/eval`: a manual before/after instrument. Captures N completions per
  corpus into a gitignored `eval/<prompt-sha>/` and `--compare`s two capture
  directories on item count, conformance, misses, and item-name overlap. The
  first Direction bullet in WORLD.md ("the proposal says what moved") now has
  a number to quote (#15).

### Changed

- Ruby 4.0 is now the minimum supported version (`required_ruby_version`
  `>= 4.0.0`), matching the project charter. The gemspec previously accepted
  Ruby 3.2+ even though the bench and lockfile already assumed 4.0 (#4).
- `docs/PROVENANCE.md` now identifies the source corpus by basename plus a
  SHA-256 of its content instead of the absolute path typed at cast time.
  The hash pins the exact source wherever it lived; the path shipped the
  author's filesystem layout inside every published skill (#7).
- `lens shape` now refuses, before the LLM call, when the basename of
  `--output` differs from `--name`. agentskills.io requires SKILL.md name to
  equal its parent directory; the validator left that to the caller and no
  caller checked it, so a mismatched invocation wrote a skill that
  `skills-ref validate` rejects (#16).

### Fixed

- `lens shape DIR` no longer reads a symlink inside `DIR` that resolves to
  a file outside it; it exits 1 naming the link (`Lens::Corpus::Escapes`)
  before any LLM call. The extension filter looked at the link's name, so a
  cloned repo's `docs/notes.md -> ../../.env` was sent to the model as
  corpus and recorded in `PROVENANCE.md` under the innocent basename.
  Symlinks that stay inside the directory still work, and a file named
  explicitly on the command line is still read as given. A skill previously
  cast from a directory that relied on an out-of-tree link no longer
  re-casts with the same command; passing the target explicitly changes the
  recorded basename and boundary marker, though the sha256 still matches.
- `SkillWriter` reads the clock once per cast, so `SKILL.md`'s `shaped-at`
  and `PROVENANCE.md`'s "Shaped at" always agree. They were two separate
  `Time.now` calls and could differ by a second when a write straddled a
  second boundary. `SkillWriter.new` takes an optional `shaped_at:` (a
  `Time`, recorded as given, in UTC to the whole second) for reproducible
  output from library callers; `lens shape` never sets it, so CLI casts
  always record the wall clock.
- `Shape` now inserts the corpus and framing into `EXTRACTION_PROMPT`
  literally. `String#sub` with a replacement string read `\\`, `\0`, `\&`,
  `\'` and `` \` `` as escapes, so backslashes in code or regex snippets
  reached the model altered: one line each in the bench's `rails-guides.md`
  and `writebook-app.md` lost a backslash, and a `\'` or `` \` `` would have
  spliced part of the template into the source. The prompt text is
  unchanged.

## [0.1.0] — 2026-06-11

Initial release.

### Added

- `lens shape` accepts multiple files and directories. `Lens::Corpus.gather`
  expands directories to `*.md` / `*.markdown` / `*.txt`, concatenates with
  a per-file boundary marker, and `docs/PROVENANCE.md` records each file's
  basename, sha256 and size; the `source-corpus` frontmatter value becomes
  `first.md (+N files)`. A single file is byte-for-byte unchanged (#17).

- `lens shape CORPUS_PATH` — single subcommand that reads an opinionated
  corpus (book, course transcript, codebase canonical files, internal SOP),
  calls a single LLM completion (Sonnet 4.6 by default), and writes an
  agentskills.io-compliant Agent Skill directory.
- Spec validation against the agentskills.io constraints (name format
  + length, description ≤ 1024 chars) before writing.
- Auto-generated `docs/PROVENANCE.md` documenting source corpus, model,
  framing, and lens-cast timestamp for each shaped skill.
- `lens version` subcommand.

### Pipeline provenance

The extraction prompt and framing discipline come from the validated
single-call pipeline of the
[agent training program](https://github.com/codenamev/agent-training-program)
(Claims 7-12 in `docs/THESIS.md`). The pipeline has been empirically
validated on books (Ruby/Rails: Metz/Grimm/Masilotti), MIT OCW courses
(6.034 AI, 14.01 Microeconomics, 6.006 Algorithms), and internal codebases
(nowreading.dev) across both advisory and code-generation task layers.
