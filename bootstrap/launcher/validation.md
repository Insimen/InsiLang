# Validate the Linux file command

From the repository root on Linux x86-64, use this recipe to verify the
[launcher](README.md) and its embedded evaluator, then run ten synthetic
file cases. It operates in a temporary local directory and does not
install the command. The separate [stream recipe](stream.md) verifies
an input larger than the ordinary command allows. The [source-composition
recipe](compose.md) covers the separate compile-only command.

```sh
(
    set -eu
    export LC_ALL=C
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    qa=$(mktemp -d ./.insi-launcher-qa.XXXXXXXX)
    qa=$(cd "$qa" && pwd -P)
    mkdir "$qa/work" "$qa/work/directory"
    trap 'rm -f -- "$qa/insi" "$qa/work/model.insi" "$qa/work/input.txt" "$qa/work/output.txt" "$qa/work/bad.txt" "$qa/work/input-link" "$qa/work/output-link" "$qa/work/oversize.txt" "$qa/work/stdout" "$qa/work/stderr"; rmdir -- "$qa/work/directory" "$qa/work" "$qa"' 0

    tr 'a-f' 'A-F' < bootstrap/launcher/linux-x86_64.hex |
        basenc --base16 --decode > "$qa/insi"
    if ! printf '%s  %s\n' '866e489b3cc1a2267dac5221e3360e2e27f5be413e930d2a72fad99bf3c222a8' "$qa/insi" |
        sha256sum --check --status; then
        printf '%s\n' 'InsiLang launcher checksum failed. Use the launcher file from this same Git revision.' >&2
        exit 2
    fi
    test "$(wc -c < "$qa/insi")" -eq 18679
    test "$(dd if="$qa/insi" iflag=skip_bytes,count_bytes skip=3607 count=10179 status=none |
        sha256sum)" = 'd2d4ba495bd1a0643750cd09a2e582a8f1cec1347d32e5e1f69037c8e2eb3bd5  -'
    chmod 700 "$qa/insi"
    "$qa/insi" --help | grep -F 'insi stream MODEL DATA OUTPUT'
    test "$("$qa/insi" --version)" = 'insi 0.0.0-dev (Linux x86-64)'
    status=0
    "$qa/insi" --help extra > "$qa/work/stdout" 2> "$qa/work/stderr" || status=$?
    test "$status" -eq 2 && test ! -s "$qa/work/stdout"
    grep -Fx 'Usage: insi run MODEL INPUT OUTPUT' "$qa/work/stderr"
    cp -- bootstrap/evaluator/classify.insi "$qa/work/model.insi"
    cp -- examples/support_queue/invocations.txt "$qa/work/input.txt"
    cd "$qa/work"

    expect_refusal() {
        expected=$1
        shift
        if ../insi run "$@" > stdout 2> stderr; then
            return 1
        else
            test "$?" -eq 2
        fi
        test ! -s stdout
        printf '%s\n' "$expected" | diff -u - stderr
    }
    expect_decisions() {
        printf '%s\n' prioritize 'standard queue' 'standard queue' prioritize |
            diff -u - output.txt
    }

    ../insi run model.insi input.txt output.txt > stdout 2> stderr
    test ! -s stdout && test ! -s stderr
    test "$(stat -c '%a' output.txt)" = 600
    expect_decisions
    expect_refusal 'Output already exists; nothing was replaced.' model.insi input.txt output.txt
    expect_decisions

    printf '%s\n' 'classify_text([1,8,-12],[18,3,0])' 'classify_text([1],[2,3])' > bad.txt
    expect_refusal 'Invocation record 2: Weights and features must have the same length.' \
        model.insi bad.txt output.txt
    expect_decisions
    expect_refusal 'Invocation record 2: Weights and features must have the same length.' \
        model.insi bad.txt must-not-exist.txt
    test ! -e must-not-exist.txt

    ln -s -- input.txt input-link
    expect_refusal 'The model and data must be readable regular files, not links or directories.' \
        model.insi input-link must-not-exist.txt
    expect_refusal 'The model and data must be readable regular files, not links or directories.' \
        model.insi directory must-not-exist.txt
    ln -s -- absent-target output-link
    expect_refusal 'Output already exists; nothing was replaced.' model.insi input.txt output-link
    test -L output-link
    test ! -e absent-target
    expect_refusal 'Use three filenames in the working directory, without slashes or control characters.' \
        model.insi ./input.txt must-not-exist.txt

    printf '%4097s' '' > oversize.txt
    expect_refusal 'The framed input or evaluator output exceeds its byte limit.' \
        model.insi oversize.txt must-not-exist.txt
    expect_refusal 'The model and data must be readable regular files, not links or directories.' \
        model.insi unavailable.txt must-not-exist.txt
    test ! -e must-not-exist.txt
    printf '%s\n' 'Ten Linux launcher checks passed.'
)
```

This checks artifact identity, help/version and the supported file command. The separate
[direct evaluator validation](../evaluator/validation.md) tests the ordinary
language subset. InsiLang source still cannot invoke the launcher’s file APIs.

## Inspect the child limits and wall deadline

This complementary test uses GNU `dd`, `timeout`, `ps`, and a local
FIFO to fill standard error. A benign invalid last row intentionally
blocks the evaluator when it tries to report the mistake. The test
reads `/proc` metadata only for the exact evaluator descended from
its own synthetic launcher. It does not signal unrelated processes.
The five-second outer timeout is a test safety net; status 124 from it
cannot pass the test. The launcher itself must enforce the two-second
watchdog and return status 2, preserving both absent and existing
destinations. Standard error is already full, so an additional timeout
message need not be printed.

