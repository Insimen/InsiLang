# Gregorian dates and Unix days

Combine [io.insi](io.insi) and [calendar.insi](calendar.insi) before
your program. The calendar uses Gregorian rules throughout years 1 to
9999, including dates before the historical calendar change. Day zero
is **1970-01-01 UTC**. A signed day counts whole calendar days from this
date. No clock access, time-zone lookup or conversion to seconds occurs.

| Call | Result |
| --- | --- |
| `is_leap_year(year)` | 1 for a supported leap year, otherwise 0 |
| `date_valid(year, month, day)` | 1 for a valid date, otherwise 0 |
| `days_from_civil(year, month, day)` | Signed day number, inclusive range −719162 through 2932896 |
| `civil_from_days(days)` | Three integers in the order `[year, month, day]` |
| `write_date(index, year, month, day)` | Write ten ASCII bytes in `YYYY-MM-DD` form and return `index + 10` |

Months and days start at 1. The two predicates accept any signed
integer arguments. Conversion and formatting reject out-of-range
arguments. Use `date_valid` before conversion to handle invalid input
yourself. The writer preserves leading zeros and adds no newline.

## Example

This program prints `1969-12-31` followed by a line feed.

```insi
fn main(n)
    let day = days_from_civil(1970, 1, 1) - 1
    let date = civil_from_days(day)
    write_lf(write_date(0, at(date, 0), at(date, 1), at(date, 2)))
```

Both conversions take constant time. A March-based year puts the leap
day last, and each 400-year cycle contains 146,097 days. Shifting the
origin by 719,468 days keeps the divisions nonnegative even before the
epoch. Only `civil_from_days` allocates an array, using four arena words
including the length. The other operations use no arrays or scratch slots.

## Run the tests

Continue in the [native build session](../../compiler/README.md)
from the repository root on Linux x86-64. The [test program](../../compiler/tests/calendar.insi)
checks the supported endpoints, the day before the epoch, leap and
common centuries, and both ends of every month from 1800 through 2199.

```sh
set -euo pipefail
cat stdlib/native/io.insi stdlib/native/calendar.insi compiler/tests/calendar.insi \
    | "$work/insic" > "$work/calendar"
chmod 700 "$work/calendar"
"$work/calendar" < /dev/null
```

Expected output

```text
0001-01-01
1900-03-01
1969-12-31
1970-01-01
2000-02-29
2100-03-01
9999-12-31
Month boundaries checked = 9600
```

One through four input bytes select four failure cases. They attempt
to convert 1900-02-29, decode day −719163, format 2000-04-31 and decode
day 2932897, respectively. Each must exit with status 2 and leave stdout
empty, even with a byte already buffered.

```sh
status=0
printf x | "$work/calendar" > "$work/out" || status=$?
test "$status" -eq 2
test ! -s "$work/out"
status=0
printf xx | "$work/calendar" > "$work/out" || status=$?
test "$status" -eq 2
test ! -s "$work/out"
status=0
printf xxx | "$work/calendar" > "$work/out" || status=$?
test "$status" -eq 2
test ! -s "$work/out"
status=0
printf xxxx | "$work/calendar" > "$work/out" || status=$?
test "$status" -eq 2
test ! -s "$work/out"
```
