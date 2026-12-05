# How we would like reports written

## Layout and length

- About one page, with these sections in this order: Summary, Where (file and function), Reproduction, Why it
  happens, Suggested fix.

## What every report should state

- The commit that was scanned and the build used (`/src` or `/src-asan`).
- Who controls the input: a network peer, the contents of a file, a string or number a program passes to a
  built-in function, or a source file given to the translator.
- A complete Unicon program that shows the problem, as short as it can be made, with the command that builds
  and runs it and the output seen. If a server or an input file is needed, include the script or the bytes.
- Whether the problem was reproduced or only found by reading the code.

## Style

- Plain prose and code blocks. One root cause per report; if the same mistake appears in several places, list
  the places in one report.
- Start the title with the file or component, for example "oref.r: ..." or "libtp: ...".
- Say "Unicon", not "Icon", unless the point is specifically about Icon.