```sh
(
    set -eu
    export LC_ALL=C
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    qa=$(mktemp -d ./.insi-guard-qa.XXXXXXXX)
    qa=$(cd "$qa" && pwd -P)
    trap 'rm -f -- "$qa/insi" "$qa/model.insi" "$qa/data.txt" "$qa/errors" "$qa/stdout" "$qa/observed" "$qa/output.txt"; rmdir -- "$qa"' 0

    tr 'a-f' 'A-F' < bootstrap/launcher/linux-x86_64.hex |
        basenc --base16 --decode > "$qa/insi"
    if ! printf '%s  %s\n' '866e489b3cc1a2267dac5221e3360e2e27f5be413e930d2a72fad99bf3c222a8' "$qa/insi" |
        sha256sum --check --status; then
        printf '%s\n' 'InsiLang launcher checksum failed. Use the launcher file from this same Git revision.' >&2
        exit 2
    fi
    chmod 700 "$qa/insi"
    cd "$qa"
    printf '%s\n' 'fn sum(a,b)' '    a + b' > model.insi
    printf '%s\n' 'sum(20,22)' 'sum(1)' > data.txt
    mkfifo errors
    exec 8<>errors
    while dd if=/dev/zero of=errors bs=4096 count=1 oflag=nonblock status=none 2>/dev/null; do :; done

    verify_timeout() {
        (
            exec timeout --kill-after=1s 5s ./insi run model.insi data.txt output.txt \
                8>&- >stdout 2>errors
        ) &
        supervisor=$!
        observed=no
        for slot in $(seq 1 45); do
            for launcher in $(ps -o pid= --ppid "$supervisor" || :); do
                for child in $(ps -o pid= --ppid "$launcher" || :); do
                    name=$(tr -d '\000' < "/proc/$child/cmdline") || continue
                    test "$name" = insi-evaluator || continue
                    if grep -Eq '^Max cpu time +1 +1 +seconds' "/proc/$child/limits" &&
                       grep -Eq '^Max file size +4096 +4096 +bytes' "/proc/$child/limits" &&
                       grep -Eq '^Max core file size +0 +0 +bytes' "/proc/$child/limits" &&
                       grep -Eq '^Max address space +33554432 +33554432 +bytes' "/proc/$child/limits" &&
                       grep -Eq '^NoNewPrivs:[[:space:]]+1$' "/proc/$child/status"; then
                        observed=yes
                        printf '%s\n' "$child" > observed
                        break 2
                    fi
                done
            done
            test "$observed" = no || break
            sleep .02
        done
        status=0
        wait "$supervisor" || status=$?
        test "$observed" = yes
        test "$status" -eq 2
        test ! -s stdout
        test ! -e "/proc/$(cat observed)"
    }

    verify_timeout
    test ! -e output.txt
    printf '%s\n' 'Original result stays here.' > output.txt
    verify_timeout
    printf '%s\n' 'Original result stays here.' | diff -u - output.txt
    exec 8>&-
    printf '%s\n' 'Native child limits, timeout, and preserved destination verified.'
)
```

## Run advanced models with the same file command

This tests one matrix-vector model and the cached two-layer source, using
only the consolidated launcher. A late rejected record is checked both
with an absent destination and with an existing result that must stay
unchanged.

```sh
(
    set -eu
    export LC_ALL=C
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    qa=$(mktemp -d ./.insi-ai-qa.XXXXXXXX)
    qa=$(cd "$qa" && pwd -P)
    trap 'rm -f -- "$qa/insi" "$qa/model.insi" "$qa/input.txt" "$qa/output.txt" "$qa/err" "$qa/out"; rmdir -- "$qa"' 0

    tr 'a-f' 'A-F' < bootstrap/launcher/linux-x86_64.hex |
        basenc --base16 --decode > "$qa/insi"
    if ! printf '%s  %s\n' '866e489b3cc1a2267dac5221e3360e2e27f5be413e930d2a72fad99bf3c222a8' "$qa/insi" |
        sha256sum --check --status; then
        printf '%s\n' 'InsiLang launcher checksum failed. Use the launcher file from this same Git revision.' >&2
        exit 2
    fi
    chmod 700 "$qa/insi"
    cp -- bootstrap/vector/dense_vector.insi "$qa/model.insi"
    cp -- bootstrap/vector/vectors.txt "$qa/input.txt"
    (cd "$qa" && ./insi run model.insi input.txt output.txt)
    printf '%s\n' '[185,-42,51]' '[-42,185,25]' '[-50,125,10]' | diff -u - "$qa/output.txt"

    cp -- bootstrap/vector-cache/two_layer.insi "$qa/model.insi"
    cp -- examples/two_layer/invocations.txt "$qa/input.txt"
    rm -- "$qa/output.txt"
    (cd "$qa" && ./insi run model.insi input.txt output.txt)
    test "$(stat -c '%a' "$qa/output.txt")" = 600
    expected_scores() {
        printf '%s\n' '[140,20]' '[40,40]' '[120,-60]' '[0,0]'
    }
    expected_scores | diff -u - "$qa/output.txt"

    printf '%s\n' 'two_layer([0,100,100],[1])' >> "$qa/input.txt"
    refused() {
        status=0
        (cd "$qa" && ./insi run model.insi input.txt "$1") > "$qa/out" 2> "$qa/err" ||
            status=$?
        test "$status" -eq 2
        test ! -s "$qa/out"
        printf '%s\n' 'Invocation record 5: Hidden width must be positive.' | diff -u - "$qa/err"
    }
    refused unseen.txt
    test ! -e "$qa/unseen.txt"
    refused output.txt
    expected_scores | diff -u - "$qa/output.txt"
    printf '%s\n' 'Unified matrix and cached-model files match; invalid later input published nothing.'
)
```
