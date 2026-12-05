# How we would like patches made

## Size and scope of a fix

- Narrow. Fix the fault where it is, in the style of the code around it, and follow a pattern the code base
  already uses in preference to a new helper or a new mechanism. No refactoring and no reformatting.
- Do not narrow the language to close a hole. A fix must not take away something a program could do on purpose,
  or change what a working program sees. Make the run-time system safe for the input it is given: bound the
  copy, check the size, fail or raise the existing run-time error. If the only fix you can see restricts what
  programs may pass, say so in the report and leave the patch out.
- Where the same mistake is repeated, fix every instance.

## Code style

- Most of the run-time system is in `.r` and `.ri` files, which are C with extensions processed by `rtt`. Keep
  to what `rtt` accepts: a C type that `rtt` does not know needs a `typedef` in `src/h/grttin.h`.
- Match the surrounding indentation and brace style. Comments say why, briefly, and only where it is not
  obvious.
- No compiler warnings: the project builds with warnings as errors in CI.

## Tests

- Add a regression test where one is practical: a `.icn` program in the nearest directory under `tests/`, with
  its expected output in that directory's `stand/` (or beside it, where that directory does so).
- `cd tests && make Test` must pass.
- A change that moves line numbers in `src/runtime` needs `make builtins` run in `uni/ulsp`, which regenerates
  `unicon_built_in_functions.icn`; include the result.

## Branch and commit message

- Against `master`.
- Subject in the form "component: what changed", for example "fsys.r: check the length of an expanded ~ path".
  The body says what was wrong and what the fix does, in plain sentences.
- One logical change per commit.
