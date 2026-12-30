# Score sensor patterns with InsiLang

Score the [sample sensor readings](readings.txt) offline with a [nearest-centroid
model](model.insi). The output lists squared distances to **normal**, **cooling**, and
**load**, in that order. The smallest distance identifies the closest pattern. It is
not a probability, and an exact tie is ambiguous.

This is synthetic equipment telemetry, not a diagnostic or controller.
Nothing connects to an actual machine, and the sample is not a
measurement of model accuracy. The four input fields are normalized
integers from 0 to 100: temperature rise, vibration, airflow, and
motor current.

## Run it once

On Linux x86-64, [unpack the repository's development CLI](../../bootstrap/launcher/README.md#unpack-and-try-it)
once. From the repository root:

```sh
(
    set -eu
    work=$(mktemp -d ./.insi-device-health.XXXXXXXX)
    cp -- examples/device_health/model.insi examples/device_health/readings.txt "$work/"
    (cd "$work" && ../insi run model.insi readings.txt scores.txt)
    cmp -- examples/device_health/expected-scores.txt "$work/scores.txt"
    printf 'Saved %s/scores.txt\n' "$work"
    cat -- "$work/scores.txt"
)
```

All twelve scores are in [the reference file](expected-scores.txt).
For example:

| Held-out readings | Scores | Closest |
| --- | --- | --- |
| `[20,16,84,24]` | `[24,7188,7851]` | Normal |
| `[75,25,20,35]` | `[6579,7,8024]` | Cooling |
| `[46,76,67,79]` | `[7134,7478,7]` | Load |
| `[49,21,51,30]` | `[1615,1615,6042]` | Tie |

The model stores one centroid per pattern. Each centroid is the
column-wise arithmetic mean of three labeled rows in
[the separate calibration table](calibration.csv): `[22,18,80,24]`,
`[76,24,22,36]`, and `[45,77,68,81]`. Those rows are not in the
scoring file. To see how the distance works, the first row's distance
to normal is `(20-22)^2 + (16-18)^2 + (84-80)^2 + (24-24)^2 = 24`.
Calibration is fixed for this example; the command runs inference and
does not fit new centers.

Change a line such as `score([20,16,84,24])` to score a new reading
without changing the model. Choose a new output filename each time.
The input file uses invocation records, not CSV. A wrong feature
count or an integer outside 0–100 rejects the whole batch without
publishing results. The CLI also refuses to replace existing files.

This example verified 21 rows in one run; row 22 would exceed the
64-lane result cap (three scores per row). The 4,096-byte combined
frame and 8,192-work limits still apply and may stop other programs
earlier. For a larger file of the same readings, use the separate
[bounded `insi stream` command](../../bootstrap/launcher/stream.md).
Neither example establishes a peak RAM measurement.
