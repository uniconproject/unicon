# Security Policy

## Reporting a vulnerability

Please report security problems privately, by email to
[to.jafar@gmail.com](mailto:to.jafar@gmail.com), rather than in a public issue or pull
request. Include what is needed to reproduce the problem: a short Unicon program, the input it
reads or the server it talks to, and the commit or release you used.

You can expect an acknowledgement within a few days. Fixes are made on the `master` branch and
appear in the next release.

## What counts as a vulnerability

Unicon is a general-purpose programming language, so a Unicon program is trusted: it can run
commands, load libraries, and open files and connections, and none of that is a vulnerability.
What must hold is that the run-time system stays memory-safe for any data a program handles,
whether it comes from the network, from a file, or as an argument to a built-in function, and
that the translator, linker and compiler cannot be made to run code or corrupt memory by the
contents or the name of a source file.

[`.oss-scanner/threat_model.md`](.oss-scanner/threat_model.md) describes the boundaries in
more detail, and how we rate the severity of a report.

## Automated scanning

Unicon is enrolled in Anthropic's [OSS Scanner](https://red.anthropic.com/oss-scanner/). The
files in [`.oss-scanner/`](.oss-scanner/) describe how the scanner builds Unicon and what it
should look for.
