# Named read-only file capabilities

This Linux x86-64 server module resolves an explicit relative file label to
an inherited descriptor supplied by the trusted caller. It does not resolve
or open a filesystem path. No executable, shell command, or directory access
is derived from the label. Other native targets and WASI are not admitted
by this prototype; their descriptor and capability semantics need separate
verification.

The trusted launch boundary must provision each descriptor as an already-open,
read-only regular file, and bind its exact label to that descriptor in trusted
InsiLang code. The caller must not derive the descriptor or the allowed label
from request bytes, accept arbitrary inherited descriptors, or provision
directories, pipes, devices, or sockets. The module does not establish this
host invariant because the available server fsize and pread primitives
do not expose descriptor kind or identity. This is not a confinement sandbox
for arbitrary InsiLang programs.

For example, with file capability 3 provisioned as data/source.insi:

    let count = cap_read(request, "data/source.insi", 3, 60000, 4096)

A relative label contains 1–192 ASCII bytes. Each slash-separated component
begins with a letter, digit, or underscore, followed by letters, digits,
underscores, hyphens, or periods. Empty, absolute, dot-leading, NUL-containing,
and trailing-slash labels are rejected. Matching is exact and case-sensitive.
There is no normalization or alternate spelling.

The capacity is 0–65,536 bytes and must fit the remaining scalar scratch
space from the specified slot. On success, the function returns the exact
size of the file and fills that many consecutive scratch bytes. On invalid
label or bounds, oversize, failed descriptor I/O, short read, or detected
size change it exits unsuccessfully. Discard scratch/output on every failed
run. A file changing content without changing its size cannot be detected;
the host must provide a stable file if a consistent snapshot is needed.
Bytes beyond the returned length are not initialized by this function.

## Direct path-open prerequisite

A future Linux path-open API should accept a trusted, explicit directory
capability and enforce bounded, explicit-length relative path bytes.
A lexical path check alone does not establish operating-system confinement.
Linux openat2 can enforce resolution beneath a directory, refusing
symlinks and mount crossings. However, ordinary read-only open can open a
device before a later regular-file check. A separate path check or stat
followed by open has a race. No such implementation is exposed here.
A descriptor-stable regular-file admission mechanism, with no device open
side effects, must be proven before adding general path-open. No procfs
reopen or new system dependency is introduced.

WASI path access must use explicit preopened-directory capabilities and
rights, not unrestricted host paths. A separate proof of descriptor-type
validation, refusal behavior, and runtime support is necessary before
enabling it.

## Native regression programs

Compile each of the following with capability_file.insi as the first
source unit, using the Linux x86-64 server compiler built from the same
checkout:

- compiler/server/tests/capability-file.insi: input is the exact
  capability label fixtures/alpha.txt or fixtures/beta.txt, passed through
  stdin. Supply synthetic regular files on read-only FDs 3 and 4,
  respectively. Output must byte-match the selected file, including
  empty and binary files. The test checks guard slots before and after
  its 16-byte buffer. Unknown/malformed labels and files over 16 bytes
  must fail with empty stdout.
- compiler/server/tests/capability-file-bounds.insi: input letters A
  through G exercise the invalid descriptor/slot/capacity checks.
  They must fail before using FD 3; H accepts eight bytes on the last
  scratch slot with empty stdout.
- compiler/server/tests/capability-file-max.insi: input fixture.bin,
  with a 65,536-byte synthetic regular file on FD 3, must emit identical
  bytes, with its preceding guard intact. One extra byte must fail and
  produce no stdout.

In all cases the trusted test launcher must explicitly establish
read-only regular-file descriptors. A closed expected descriptor is a
separate refusal case. No filesystem traversal is performed by these
programs.
