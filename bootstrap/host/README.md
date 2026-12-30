# Optional native host adapters

A host can run an adapter and pass the result to InsiLang as input. Programs have no
built-in clock or host interface. The `insi run`, `insi stream`, and `insi compose`
commands never load an adapter themselves.

## Monotonic milliseconds v0

| Direction | Wire |
| --- | --- |
| Request | Exactly ASCII `mono-ms` followed by one LF and EOF. One request per process. |
| Success | One canonical nonnegative signed-64-bit decimal integer followed by LF; exit zero. |
| Failure | Nonzero exit; no standard output on invalid/incomplete requests or before a valid result. |

This exact request belongs to the experimental v0 clock contract. It
never selects a different capability or samples a newer interface by
fallback. An incompatible future contract needs a separate explicit
request. The scalar bytecode's version marker is unrelated.

The origin is unspecified. Compare readings only from the same host,
native backend, and clock scope; the value is not a date, wall time or
network time. The contract does not promise behavior across suspend,
reboot, a clock-scope change, or transport between hosts. The host
must validate and explicitly supply values to the Insi program.

- [Linux x86-64 native adapter and Insi elapsed-time example](linux-clock.md)
- [Apple Silicon macOS native adapter](apple/README.md)
This directory does not provide arbitrary FFI, a common app runtime,
a native GUI, an installer, or a new permission for guest programs.
