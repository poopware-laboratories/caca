# TODO

The caca roadmap. Tick an item in the pull request that finishes it, and
add items when you find gaps. Phases run roughly in order; within a phase,
items are independent. Every item follows `AGENTS.md`: tests first, 3:1,
clean room.

Open work is cut into **pieces**: **S** is about 20 minutes, **M** about
40. Each one leaves the pull request green and mergeable. Under each
**PR:** heading, the pieces stack into one pull request; see "Work in
pieces" in `AGENTS.md`. Take the first unticked piece. Cut a phase into
pieces when you reach it.

## The yardstick: a step up from every editor compared

caca is compared with five terminal editors: Kakoune and Helix, which
share its selection-first model; Neovim and Vim, the most widely used
modal editors; and [flow](https://flow-control.dev), another editor
written in Zig. A step up means two things: whatever a user of any of
them relies on works in caca too, and wherever caca and another
editor both do something, caca does it measurably better (faster, in
less memory, safer, or on more terminals). What each editor does comes
from its user-facing documentation (manuals, key references, release
notes) and from running it, as of Kakoune 2026.05.21, Helix 25.07.1,
Neovim 0.12.6, Vim 9.2 and flow 0.7.2 with its development build of
2026-11-13. As everywhere, the clean-room policy holds: their
documentation and their behavior, never their source.

**Features.** "Plugin" means through a plugin or an outside program, not
built in.

| | caca | Kakoune | Helix | Neovim | Vim | flow |
|---|:-:|:-:|:-:|:-:|:-:|:-:|
| Selections as the editing model (split, filter, rotate) | yes | yes | yes | no | no | no (its manual: multiple cursors, without selection operations) |
| Registers | yes | yes | yes | yes | yes | no (its manual) |
| Macros | no | yes | yes | yes | yes | no (its manual) |
| Syntax highlighting | no | yes | yes | yes | yes | yes |
| Language servers | no | plugin | yes | yes | plugin | yes |
| Several buffers | partly (`:e`, `:bn`, `:bp`, `:b`, `:bd`) | yes | yes | yes | yes | yes |
| Splits | no | through its clients | yes | yes | yes | vertical |
| Mouse | no | yes | yes | yes | yes | yes |
| System clipboard | no | plugin | yes | yes | yes | yes |
| Persistent undo | no | no | no | yes | yes | in development |
| Scripting or plugins | no | yes | no | yes | yes | no |
| Integrated terminal | no | no | no | yes | yes | yes |
| Files past 256 MiB | no | yes | yes | yes | yes | yes |
| Shipped with bounds checks | yes (ReleaseSafe) | no (C++) | yes (Rust) | no (C) | no (C) | no (its README builds `-Doptimize=fast`) |
| Any terminal as it is (16 colors, no icon font) | yes | yes | yes | yes | yes | no (asks for 24-bit color and a Nerd Font) |
| Windows | no | no | yes | yes | yes | yes |

**Already ahead.**

- **Selections are the editing model, and the fastest.** Of the editors
  that have them, caca makes 10,000 selections and types at them
  fastest ("Measured"); Vim and Neovim have none, and flow's manual says
  its Helix mode lacks selection operations, registers and macros.
- **Ships with safety checks on.** Only Helix is also built with bounds
  checks; Kakoune, Neovim and Vim are C and C++, and flow ships
  ReleaseFast.
- **The least memory in every row measured** (Neovim's with its child
  process counted, see * under "Measured"): 3.4 MiB at startup to Kakoune's 6.7, 117 MiB on 100 MiB
  to Helix's and Vim's 135, 14.2 MiB with 10,000 selections to
  Kakoune's 16.6 (the notes under "Measured").
- **Starts and opens small files fastest:** a first frame in under 1 ms,
  a 1 MiB file in 2.2 ms, a 10 MiB line in 10 ms ("Measured").
- **Runs on any terminal as it is,** as Kakoune, Helix, Neovim and Vim do;
  flow asks for 24-bit color and a Nerd Font.

**Still behind.** Each gap is a roadmap item below:

| Gap | Who has it | caca's item |
|-----|------------|----------------|
| Syntax highlighting (Tree-sitter in Helix, Neovim and flow) | all five | Phase 3: syntax highlighting |
| Language servers: completion, hover, definitions, references, diagnostics, formatting | Helix, Neovim, flow; Kakoune and Vim by plugin | Phase 3: language server client |
| Several buffers | all five | Phase 2: multiple buffers |
| Splits and windows, a centered view | Helix, Neovim, Vim, flow; Kakoune through its clients | Phase 4: splits |
| Mouse, scrollbars | all five; scrollbars in flow | Phase 2: mouse; Phase 4: scrollbars |
| Macros | Kakoune, Helix, Neovim, Vim | Phase 2: macros |
| Key hints and a command palette | Kakoune and Helix (hints), flow (both) | Phase 2: key hints; Phase 4: command palette |
| System clipboard, clipboard history | Helix, Neovim, Vim, flow (history) | Phase 2: system clipboard |
| Files past 256 MiB | all five ("Measured") | Phase 2: large files |
| A key answered faster, 100 MiB opened faster | Vim, Kakoune and Neovim (keys); Helix (100 MiB) ("Measured") | Phase 2: speed |
| Smart-case search | Helix, Neovim, Vim, flow | Phase 2: smart-case search |
| Paragraph reflow | Helix, Neovim, Vim, flow | Phase 2: reflow |
| `file:line` and `+line` on the command line | all five | Phase 2: command line |
| Git change markers and blame | Helix, flow; the others by plugin | Phase 3: git |
| Persistent undo, session restore | Neovim and Vim (undo files, sessions), flow (sessions) | Phase 4: persistent undo; session restore |
| Restart under sudo to save root-owned files | flow | Phase 4: saving files you cannot write |
| Scripting and plugins | Kakoune, Neovim, Vim | Phase 4: plugins |
| Many themes | all five; VS Code themes imported in flow | Phase 4: themes |
| The kitty text sizing protocol | flow | Phase 4: kitty text sizing |
| Android (termux) | all five | Phase 4: termux |
| An integrated terminal, remote control | Neovim, Vim, flow; Kakoune's clients | Phase 4: decide whether caca wants them |
| Windows | Helix, Neovim, Vim, flow | Not planned: caca is POSIX only |
| Several key modes (Vim, Helix, Emacs) | flow | Not planned: one modal model done well, with `:map` |

**Measured.** `zig build compare -Deditors=kak,hx,nvim,vim,flow` runs
caca and the editors listed on a 120x40 pseudo-terminal with the same
files and answers the queries a terminal would (x86_64 Linux, 2026-11-15:
caca's ReleaseSafe build, the others as Arch Linux packages them,
flow from its development build, each without user configuration;
medians, with p90 and max). A frame is timed to its last byte, once the
screen has been quiet for 60 ms:

| | caca | kakoune | helix | neovim | vim | flow |
|---|---:|---:|---:|---:|---:|---:|
| startup to first frame (10 runs) | 0.99 ms (p90 1.18 ms, max 1.23 ms) | 1.78 ms (p90 1.92 ms, max 2.11 ms) | 16.4 ms (p90 20.5 ms, max 21.1 ms) | 13.4 ms (p90 14.2 ms, max 21.2 ms) | 10.7 ms (p90 11.2 ms, max 12.6 ms) | 31.7 ms (p90 31.8 ms, max 49.7 ms) |
| memory at startup | 11.2 MiB | 6.7 MiB | 20.7 MiB | 9.7 MiB* | 19.2 MiB | 22.6 MiB |
| keypress to frame (200 Down, 1 MiB file)‡ | 0.37 ms (p90 0.42 ms, max 0.61 ms) | 0.12 ms (p90 0.15 ms, max 0.37 ms) | 0.70 ms (p90 0.76 ms, max 1.10 ms) | 0.33 ms (p90 0.45 ms, max 4.46 ms) | 0.09 ms (p90 0.12 ms, max 0.31 ms) | 1.18 ms (p90 1.36 ms, max 1.47 ms) |
| open 1 MiB (5 runs) | 2.23 ms (p90 2.47 ms, max 2.47 ms) | 3.24 ms (p90 3.69 ms, max 3.69 ms) | 18.0 ms (p90 18.5 ms, max 18.5 ms) | 15.1 ms (p90 16.0 ms, max 16.0 ms) | 12.2 ms (p90 12.6 ms, max 12.6 ms) | 44.5 ms (p90 45.1 ms, max 45.1 ms) |
| memory, 1 MiB | 18.1 MiB | 9.0 MiB | 21.8 MiB | 9.5 MiB* | 20.6 MiB | 25.0 MiB |
| open 100 MiB (3 runs) | 108.2 ms (p90 150.2 ms, max 150.2 ms) | 138.8 ms (p90 141.7 ms, max 141.7 ms) | 105.3 ms (p90 107.1 ms, max 107.1 ms) | 153.2 ms (p90 154.1 ms, max 154.1 ms) | 138.7 ms (p90 139.1 ms, max 139.1 ms) | 1.12 s (p90 1.16 s, max 1.16 s) |
| memory, 100 MiB | 232.1 MiB | 259.8 MiB | 135.9 MiB | 9.6 MiB* | 134.8 MiB | 593.7 MiB |
| open 1 GiB | refused | 1.45 s | 847.0 ms | 1.34 s | 1.27 s | 15.94 s |
| memory, 1 GiB | refused | 2573.5 MiB | 1201.1 MiB | 9.7 MiB* | 1206.0 MiB | 5336.3 MiB |
| open a 10 MiB line (3 runs) | 10.3 ms (p90 11.4 ms, max 11.4 ms) | 10.4 ms (p90 11.1 ms, max 11.1 ms) | 686.7 ms (p90 747.8 ms, max 747.8 ms) | 194.4 ms (p90 195.4 ms, max 195.4 ms) | 1.31 s (p90 1.33 s, max 1.33 s) | 134.5 ms (p90 157.6 ms, max 157.6 ms) |
| memory, 10 MiB line | 28.0 MiB | 26.6 MiB | 32.2 MiB | 9.5 MiB* | 68.7 MiB | 63.6 MiB |
| make 10,000 selections | 2.84 ms | 3.68 ms | 10.6 ms | not supported | not supported | 143.2 ms |
| type at 10,000 selections: first key | 1.47 ms | 1.73 ms | 59.9 ms | not supported | not supported | 2.92 s |
| type at 10,000 selections: next 10 keys | 1.57 ms (p90 1.63 ms, max 1.67 ms) | 1.66 ms (p90 2.31 ms, max 2.72 ms) | 10.5 ms (p90 10.9 ms, max 34.9 ms) | not supported | not supported | 579.4 ms (p90 606.8 ms, max 608.9 ms) |
| memory, 10,000 selections | 55.8 MiB | 16.6 MiB | 27.1 MiB | not supported | not supported | 197.8 MiB |

\* Neovim's text lives in a child process its terminal interface starts,
which the driver did not count when this table was made, so these rows
are too low. It counts every process under an editor now: Neovim 0.9.5
(the version Ubuntu packages, on the slower host, 2026-12-09) measured
19.5 MiB at startup, 20.6 MiB on 1 MiB, 135.3 MiB on 100 MiB, 1204.3
MiB on 1 GiB and 49.3 MiB on a 10 MiB line. The next pass replaces
these rows.
‡ The keypress row was measured again on 2026-12-16 (x86_64 Linux, the
same 120x40 pseudo-terminal; Kakoune 2026.05.21, Helix 25.07.1,
Neovim 0.13.0, Vim 9.2.1252, flow 0.7.2) after the driver stopped
counting what an editor draws after the answer: Kakoune's 50.6 ms was
its window-title update 50 ms after a 0.1 ms answer, and flow 0.7.2 no
longer shows the 302 ms of its development build. The rest of the table
is from 2026-11-15.

The files measured began with the marker `neocaca-compare-top`; since
the rename to caca it reads `caca-compare-top`, four bytes shorter,
every other byte the same.

The pass that closes each phase, and every pass before a release,
measures again against the editors' current releases and replaces this
table ("Against the other editors" in `docs/field-validation.md`); the
aim is a table with no row caca loses to any of them. caca is
fastest to start, to open small files and long lines, and with 10,000
selections. It is behind in these rows, each an item below:

- a key answered in 0.37 ms to Vim's 0.09, Kakoune's 0.12 and Neovim's
  0.33, and 100 MiB opened in 108 ms to Helix's 105 (Phase 2: speed);
- files past `max_file` (256 MiB), which all five open (Phase 2: large
  files).

Since this table, mimalloc v3.7.2 (it was v3.5.3) cut caca's memory,
measured with `zig build compare` alone, alternating the two builds four
times on another, slower x86_64 Linux host (2026-12-09; memory is the
same on every run, times are medians of the four runs):

| | v3.5.3 | v3.7.2 |
|---|---:|---:|
| memory at startup | 11.0 MiB | 3.2 MiB |
| memory, 1 MiB | 17.7 MiB | 5.0 MiB |
| memory, 100 MiB | 231.7 MiB | 218.9 MiB |
| memory, 10 MiB line | 27.7 MiB | 23.3 MiB |
| memory, 10,000 selections | 55.4 MiB | 23.5 MiB |
| startup to first frame | 3.72 ms | 1.93 ms |
| keypress to frame | 0.68 ms | 0.74 ms |
| make 10,000 selections | 5.21 ms | 3.21 ms |
| type at 10,000 selections: first key | 2.24 ms | 2.84 ms |

That puts caca under Kakoune at startup, on 1 MiB and on a 10 MiB line;
the keypress and first-key rows got slower, each an item below. The
memory pieces of Phase 2 then took the rest (same host, 2026-12-09):

| | before | after |
|---|---:|---:|
| memory, 1 MiB | 5.0 MiB | 4.5 MiB |
| memory, 100 MiB | 218.9 MiB | 117.3 MiB |
| memory, 10 MiB line | 23.3 MiB | 13.4 MiB |
| memory, 10,000 selections | 23.5 MiB | 14.2 MiB |

so caca now uses the least memory of the six in every row measured,
Neovim's counted again with its child process (*).

The first measurement, against flow alone (0.7.2's release binary,
2026-10-23), is kept in the history of this file.

- **PR: measured against flow.**
  - [x] M: `zig build compare -Dflow=<path>` (now `-Deditors=flow=<path>`)
        runs both editors on a pseudo-terminal with the same files and
        reports, for each: startup to the first frame, keypress to frame,
        open time and peak memory on 1 MB, 100 MB and 1 GB files, a 10 MB
        single line, and 10,000 selections.

## Phase 0: foundations

Done on 2026-10-22.

- [x] Build, test, fmt and bench steps
- [x] CI on Ubuntu (glibc) and Alpine (musl, static), release artifacts
      for every target, and an early-warning job on the newest stable Zig
- [x] CI tests passing on macOS (Apple Silicon), each test with a
      3-minute timeout so one that hangs is named (not required since
      2026-12-09; see the flaky-test PR below)
- [x] CI tests for aarch64 under qemu on Linux, to catch aarch64-only
      bugs without waiting for a macOS runner
- [x] mimalloc as the release allocator, SafeAllocator in Debug
- [x] SIMD kernels (count, find, control bytes, printable-ASCII runs) with scalar references
- [x] Command line parsing, help and version
- [x] Folder-per-subsystem layout
- [x] Clean-room policy, Kakoune-inspired keybinding model documented
- [x] Nix flake: `nix build` and `nix run` of the ReleaseSafe, full-LTO
      build, an overlay for NixOS, and a dev shell that seeds Zig's
      package cache with the pinned mimalloc tarball (2026-12-16)
- **PR: split the files past about 400 lines, by topic**
  - [x] S: `edit/selecting.zig` (its moves went to `edit/moving.zig`)
  - [x] S: `edit/verbs_test.zig` (paste went to `paste_test.zig`) and
        `edit/selecting_test.zig` (moves went to `moving_test.zig`)
  - [x] S: `input/keymap_test.zig` (verbs went to `keymap_verb_test.zig`),
        `regex/regex_test.zig` (`escape` to `escape_test.zig`) and
        `tests/editing_test.zig` (the `:` commands to `commands_test.zig`)
- **PR: a hang outside any test fails in minutes**
  - [x] S: each test step stops at 15 minutes (`timeout-minutes`). The
        macOS Debug job once hung for 20 minutes without `--test-timeout`
        firing, so the hang was outside any test body: compiling, the
        build runner, or a test binary's start or exit.

## Phase 1: a usable modal editor

Done on 2026-10-23, when the short pass of the second field validation pass came
back clean and the change-on-disk fix it led to was in (#15).

- [x] `unicode/`: UTF-8 decoding that never fails on invalid bytes, display
      width (wide, zero width, combining), character boundaries
- [x] `buffer/`: text storage with a line index; byte offset ⇄ line/column
- [x] `regex/`: a linear-time, bounded regex engine (Pike VM) for search,
      select and split; each command bounded in steps (`max_steps`), and
      the search skipped ahead to the pattern's first byte (SIMD)
- [x] `edit/`: selections (anchor + cursor, multiple, a main one), change
      sets mapped through edits, undo and redo history
- [x] `edit/`: motions (characters, words, WORDs, lines, find character,
      matching bracket, buffer start/end) and text objects
- [x] `input/`: decode terminal bytes into keys (legacy, CSI, SS3, Alt as
      ESC prefix, bracketed paste)
- [x] **Kakoune-style modal keybind system** (`input/keymap.zig`):
  - [x] normal mode: selection first, then verb (`d c y p P R r ~ > <`)
  - [x] Shift extends; counts; registers (`"x`)
  - [x] multiple selections: `C`, `Alt-C`, `s`, `S`, `Alt-s`, `Alt-k`,
        `Alt-K`, `,`, `Alt-,`, `(`, `)`, `Alt-(`, `Alt-)`, `;`, `Alt-;`, `Alt-x`
  - [x] object selection: `Alt-i` / `Alt-a` with `w W ( [ { < " ' ` p`
  - [x] goto prefix (`g`)
  - [x] view prefix (`v`: center, top, bottom, scroll without moving)
  - [x] `vh` / `vl`: scroll the view by columns
  - [x] insert mode at every cursor (`i a I A o O`), auto-indent
  - [x] search `/ ? n N Alt-n *`
  - [x] prompt commands `:w :q :q! :wq :x :e :e! :<line>`
  - [x] user-configurable key mappings (`:map`, `:unmap`) with stable names
- [x] `render/`: a cell grid and a minimal diff into escape bytes; control
      bytes and invalid UTF-8 shown visibly
- [x] `ui/`: gutter, status line, prompt, scrolling with scroll-off
- [x] `term/`: raw mode, alternate screen, size, restore on exit and panic
- [x] `fs/`: bounded load, atomic save that keeps permissions
- [x] `app/`: the event loop wired into `main`
- [x] `tests/`: whole sessions from scripted key bytes, and the editor
      end to end on a pseudo-terminal
- [x] Saves off the event loop: `:w` writes a copy of the text on its own
      thread and wakes the loop when done
- [x] Loads off the event loop: `:e` reads on its own thread, and the keys
      typed meanwhile edit the file once it is in
- [x] Ctrl-Z suspends and resumes (raw mode turns off ISIG, so the editor
      stops itself and restores the terminal first)
- [x] A hang-up (closed terminal window) writes the unsaved buffer to a
      recovery file instead of dropping it
- [x] `Alt-(` `Alt-)` rotate contents, `Alt-x` trim to lines, `Alt-j` join
      (`J` extends down; see `docs/keys.md`)
- [x] A field validation pass: real files edited in a ReleaseSafe build under
      tmux (a Zig source file, the README, CRLF, BOM, control bytes, wide
      and combining characters, a 50 MB file, a 48 MB single line, a
      directory, a missing directory), resizes down to one cell, Ctrl-Z
      and `fg`. What it found is below or already in Phase 2; how a pass
      is run from now on is in `docs/field-validation.md`.
- **PR: fixes from the field validation pass**
  - [x] S: the view keeps its old scroll when the window grows, hiding
        lines above while the rows below stay empty (a 4-line file,
        resized to 5 rows and back to 8, showed lines 2 to 4). A taller
        window now scrolls back to fill its rows.
  - [x] S: messages name Zig errors (`cannot open ".": IsDir`, `cannot
        write "…": FileNotFound`); say it in words ("is a directory",
        "no such file or directory"). Files, recovery, bad patterns and
        the error printed when the terminal fails now all say why in
        words (`fs.describe`, `regex.describe`). Testing it found a
        crash: a path part over 255 bytes made the standard library
        panic in Debug builds; `fs/file.zig` now refuses it first.
  - [x] S: `caca <directory>` opens an empty buffer named after the
        directory; refuse it at startup with an exit code instead. A file
        in a directory that does not exist says "new file" and fails only
        at `:w`; say so when it opens. So does a path through a file
        (`:e f/x`) on macOS, where Linux says it is not a directory. Any
        file that cannot be read (a directory, one over the size limit,
        an unreadable one) now stops `caca` before the terminal is
        touched, with exit code 1, since `:w` on the empty buffer would
        have replaced it; a missing directory, or a path through a file,
        opens new and says "its directory does not exist" on every
        system.
  - [x] S: a message wider than the window is cut mid-word with no mark
        (`unsaved changes; :q! dis` at 24 columns); end it with `…`.
        A message over its 256 bytes loses its end too, so a long path
        hides the reason (`cannot open "nnn…` with no "the name is too
        long"); shorten the path, never the reason. A path in a message
        (`Message.path`) now gives way first: past 256 bytes, and on a
        window too narrow, it loses its start to `…`, so its file name
        and the reason stay. A message too wide even then, or one
        without a path, ends with `…` in the last column.
  - [x] S: `Alt-i` or `Alt-a` with no such object around the cursor
        (`Alt-i"` outside quotes) changes nothing and says nothing, so the
        next verb acts on the old selection; say "no object here". It
        now says so, as an error, when no selection has the object
        around it; one found around any selection says nothing.
- **PR: the field validation pass that closes Phase 1**
  - [x] M: every scenario of `docs/field-validation.md` on its corpus, once the
        fixes above are in; its findings become pieces, and Phase 1 is done
        when none of them is a crash, lost data or raw terminal bytes.
        Run on 2026-10-23 as a user who is not root, under tmux. It found
        one crash (a file size limit kills the editor) and four rough
        edges, all in the pull request below; nothing raw reached the
        terminal. The rest is already on the roadmap, with the numbers
        added to its items.
- **PR: fixes from the second field validation pass.** The crash goes first;
  Phase 1 is done once this pull request is in and its short pass is
  clean.
  - [x] S: a save past the file size limit kills the editor. `ulimit -f 1`
        in the shell, then `:w` on `unicode.txt` (9 KB): `SIGXFSZ` ends
        caca with exit code 153, the unsaved edit is lost, the
        terminal is left in raw mode without echo, and a 512-byte
        temporary file (`4efc61bb66dd3e91`) stays beside the original,
        which is untouched. Ignore `SIGXFSZ`, so the write fails with
        `EFBIG`, the temporary file is removed and the message says the
        file is too large, as a full disk already does. Done: `term.Tty`
        ignores `SIGXFSZ` while it is open, and the save fails with
        "the file is too big".
  - [x] S: `:w` replaces a read-only file. `read-only.txt` (mode 0444,
        owned by the user, in a writable directory) is saved without a
        word, since the save renames a new file over it, and keeps its
        mode 0444. Refuse it ("the file is read-only") and let `:w!`
        write it anyway. Done: a file nobody may write (no write bit) is
        refused, as root too, with "the file is read-only; :w! writes it
        anyway"; `:w!` replaces it and keeps its mode.
  - [x] S: `Ctrl-z` suspends only from normal mode. In insert mode or a
        prompt it does nothing, so the next keys go to the buffer or the
        prompt: `:w half-typed`, `Ctrl-z`, then `fg` Enter wrote a file
        named `half-typedfg`. Suspend from every mode and come back to it.
        Done: `keymap.isSuspend` is Ctrl-z in insert mode and the prompt
        too; the mode, the prompt line and the insert session are kept.
  - [x] S: on a narrow window, a message with a path loses its reason when
        its start and its reason do not fit beside even a shortened path:
        at 30 columns, `:w` to a missing directory shows `cannot write
        "a-very-long-dir…` and `:e` there shows the path but not "its
        directory does not exist". Keep the reason: the path goes to `…`
        first, then the start of the message. Done: at 30 columns they
        read `…": no such file or directory` and `… its directory does
        not exist`.
  - [x] S: a temporary file left by a save that never finished (the
        editor killed, the power cut) has a bare random name nobody can
        connect to the file. Name it after the file and hide it
        (`.unicode.txt.<random>.tmp`). Done: `fs/temp.zig` names it
        `.unicode.txt.4efc61bb66dd3e91.tmp` beside the file, a hidden
        file keeping its one dot and a long name cut between characters
        to fit 255 bytes; one left by an earlier save is never touched.
  - [x] S: the short pass: scenarios 8, 9 and 10 of `docs/field-validation.md`
        again; Phase 1 is done when it finds no crash, lost data or raw
        terminal bytes. Run on 2026-10-23 on a fresh corpus, in ReleaseSafe
        as a user who is not root, under tmux. Nothing new: every path of
        scenario 8 is refused or saved as documented (`read-only.txt`
        refused, then written by `:w!` and still 0444); a resize to one
        cell and back, a 220 KB paste (0.12 s, one undo), a hang-up (the
        `.recovered` file holds the edit) and Ctrl-z from a prompt and
        insert mode all held; a full 64 KB tmpfs and `ulimit -f 1` left the
        original byte for byte and no temporary file; `kill -9` mid-save
        left `server.log` whole beside `.server.log.<random>.tmp`. One gap
        is lost data: a line appended from another shell was overwritten
        by `:w` without a word. It is fixed below, ahead of Phase 2.
  - [x] S: `:w` refuses to overwrite a file changed on disk and says so;
        `:w!` forces. Done: `fs/disk.zig` stamps the file (inode, size,
        modification time) just before it is read and after every save;
        a save whose file no longer matches fails with "the file changed
        on disk; :w! writes it anyway", and so does one of a new file
        that something else made meanwhile. A file deleted since is
        written again; `:w other` is not checked.

## Phase 2: everyday comfort

Safety first, then the biggest daily gains.

- **PR: cap the number of selections**
  - [x] S: `max_selections` (2^20), tested at the limit and one past it:
        `s`, `S`, `Alt-s`, `C` and `N` that would make more stop as they
        pass it, say so and change nothing. Before, `%` then `s` `a` on a
        50 MB file made 9.6 million, froze the editor for 5 seconds and
        used 830 MB; on the 100 MB log of the corpus, `%` `s` `a` made 2.8
        million in 1.5 s (457 MB), and `%` `Alt-s` 1.4 million lines in
        0.6 s (350 MB). Now, in ReleaseSafe on the same log, `%` `s` `a`
        is refused in 0.69 s and `%` `Alt-s` in 0.07 s, peaking at 252 MB
        against the 232 MB the open file takes.
- **PR: respect line endings, the BOM and a missing final newline.**
  The bytes of a file are kept as loaded, but:
  - [x] M: CRLF files show no `^M` at each line end, and the lines added
        to them (Enter, `o`, `O`, paste) end in CRLF, not a bare `\n`.
        Before, `gl` then `a` on a CRLF line put the text between the
        `\r` and the `\n`. A file whose every line ends in CRLF is now
        edited with `\n` and written (and recovered) with CRLF, byte for
        byte; a file that mixes the two is kept as it is, `^M` and all
        (`buffer/endings.zig`). In ReleaseSafe the 100 MB log with CRLF
        opens in 0.25 s against 0.17 s with LF, peaking at 250 MB against
        244 MB; saves take as long either way.
  - [x] S: a BOM is hidden and cannot be deleted by accident; before, it
        showed as a replacement glyph at the start of the file. A UTF-8
        byte order mark at the very start is now taken off on load and
        written back first on save and in the recovery file, with CRLF
        line ends too (`buffer/form.zig`); one later in the text is text.
  - [x] S: a file without a final newline is saved without one; before,
        the buffer added one on load and `:w` wrote it. The buffer still
        ends in one, so every line has an end to edit; the file's form
        remembers there was none and a save, or the recovery file, drops
        it again (`buffer/form.zig`). Lines added after the last one end
        in a newline, all but the new last. A carriage return that ends a
        CRLF file is now text, shown as `^M` and kept.
  - [x] S: an empty file saved untouched gets a newline; it should stay
        empty, while text typed into it still ends in one. Now the form
        remembers a file with no text, and while the buffer holds none
        either a save writes it empty (a byte order mark alone stays
        alone). A new file saved untouched still gets its newline.
- **PR: fixes from the codebase audit.** A read of the whole codebase
  on 2026-10-26, each finding reproduced in ReleaseSafe on `main` at
  25cc5a5. The first two lose data, the last puts raw bytes on the
  terminal, so they go ahead of the rest of the phase.
  - [x] S: SIGTERM left the terminal raw, on the alternate screen, and
        lost unsaved changes (exit 143, no `.recovered` file) (#20). It is
        now taken as a hang-up: it wakes the loop, the terminal is
        restored and the changes go to the recovery file.
  - [x] S: a SIGTSTP from outside (`kill -TSTP`, not Ctrl-z) stopped the
        editor on the alternate screen, and after `fg` the terminal was
        left cooked with echo on and the screen not redrawn: keys echoed
        and arrived only after Enter (#26). Its handler now wakes the
        loop (`Ready.stop`), which suspends as Ctrl-z does: the modes and
        raw mode given back, the signal let through to stop the process,
        and on `fg` raw mode, the modes and the whole screen back.
  - [x] S: a SIGSTOP (`kill -STOP`, which no handler can take) left
        the terminal cooked after `fg`, nothing redrawn (#37). SIGCONT
        now wakes the loop (`Ready.continued`) unless the editor stopped
        itself, and the loop takes raw mode and the modes back
        (`Tty.retake`) and draws the whole screen. While stopped the
        terminal is still raw on the alternate screen: nothing runs to
        give it back.
  - [x] S: a hang-up lost unsaved changes when the file's name was
        longer than 245 bytes: `<name>.recovered` passed the 255-byte
        limit on a name and every try failed, yet the exit status was 0
        (#21). The file's own name is now cut between characters to
        leave room for the suffix (`fs.fitName`, shared with
        `fs/temp.zig`), and the exit status is 1 whenever unsaved
        changes could not be written.
  - [x] S: `:w` broke hard links without a word: the rename gives the
        edited name a new inode and the other names keep the old text
        (#22). A file with more than one link is now refused ("the file
        has other hard links, which would keep the old text; :w! writes
        it anyway"), and `:w!` writes this name alone.
  - [x] S: a save gave the file the editor's owner and group: the
        temporary file is created by the user, so editing a file owned
        by another group (a shared directory, or as root) changed who
        owns it (#32). `fs/owner.zig` reads them (`statx` on Linux,
        `fstatat` elsewhere) and gives them to the temporary file: both
        as root, the group alone where the user is a member of it,
        neither otherwise. The same tests found every save dropping the
        set-user-ID and set-group-ID bits, which a write clears: the
        permissions are now set again after it.
  - [x] S: the messages on stderr (`cannot open "…"`, `unsaved changes
        written to "…"`) printed a path's control bytes raw, so a file
        named with an OSC sequence set the window title (#23). They go
        through `unicode/visible.zig` now, which writes each character as
        the screen draws it: controls in caret form, C1 controls,
        bidirectional controls and invalid bytes as U+FFFD; tested with
        every byte and every pair of bytes.
  - [x] S: rough edges (#24). `:w d/` on a directory `d` said "a part
        of the path is not a directory", and `:w .` "the file is busy",
        after writing a temporary file beside it: a name ending in a
        slash, or one that names a directory, is now refused at once as
        "is a directory", forced or not. `Prompt.set` could cut a
        character in two at `max_len`; it cuts between characters now.
- **PR: required checks on `main`.** Nothing stopped a merge while CI
  was red, and auto-merge merged at once.
  - [x] S: a `ci` job that needs every blocking job and a `title` check
        of the Conventional Commit title, both required on `main` by a
        ruleset that also allows only squash merges and no direct or
        force pushes.
  - [x] M: a `ratio` job that counts the 3:1 rule in a pull request's
        diff (`zig build ratio`, `src/ratio/`), part of the required `ci`
        gate. A line the diff also removes counts as moved, not added.
- **PR: notice a change made on disk while the file is open.** `:w`
  already refuses to write over one (Phase 1); nothing says so sooner.
  - [x] S: when the terminal reports focus (xterm focus events, mode
        1004), compare the file with its stamp and say it changed, before
        any edit is made on the old text
- **PR: fixes from the 2026-11-14 check.** CI on `main` failed once
  after #43, and a read of the screen code found a second bug.
  - [x] S: a terminal closed under the editor could end it with "the
        terminal failed: an input/output error" and a failed exit,
        changes recovered all the same: Linux fails a read with EIO,
        not 0, while it hangs up a pseudo-terminal whose other side
        closed. `Tty.read` now takes EIO as the end of input. The
        pseudo-terminal test of the longest recovered name hit it on
        Alpine (ReleaseSafe, `-Dmimalloc-secure=off`).
  - [x] S: a wide character with more than 32 bytes of combining marks
        was drawn as a one-column replacement while the layout gave it
        two, so the rest of its row sat one column left of the cursor;
        the replacement now keeps both columns.
- **PR: keys typed during a load keep their pauses.**
  - [x] S: an Escape typed while `:e` is still reading the file, then
        `:` or another key, was read as Alt plus that key when the held
        bytes were decoded after the load, because the pause after the
        Escape was lost (`session.zig` held raw bytes). `:e f` then
        `ox`, Esc, `:w` typed quickly inserted `xw`. The Escape timeout
        now runs during a load too: it decodes the held bytes into keys
        (pastes copied), which wait for the load in order and count
        against `max_held`. Found by the CRLF tests.
- **PR: quit after a save in flight.**
  - [x] S: `:q` (and `:e`) typed while a save is still being written
        waits for it to finish, then quits (or opens), instead of
        refusing with "a save is still being written", which `:w` then
        `:q` typed quickly, or mapped to one key, hit. Keys typed while
        it waits are dropped, as during `:wq`. Refused at once when the
        text changed since the save began; a failed save, or one to
        another file, leaves the editor open and says why.
- **PR: tidy-ups from the 2026-10-26 scan.** Small rule breaks; nothing
  wrong in behavior.
  - [x] S: `term/tty.zig` drops the error of the self-pipe drain read
        (`catch {}`) without the comment AGENTS.md asks for; say why it
        is safe (a short read only leaves a wake byte for the next wait)
  - [x] S: `app/editor.zig` (410 lines) and `fs/file_test.zig` (438) are
        past the ~400-line limit: move a concern out of the editor, and
        split the file tests by topic. `Message` moved to
        `app/message.zig` (the editor is 342 lines), and the path tests
        to `fs/file_path_test.zig`.
- **PR: soft wrap of long lines**
  - [x] M: wrapped line layout, pure and tested (`ui/wrap.zig`): rows
        break after the last blank before the edge, a longer word at
        the edge; widths in characters and display columns, the line's
        end takes a column, and a line over `max_line` (1 MiB) is one
        row, scrolled sideways
  - [x] M: draw it, with the cursor and scrolling over wrapped lines:
        `View` keeps a row within its top line (`row`) and follows the
        cursor by rows with scroll-off (`followRows`); continuation rows
        have a blank gutter; `j`/`k` still move by buffer line. `:wrap`
        and `:nowrap` turn it on and off, off by default for now
  - [x] S: the page keys (`Ctrl-d` `Ctrl-u` `Ctrl-f` `Ctrl-b`), `v`
        (`vt` `vc` `vb`, `vj` `vk`) and a resized window filling its
        rows count screen rows when wrapping (`View.scrollRows`,
        `placeRows`, `fillRows`); the cursor goes along a long line
        from row to row, keeping its column within the row
  - [x] S: wrap by default (`:nowrap` to turn it off), the tests that
        scroll sideways set `:nowrap`; `vh` `vl` scroll only lines that
        are not wrapped
- **PR: comparison with several editors.** The comparisons and
  benchmarks are universal rather than built around one editor: caca
  is measured alone or beside Kakoune, Helix, Neovim, Vim and flow, and
  its features are compared with all of them.
  - [x] M: `zig build compare -Deditors=kak,hx,nvim,vim,flow` runs
        caca beside any editors listed, each from a profile of its
        arguments and keys (`compare/editors.zig`), and alone with no
        list; an editor without multiple selections reads "not
        supported" in their rows
  - [x] M: "The yardstick" becomes a comparison with every editor
        listed: a feature table with a column per editor (from their
        user documentation and by running them), the "Measured" table
        with a column per editor, and `README.md`, `AGENTS.md`,
        `docs/field-validation.md` and the `field-validation` skill
        reworded to compare with all of them rather than with flow
  - [x] S: memory counts every process an editor runs: Neovim's
        terminal interface keeps its text in a child process, so the
        first run measured 9.4 MiB for it with 1 GiB open. On Linux the
        driver now samples `/proc` while the editor runs and sums each
        descendant's peak (`compare/memory.zig`, tested on scripted
        trees): Neovim 0.9.5 measures 1204 MiB with 1 GiB open; macOS
        still counts the editor alone
  - [x] S: keypress rows checked where every key takes the same time
        (Kakoune 50.6 ms, flow 302 ms on 2026-11-15): `--trace` showed
        Kakoune 2026.05.21 answering in 0.1 ms, then a 56-byte
        window-title update 50 ms later that the 60 ms quiet counted. A
        key's frame now ends after 10 ms of quiet (`pty.key_gap`), so
        the answer is timed and the title is not. flow 0.7.2 no longer
        shows the 302 ms (1.18 ms); its development build was not run.
        The keypress row is measured again in "Measured" (2026-12-16)
- **PR: multiple buffers.** Splits build on this.
  - [x] M: a list of documents with a current index, each keeping its
        own path, selections, history and save state (no new keys yet):
        the current one stays in `Editor`'s fields, the others wait in
        `app/buffers.zig`
  - [x] S: every buffer, not only the current one, is checked by `:q`
        (and `:x`, `:wq`) for unsaved changes and written by the
        recovery on a hang-up, each beside its own file and in its own
        form; `switchTo` asserts that no save is in flight, and the keys
        that switch refuse it with a message
  - [x] S: `:e` opens a second buffer; `:bn` and `:bp` switch, refused
        with a message while the current buffer is being saved
  - [x] S: `:b <name>` (a number, a path, or a part of one path) and
        `:bd`, `:bd!`, closing the current buffer (Vim's manual for the
        names; the rules in `docs/keys.md`)
  - [x] S: the buffer in the status line: its number and how many are
        open, when there are several (`buf 2/3`, before the selections;
        the name gives way first on a narrow screen)
  - [x] S: `:e` and `:b` find an open buffer by the file its path names,
        not only by the path as typed: `.` components and repeated
        slashes are the same path (POSIX path resolution; `..` and
        exactly two leading slashes are not folded), and a file `:e`
        reads with the stamp of an open buffer (inode, size,
        modification time) is that buffer, which covers links, `..`
        and absolute paths with no extra read. `Stat` has no device
        number, so the stamp stands in for one
- **PR: a flaky test found by CI on 2026-11-15.** The pseudo-terminal
  test "the terminal closing keeps the file and recovers the changes
  beside it" failed once on macOS in ReleaseSafe, without output, and
  passed when the job was run again (#63). It opens a single buffer, so
  the multiple-buffer changes do not reach it.
  - [x] S: find which check fails (an `expect` in ReleaseSafe prints no
        trace: make each failure say what it saw), reproduce it by
        hanging up at varied moments, and fix the race in the test or
        in the editor; a lost recovery file would be a data-loss bug
        and goes ahead of everything else. The test did not fail on
        Linux in 450 runs, 150 of them with every core busy, and macOS
        cannot be run here; its checks now print the file, the
        recovery file, the editor's message, the exit code and the
        signals when they fail. Hanging up 200 MB of changes in tmux
        under bash lost the recovery file 12 times in 12 (left at 0 or
        2 MiB): the shell passes the hang-up on to its jobs after the
        kernel's, and `Tty.restore` had already let SIGHUP end the
        process. The end signals (and SIGXFSZ) now stay caught until
        `releaseSignals`, after recovery: 0 lost in 10
  - [x] S: a hang outside the tests says where it hung, instead of
        printing nothing until the step's 15 minutes: `zig build test`
        runs under `.github/scripts/hang_report.sh`, which after eight
        minutes prints the processes under it and `sample`s the stuck
        ones, then kills them, so the run fails with a report. It kills
        and samples every process under the step, not just the
        children: a killed `zig build` leaves its `maker` and the test
        binary holding the step's output open, and the step then waited
        out its 15 minutes anyway (#93's macOS jobs). The watchdog's
        platform can be overridden (`HANG_REPORT_OS`), so it is
        exercised on Linux where macOS cannot be run
  - [x] S: if the macOS failure comes back, read what the new report
        says and fix that cause. It came back: on 2026-12-16 the `safe`
        job of `main` and both jobs of #85, #86, #88 and #89 printed
        nothing for the step's whole 15 minutes, in both modes, at a
        rate of about one run in two. The first report (the watchdog's
        `sample`) named it: the test binary waits in `receiveMessage`
        for the next test while the build runner (`maker`) waits for a
        child in `waitpid` and its threads wait on a lock. The build
        runner's test protocol deadlocks with the test binary on macOS,
        outside every test, so `--test-timeout` cannot name it. The
        macOS jobs run the test binaries as plain commands now
        (`-Dtest-server=false`): each test prints as it starts, a
        failure is the binary's exit code, and a hang is the
        watchdog's to report. It came back once more after #92, with a
        second cause (the piece below)
  - [x] S: the stop the parent sends on is tested without stopping
        anything: the fake editor catches the signal, writes a byte to a
        pipe, and exits; the test reads the byte back, so the forward is
        proven and no process is left stopped. The old test had the fake
        editor stop itself with SIGSTOP, and on macOS the test process
        itself was sometimes left stopped in `waitpid`
        (`main` after #92 hung for eight minutes; the watchdog's sample
        on #94 caught the test binary in state `T`). The stop being
        followed stays covered by the fake editor that stops itself
        twice. Every fake editor that waits for a signal the parent
        sends on also ends itself with an alarm after five seconds, so
        a signal that never comes fails the test on the code it saw
        ("expected 0, found 142") instead of hanging the suite
  - [ ] S: report the build runner's test-protocol deadlock to Zig and
        drop `-Dtest-server=false` from the macOS jobs once a release
        fixes it (0.17.1 is the latest, so there is no newer pin yet)
  - [ ] S: make the macOS test jobs required again. Since 2026-12-09
        they run without blocking (`OPTIONAL_JOBS` in `ci.yml`), after
        hosted macOS runners went unavailable for whole runs (no runner
        acquired in 15 minutes, twice on #84). Once they pass on `main`
        again, fix what fails and take them out of `OPTIONAL_JOBS`
  - [x] S: a recovery file is created under its final name and written
        in place, so a process killed partway (SIGKILL, the
        out-of-memory killer) leaves a cut-off `.recovered` that looks
        whole: write a temporary file and link it to the free name, as
        saves do, so a recovery file is complete or absent. Written and
        synced under a temporary name, then renamed without replacing
        (`renamePreserve`); with every name taken, or a file system that
        cannot rename that way, the text stays whole under the
        temporary name and the message names it. SIGKILL during a
        200 MB recovery left only the `.tmp` file
- **PR: concurrency and crash safety.** More work moves off the event
  loop and out of the process, without races: one thread owns the
  editing state, and nothing that changes is shared. Today the loop does
  all editing, with one thread per save or `:e` load; a panic, SIGKILL
  or the out-of-memory killer loses the unsaved changes that a hang-up
  or SIGTERM would have written to the recovery file.
  - [x] S: the rules in `AGENTS.md`: the loop is the only owner of
        documents, selections, registers and the view; a worker takes an
        owned copy or a snapshot that never changes, and answers with one
        message through the wake pipe, tagged with the document version
        it read (a stale answer is dropped); cancelling is an atomic
        flag; no locks in the editing code; workers injected so tests
        run them in a fixed order (AGENTS.md "Concurrency"; saves and
        loads already follow the first two and the lock rule)
  - [x] S: workers injected: `Session` starts saves and loads through a
        runner it is given, so tests run each worker when they choose
        (before, during and after keys) instead of on a thread
        (`start_worker`, `worker.later`, `runNow`)
  - [x] S: a cancel flag on `Loading`, set when the editor quits or
        hangs up, so a slow read stops early and the recovery files are
        not kept waiting for it (`Loading.cancel`, `fs.loadUntil` reading
        in steps of `load_step`); no buffer can be closed during a load,
        since the keys typed meanwhile are held for it
  - [x] S: a CI job running the tests with the thread sanitizer
        (Linux), shown once by hand to catch a deliberate race (`tsan`,
        `-Dsanitize-thread=true`); its first run found a test sharing a
        `FailingAllocator` with a load's thread
  - A crash journal: every change set appended, bounded, to a file
    beside the document (named as `fs/temp.zig` names its temporary
    files), removed on a save or a clean quit, so a crash of any kind
    loses at most the last change. In pieces:
    - [x] S: one change set as a record (`journal/record.zig`), with a
          CRC-32; a record cut short, damaged or out of order is torn,
          checked against the bytes present before allocating
    - [x] S: the journal's header: what the text it starts from was (its
          length and a hash), so a replay knows the file it applies to
          (`journal/header.zig`: a versioned magic, the length, XxHash64
          and a CRC-32; another version is said, never misread)
    - [x] S: the journal file beside the document (`fs/journal.zig`):
          hidden and named after it (`.notes.txt.journal`), created
          exclusive and owner-only, never over one a crash left; each
          change set appended and synced, refused whole past
          `max_journal` (1 GiB), nothing written after a refusal or a
          failed write; removed, or closed and kept
    - [x] S: a document keeps the change sets applied to it, when asked
          (`edit/applied.zig`, `Document.keepApplied`): edits, undos as
          their inverses and redos, in order, so replaying them gives its
          text; out of memory loses the sets, never the edit
    - [x] S: the editor keeps one per document with a file
          (`app/journaling.zig`): created on the first change, appended
          to on every change set (undo and redo included, a parked
          buffer's too), started again from the saved text once a save
          is in (with the changes made while it was written), removed
          on a quit or a close and kept when the session ends any other
          way; a journal it cannot create, that fills up or whose sets
          ran out of memory is said once, and editing goes on until the
          next save starts it again
    - [x] S: a journal replayed (`journal/replay.zig`): refused for any
          text but the one its header names, its change sets applied in
          order, stopped at the first record torn or not fitting the
          text (bounds, order, the final newline, a size limit), what
          came before kept; and read back from beside its document
          (`fs.journal.read`, bounded by `max_journal`)
    - [x] S: opening a file that has a journal says so; `:recover`
          replays it into the buffer as one change that undoes, and
          `:recover!` deletes it unread; one written against other
          contents than those on disk is refused and said, never
          trusted blindly, and left where it is; until then the buffer
          keeps no journal of its own, and a save or quit leaves it
    - [x] S: `:recover` reads and replays on the event loop: a journal
          near `max_journal` (1 GiB) freezes typing while it is read;
          read it off the loop as `:e` reads a file. Read and replayed
          on a worker (`recovering.zig`) onto a copy of the text, the
          keys typed meanwhile held as for a load; a quit or hang-up
          stops the read and leaves the journal as it was
  - A supervisor: caca starts as a small parent holding the
    terminal's settings and runs the editor as its child; when the
    child dies by a signal its panic handler cannot catch, the parent
    restores the terminal and names the journal; suspending, resizes
    and exit codes pass through unchanged. In pieces:
    - [x] S: what the parent does with the child's wait status
          (`app/supervise.zig`, pure): an exit passes its code through;
          a death by a signal is said, naming the journal beside the
          file it was started on (or pointing to any other file's),
          with the shell's code (128 plus the signal); a stop is
          followed
    - [x] S: the parent itself (`app/supervising.zig`): forked before
          the terminal is touched, and only when it is one; `waitpid`
          in the parent; after a death by a signal, the terminal's
          settings and modes put back and `supervise.say` written, with
          exit code 128 plus the signal. It had to take job control
          with it, or Ctrl-z and `kill <parent>` would have broken: the
          editor stopping stops the parent (the shell sees the job stop,
          `fg` continues both), and SIGHUP, SIGINT, SIGQUIT, SIGTERM and
          SIGTSTP sent to the parent go on to the editor; resizes reach
          both (one process group). Tested by forking the test process
          with a child that only exits, dies or stops; checked by hand
          in tmux: `kill -9` of the child, Ctrl-z and `fg`, `kill -TSTP`
          and `kill -TERM` of the parent, a resize
    - [x] S: the parent killed (`kill -9` of the parent) leaves the
          editor running, orphaned, beside the shell's prompt: on Linux
          ask for SIGHUP when the parent dies (`PR_SET_PDEATHSIG`), so
          the editor writes its recovery files and ends
    - [ ] S: the same on macOS and FreeBSD, which have no
          `PR_SET_PDEATHSIG` (FreeBSD's `procctl(PROC_PDEATHSIG_CTL)`
          is the same request; macOS needs the parent gone noticed,
          `getppid` changing, at the editor's next wake)
    - [x] S: the supervised binary on a pseudo-terminal end to end
          (`tests/terminal_test.zig` runs the editor in a thread, which
          cannot fork): `kill -9` of the child leaves a cooked terminal,
          the message and exit code 137
- **PR: system clipboard through OSC 52 (write only)**
  - [ ] S: yank also copies to the system clipboard
  - [ ] S: a history of the last yanks, to paste an older one
- **PR: command line**
  - [ ] S: `caca file:12` and `caca +12 file` open at line 12
- **PR: smart-case search**
  - [ ] S: a pattern without capitals matches either case, one with
        capitals matches exactly
- **PR: reflow**
  - [ ] S: rewrap the selected paragraphs to a width, keeping their line
        prefix (indentation, `//`, `#`, `>`)
- **PR: macros.** Kakoune, Helix, Neovim and Vim record keys into a
  register and replay them ("Still behind").
  - [ ] M: record the keys typed into a register, replay them with a
        count, as one undo step; the keys chosen in `docs/keys.md` first
- **PR: mouse**
  - [ ] M: click to place a selection, drag to extend
  - [ ] S: wheel to scroll
- **PR: shell filters, off the event loop**, each a child process
  watched from its own thread, following the rules of "concurrency and
  crash safety"
  - [ ] M: run a command on its own thread, bounded output, cancelled by
        `Esc`
  - [ ] S: `|` replaces each selection with its output
  - [ ] S: `!` inserts the output and `Alt-|` only runs the command
- **PR: kitty keyboard protocol, with legacy fallback.** The legacy
  encoding cannot tell Esc from the start of an Alt key without the
  25 ms timeout, nor Ctrl-i from Tab or Ctrl-m from Enter.
  - [ ] S: probe for it and fall back cleanly
  - [ ] M: decode its key events
- **PR: large files.** Today the text is one contiguous array, and every
  edit rebuilds it and its line index, so an edit costs the size of the
  file.
  - [ ] S: a benchmark of typing into a 100 MB file (by hand, in
        ReleaseSafe: about 100 ms a key on the 100 MB log, 35 ms on the
        31 MB CSV, 50 ms with 1000 cursors there)
  - [ ] M: a piece table behind the `buffer::Buffer` interface
  - [ ] M: its line index; `Buffer`'s API is unchanged, so `edit/` does
        not change
  - [ ] S: the benchmark again, with the numbers in the PR
  - [ ] M: open files past `max_file` (256 MiB, so a 1 GiB file is
        refused today; Helix opens it in 0.85 s and 1.2 GiB, Vim in
        1.3 s and 1.2 GiB, see "Measured"), with the new limit tested at
        it and one past it, and the `zig build compare` row again
- **PR: searches off the event loop**, on a snapshot of the piece table
  (pieces never change once written, so a snapshot copies no text),
  following the rules of "concurrency and crash safety". Today they run
  on the loop within `max_steps`, which caps how much of a large file
  one search can cover: on the 100 MB log, a pattern that starts with a
  class (`[0-9]+ZZ`, `\d+ZZ`) stops after 1.5 s with "too much work for
  this regex" where the answer is "not found", while a literal one
  misses all 100 MB in 129 ms.
  - [ ] M: `/`, `?`, `s`, `S` and `Alt-k` run on their own thread
  - [ ] S: `Esc` cancels them; raise the step bound
- **PR: memory.** Done: caca uses the least memory in every row of
  "Measured" (Neovim's with its child process counted).
  - [x] S: startup: 11.2 MiB went mostly to mimalloc's reservations;
        mimalloc v3.7.2 starts in 3.2 MiB, under Kakoune's 6.7, and holds
        1 MiB in 5.0 and a 10 MiB line in 23.3 (the note under
        "Measured")
  - [x] S: selections: 10,000 took 23.5 MiB to Kakoune's 16.6 (55.8
        before mimalloc v3.7.2), most of it undo history: each key typed
        at them kept 1.3 MB, the change set, its inverse and the
        selections before and after (32 bytes each a selection). A group
        now keeps only the selections at its edges, the only ones undo
        and redo restore: 17.8 MiB, measured with `zig build compare`
  - [x] S: selections: the 0.65 MB a key typed at 10,000 selections still
        kept was its change set and the inverse; undo now works the
        inverse out from the change set and the text it replaced: 14.3
        MiB, under Kakoune's 16.6, measured with `zig build compare`
  - [x] S: files: 100 MiB held in 219 MiB, to Helix's and Vim's 135:
        the bytes read were copied into the buffer, so a file was held
        twice while it loaded. The buffer now takes the bytes read
        (`Buffer.initOwned`): 117.3 MiB, and a 10 MiB line 13.4 MiB
        to Kakoune's 26.6, measured with `zig build compare`
- **PR: speed.** The rows of "Measured" another editor wins on time.
  - [ ] S: a key answered in 0.37 ms to Vim's 0.09, Kakoune's 0.12 and
        Neovim's 0.33 (2026-12-16; 0.62 to Vim's 0.40 on 2026-11-15):
        profile one Down on the 1 MiB file and cut what a frame does
        that it need not (mimalloc v3.7.2 made it 0.06 ms slower, 0.68
        to 0.74 on the slower host: look at its purges first)
  - [ ] S: the first key typed at 10,000 selections went from 2.24 ms to
        2.84 with mimalloc v3.7.2 (the next ten did not): find what that
        first edit allocates and why it costs more now
  - [ ] S: 100 MiB opened in 108 ms to Helix's 105: profile the load
        (reading, the line index, the first frame)
- **PR: grapheme clusters per UAX #29** (emoji ZWJ sequences, regional
  indicators) instead of code point and combining marks. Under tmux,
  which draws a ZWJ sequence or an emoji with its skin tone as one
  character, moving over them in `unicode.txt` leaves a second copy of
  🏽 and 👧 on screen.
  - [ ] M: the break property table, derived from the Unicode data
  - [ ] M: cursor movement and drawing by cluster
- **PR: configuration file**
  - [ ] M: load and validate it (tab width, scroll-off, colors), bounded
  - [ ] S: key mappings from it
- **PR: key hints**
  - [ ] S: after a prefix (`g`, `v`, `"`, `Alt-i`), show the keys that
        can follow and what they do, from the keymap itself
- **PR: undo tree and selection history**
  - [ ] M: browse the undo tree
  - [ ] S: selection history (`Alt-u`, `Alt-U`)
- **PR: latency in CI**
  - [ ] S: a benchmark of keypress-to-frame time and startup on a large
        file, in ReleaseSafe, reported on every run
- **PR: the field validation pass that closes Phase 2**
  - [ ] M: every scenario of `docs/field-validation.md`, with those Phase 2 added
  - [ ] S: against the other editors' current releases ("Against the other
        editors" in `docs/field-validation.md`): "Measured", "Features" and
        "Still behind" redone, an item for every row caca loses

## Phase 3: code awareness

- [ ] **Syntax highlighting through Tree-sitter** via C interop in Zig
      (`extern fn` declarations, the runtime compiled by `build.zig` from
      source like mimalloc). Needs maintainer agreement first: it would be
      the second dependency exception (see `AGENTS.md`). Plan:
  - [ ] issue agreeing on the dependency, its pinning and its limits
  - [ ] `src/syntax/`: the only code calling `ts_*`, with an allocator
        bridge (`ts_set_allocator`) so it uses our allocators
  - [ ] incremental reparse from our change sets (`ts_tree_edit`)
  - [ ] highlight queries mapped to theme faces, off the event loop for
        large files, bounded parse time
  - [ ] grammars compiled in per language, tests on malformed input
  - [ ] the language picked from the file name, or forced by `--language`
- [ ] Indentation per language
- [ ] Language server client, off the loop: diagnostics, go to definition
      and references, hover, completion, document symbols, formatting
- [ ] Git: change markers in the gutter against `HEAD`, and blame for the
      current line, off the loop
- [ ] Auto-pairing of brackets and quotes
- [ ] The field validation pass that closes Phase 3 (`docs/field-validation.md`), with
      its measurement against the other editors

## Phase 4: polish

- [ ] Splits and windows, and a centered view on wide screens
- [ ] Scrollbars and smooth scrolling
- [ ] Themes (light and dark), true color with 256-color fallback, and
      VS Code themes imported
- [ ] The kitty text sizing protocol
- [ ] Accessibility (see `ACCESSIBILITY.md`): honor `NO_COLOR`, show
      which text is selected without relying on color, and a screen
      reader mode that announces changes instead of redrawing the grid
- [ ] Session restore, the open buffers and their places brought back
      on the next start (unsaved changes are the crash journal's, Phase 2)
- [ ] Saving a file you cannot write (owned by root) without restarting
      the editor
- [ ] Android under termux, checked in CI or by hand
- [ ] An integrated terminal and remote control over a socket (flow has
      both): decide whether caca wants them
- [ ] Plugins: programs the editor starts, over a bounded, versioned
      message protocol shared with shell filters, the language server
      client and remote control. Plugin edits are change sets against a
      buffer version, always undoable. Custom motions and text objects
      come from the configuration file, not from plugins.
- [ ] Persistent undo: history saved beside the file (bounded, checked
      against the file's contents before use, never trusted blindly)
- [ ] Command palette: every `:` command and key action, searchable by
      name, showing its binding
- [x] Local installs for everyday use: `make install` (ReleaseSafe
      with LTO) and `make optimized-install` (also laid out by
      `llvm-bolt` from scripted sessions, `scripts/bolt.sh`)
- **PR: weekly releases**, brought ahead of the phase at the
  maintainer's request (2026-11-15). Versions follow the phases: each
  weekly release bumps the patch, and a phase closing sets the minor
  through a `Release-As:` footer (Phase 2 gives 0.2.0, Phase 3 0.3.0,
  Phase 4 1.0.0); a security fix (`fix(security): …`) releases at once.
  The first version, 0.1.121 on 2026-12-16, is the points completed so
  far counted into the patch (the yardstick's 1, Phase 0's 14, Phase 1's
  43, Phase 2's 61 and Phase 4's 2), the minor 1 being Phase 1 closed:
  everything of Phases 0 and 1 is done. It is written in build.zig.zon
  alone: the Nix flake and package read it from there (`nix/version.nix`),
  and `caca --version` says it with the commit, the compiler, and the
  optimize, LTO, mimalloc-secure and target options the build took.
  - [x] M: the release tool, `zig build release` (`src/release/`): whether
        a run releases (weekly, at once for a security fix, a
        `Release-As:` footer or a missed week), the next version, the
        changelog section from the Conventional Commits, and the version
        in build.zig.zon, the Homebrew formula and the PKGBUILD
  - [ ] M: publishing: CHANGELOG.md, the release job on a weekly
        schedule, a write deploy key the `main` ruleset lets through,
        Debian and RPM packages from the static musl builds, a Homebrew
        formula and an Arch PKGBUILD, each built and installed in CI; a
        field validation pass with the 1 GB log (`BIG=1`) and the
        measurement against the other editors before every major release
  - [ ] S: the release builds laid out by BOLT, as `make
        optimized-install` lays out the local one
- [ ] The field validation pass that closes Phase 4 (`docs/field-validation.md`), with
      its measurement against the other editors
