# Verify the experimental byte emitter

Run from the repository root on Linux x86-64. This block uses standard shell tooling, GNU coreutils and `readelf`. It writes only to two newly created temporary directories. It runs only the three local generated examples after matching their pinned, known digests. These executables do not need network access, arguments, input, or installation. Do not execute artifacts from untrusted source or data. If the environment denies execution, stop; the example needs normal native execution permission.

```sh
(
    set -eu
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    src="$PWD/bootstrap/bytes"
    first=$(mktemp -d ./.insi-bytes-a.XXXXXXXX)
    second=$(mktemp -d ./.insi-bytes-b.XXXXXXXX)
    cleanup() {
        rm -f -- "$first/seed" "$first/result" "$first/err" "$first/changed" \
            "$first/edited" "$first/invalid.out" "$first/words" "$first/expect"
        rm -f -- "$second/seed" "$second/result" "$second/err"
        rmdir -- "$first" "$second"
    }
    trap cleanup 0

    check_hash() {
        printf '%s  %s\n' "$1" "$2" | sha256sum --check --status
    }
    build() (
        cd "$1"
        tr 'a-f' 'A-F' < "$src/linux-x86_64.hex" | basenc --base16 --decode > seed
        check_hash d2716b2e8394d7857a763152f4f8bf71a25f92595384bc5de8039f6291bcff8a seed
        chmod 700 seed
        { cat "$src/exit.insi"; printf '%s\n' '%%'; cat "$src/exit42.txt"; } |
            ./seed > result 2>err
        test ! -s err
        test "$(wc -c < result)" -eq 192
        check_hash 13bf622da57ffc6301fb7039ee99d73964955149fde201698f59a0a8b6a95717 result
    )
    run_for_status() {
        chmod 700 "$1"
        status=0
        "$1" || status=$?
        test "$status" -eq "$2"
    }

    build "$first"
    build "$second"
    cmp -- "$first/result" "$second/result"
    readelf -hW -lW "$first/result"
    run_for_status "$first/result" 42

    { cat "$src/exit.insi"; printf '%s\n' '%%'
      sed 's/^exit_setup(42)$/exit_setup(17)/' "$src/exit42.txt"; } |
        "$first/seed" > "$first/changed"
    check_hash 51bfbe2e6a1433e5435138338cae367188ea3c8d603863b2af7d63e90eaeef66 "$first/changed"
    run_for_status "$first/changed" 17

    { sed 's/let code = nonnegative(status)/let code = nonnegative(status) + 1/' "$src/exit.insi"
      printf '%s\n' '%%'; cat "$src/exit42.txt"; } |
        "$first/seed" > "$first/edited"
    check_hash 930f15fd0872d02e8537b35fd0c44898cef796aeada7a6628a3e277bb1190c44 "$first/edited"
    run_for_status "$first/edited" 43

    status=0
    { cat "$src/exit.insi"; printf '%s\n' '%%'; cat "$src/exit42.txt"
      printf '%s\n' 'exit_setup(256)'; } |
        "$first/seed" > "$first/invalid.out" 2> "$first/err" || status=$?
    test "$status" -eq 2
    test ! -s "$first/invalid.out"
    printf '%s\n' 'Invocation record 25: Exit status must be 0 to 255.' |
        diff -u - "$first/err"

    printf '%s\n' 'fn next(value) -> i64le' '    value + 1' '%%' 'next(255)' 'next(-2)' |
        "$first/seed" > "$first/words"
    printf '\000\001\000\000\000\000\000\000\377\377\377\377\377\377\377\377' > "$first/expect"
    cmp -- "$first/expect" "$first/words"

    status=0
    printf '%s\n' 'fn binary(value) -> i64le' '    value' \
        'fn integer(value)' '    value' '%%' 'binary(3)' 'integer(4)' |
        "$first/seed" > "$first/invalid.out" 2> "$first/err" || status=$?
    test "$status" -eq 2
    test ! -s "$first/invalid.out"
    printf '%s\n' 'Invocation record 2: Raw i64le results cannot be mixed with integer or text results.' |
        diff -u - "$first/err"

    rows() {
        printf '%s\n' 'fn word(value) -> i64le' '    value' '%%'
        i=0
        while test "$i" -lt "$1"; do
            printf '%s\n' 'word(0)'
            i=$((i + 1))
        done
    }
    rows 32 | "$first/seed" > "$first/words"
    test "$(wc -c < "$first/words")" -eq 256
    status=0
    rows 33 | "$first/seed" > "$first/invalid.out" 2> "$first/err" || status=$?
    test "$status" -eq 2
    test ! -s "$first/invalid.out"
    printf '%s\n' 'Invocation record 33: Invocation batch exceeds 32 records.' |
        diff -u - "$first/err"
    printf '%s\n' 'Binary bootstrap checks passed.'
)
```

The expected generated ELF has no headers for named sections and no dynamic loader, one 192-byte read-execute load segment, and a non-executable stack declaration. It exits without I/O. The exit status is in byte 182 (zero-based). The seed is independently digest-checked, not rebuilt by these commands. The two fresh directories test deterministic output from the same reviewed inputs; source and data edits separately test that the result is computed.

The core evaluator continues to use its original fixed scratch, standard I/O and bounded workload. Binary results reuse up to 256 bytes of the existing result buffer; none of the output is executed by the runner. The ordinary evaluator and file launcher do not accept this raw-output annotation. Neither this document nor the digest is an assurance of production security or portability.
