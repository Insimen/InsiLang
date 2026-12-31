# UTC timestamps and signed epoch seconds

Include [io.insi](io.insi), [calendar.insi](calendar.insi), and
[utc.insi](utc.insi) in that order. This module extends the Gregorian
calendar with whole UTC seconds. It does not read a clock, perform
time-zone conversion, or use external dependencies.

The supported interval is **0001-01-01T00:00:00Z** to
**9999-12-31T23:59:59Z**, inclusive. Zero is 1970-01-01T00:00:00Z;
negative seconds are dates before the epoch. Days always have 86,400
seconds, as in POSIX time. Leap seconds are not represented.

| Call | Result |
| --- | --- |
| `utc_datetime_valid(year,month,day,hour,minute,second)` | 1 if all fields are valid, else 0; hour 0–23, minute and second 0–59 |
| `utc_epoch_valid(seconds)` | 1 for −62135596800 through 253402300799, else 0 |
| `utc_to_epoch(year,month,day,hour,minute,second)` | Signed epoch seconds, or −62135596801 for invalid fields |
| `utc_from_epoch(seconds)` | Owned integer vector `[year,month,day,hour,minute,second]`; fails on an out-of-range value |
| `utc_parse(text)` | Exact UTC timestamp to epoch seconds, or −62135596801 on malformed/out-of-range input |
| `utc_shift(seconds,delta)` | Signed second addition, or −62135596801 if the epoch or result is out of range |
| `utc_write(index,year,month,day,hour,minute,second)` | Write 20 ASCII bytes; return index+20, or −1 without writing on invalid input/bounds |
| `utc_write_epoch(index,seconds)` | Same writer contract for an epoch value |

The invalid-epoch sentinel **−62135596801** cannot collide with any
valid epoch. The predicates are safe for all signed 64-bit inputs;
`utc_shift` checks its delta before addition, including signed integer
extrema. Writers check the requested offset (0 through 1048556) and
all input fields before touching the output buffer. Only the listed
functions are the public API; internal helpers assume checked inputs.

`utc_parse` accepts exactly `YYYY-MM-DDTHH:mm:ssZ`: 20 ASCII bytes,
four year digits, two digits per remaining field, uppercase T and Z,
and the fixed separators. This is an intentionally strict UTC subset
of ISO-style timestamps, not a general ISO 8601 or RFC 3339 parser.
Fractional seconds, lowercase separators, offset time zones,
whitespace, year zero, and seconds equal to 60 are rejected.

```insi
fn main(n)
    let epoch=utc_parse("1969-12-31T23:59:59Z")
    if utc_epoch_valid(epoch)
        write_lf(utc_write_epoch(0,utc_shift(epoch,1)))
    else
        fail "Invalid UTC timestamp."
```

The result is `1970-01-01T00:00:00Z` followed by a line feed.
Conversions are constant-time and avoid scalar scratch slots. Parsing,
validation, shifting and direct field formatting allocate no vectors.
Inverse conversion uses the existing calendar's four arena words plus
seven for its owned six-field result; the epoch writer uses that same
conversion. No claim is made about local time, daylight-saving rules,
historical calendar transitions, elapsed SI seconds, leap seconds,
or years outside 1–9999.

## Verify

The independent Python datetime oracle uses known endpoints, random
dates and shifts, Gregorian century boundaries, negative midnight
boundaries, signed integer extremes, malformed bytes and output
preservation. It checks exact status, stdout and stderr for 800 cases,
including a writer at the highest valid output offset.

```sh
bash compiler/tests/test-utc.sh "$INSIC_NATIVE"
INSI_TEST_WASI_BATCH=1 bash compiler/tests/test-utc.sh "$WASI_RUNNER" "$INSIC_WASM"
```

Without the batch option, the WASI test uses the supplied runner for
every case. Python and the optional Node WASI QA host are test-only;
the library is pure InsiLang.
