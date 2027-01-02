#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/insi-upgrade.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner='';;
    2) compiler=("$1" "$2"); runner=$1;;
    *) exit 2;;
esac
run() {
    if [[ -n $runner ]]; then "$runner" "$1"; else "$1"; fi
}
for test in websocket-upgrade websocket-upgrade-no-policy websocket-upgrade-guards websocket-upgrade-bounds; do
    cat "$root/stdlib/native/io.insi" "$root/stdlib/web/"{views,request,websocket-handshake,websocket-upgrade}.insi "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
printf 'GET /chat?room=1 HTTP/1.1\r\nHost: server.example.com\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nOrigin: https://example.com\r\nSec-WebSocket-Protocol: chat\r\nSec-WebSocket-Version: 13\r\n\r\n' | run "$work/websocket-upgrade" | cmp - <(printf '%s' 's3pPLMBiTxaQ9kYGzzhZRbK+xOo=')
printf 'GET /chat?room=1 HTTP/1.1\r\nHost: server.example.com\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nOrigin: https://example.com\r\nSec-WebSocket-Protocol: chat\r\nSec-WebSocket-Version: 13\r\n\r\n' | run "$work/websocket-upgrade-bounds" | cmp - <(printf '%029d' 0 | tr 0 Z)
printf 'GET / HTTP/1.1\r\nHost: wrong\r\n\r\n' | run "$work/websocket-upgrade-guards" | cmp - <(printf '%029d' 0 | tr 0 Z)

# Inert gzip-compressed TSV: target, cases, exit status, base64 input,
# stdout and stderr. '-' represents empty bytes. Expected results come
# from independent local RFC conformance models, not driver output.
decode_flag=--decode
if ! printf '%s' 'QQ==' | base64 "$decode_flag" >/dev/null 2>&1; then
    decode_flag=-D
fi
decode_field() {
    if [[ $1 != - ]]; then printf '%s' "$1" | base64 "$decode_flag"; fi
}
gzip -dc "$here/websocket-upgrade-oracle-fixtures.tsv.gz" > "$work/cases"
batches=0 accepted=0 rejected=0
while IFS=$'\t' read -r target cases status input output diagnostic extra; do
    [[ -z $extra && ( $target == websocket-upgrade || $target == websocket-upgrade-no-policy ) && $cases == 1 && ( $status == 0 || $status == 2 ) ]]

    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    decode_field "$diagnostic" > "$work/expected-err"
    rc=0
    run "$work/$target" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    if [[ $rc != "$status" ]] || ! cmp -s "$work/expected-out" "$work/actual-out" || ! cmp -s "$work/expected-err" "$work/actual-err"; then
        printf '%s\n' "Fixture $((batches+1)) ($target) failed: expected status $status, got $rc." >&2
        exit 1
    fi
    batches=$((batches+1))

    if [[ $status == 0 ]]; then accepted=$((accepted+1)); else rejected=$((rejected+1)); fi
done < "$work/cases"
[[ $batches == 479 && $accepted == 59 && $rejected == 420 ]]
printf '%s\n' "PASS: $accepted exact opening accept values and $rejected fail-closed request refusals."

# Independent immutable response-prefix framing; the opening request oracle
# above remains unchanged. Inert transcripts include every relevant prefix,
# signed arguments, bounded raw input, and expected metadata/status records.
for test in response-frame-driver response-frame-raw response-frame-guards; do
    {
        cat "$root/stdlib/native/io.insi"
        if [[ $test == response-frame-driver ]]; then cat "$root/stdlib/native/binary.insi"; fi
        cat "$root/stdlib/web/"{views,response-frame}.insi "$here/$test.insi"
    } | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
printf 'HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nabcnext' | run "$work/response-frame-guards" | cmp - <(printf A)
transcripts=0 observations=0
while IFS='|' read -r index kind count input output extra; do
    [[ -z $extra && $index == "$((transcripts+1))" && $count =~ ^[1-9][0-9]{0,3}$ ]]
    case "$kind" in
        D) test=response-frame-driver;;
        R) test=response-frame-raw;;
        *) exit 1;;
    esac
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    [[ $(wc -l < "$work/expected-out") -eq $count ]]
    rc=0
    run "$work/$test" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    if [[ $rc != 0 || -s $work/actual-err ]] || ! cmp -s "$work/expected-out" "$work/actual-out"; then
        printf '%s\n' "Response-frame fixture $index ($kind) failed: status $rc." >&2
        exit 1
    fi
    transcripts=$((transcripts+1))
    observations=$((observations+count))
done < "$here/response-frame-fixtures.cases"
[[ $transcripts == 151 && $observations == 965 ]]
printf '%s\n' "PASS: $observations exact response-prefix observations in $transcripts transcripts."

# Additive strict chunked framing: replay the earlier fixed/EOF corpus
# against the extended API and the new independent chunked conformance data.
# The old opening and fixed response checks above remain unchanged.
for test in chunk-frame-driver chunk-frame-raw chunk-frame-guards; do
    {
        cat "$root/stdlib/native/io.insi"
        if [[ $test == chunk-frame-driver ]]; then cat "$root/stdlib/native/binary.insi"; fi
        cat "$root/stdlib/web/"{views,response-frame,response-chunked-frame}.insi "$here/$test.insi"
    } | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
printf 'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n0\r\n\r\nnext' | run "$work/chunk-frame-guards" | cmp - <(printf A)
transcripts=0 observations=0
while IFS='|' read -r index kind count input output extra; do
    [[ -z $extra && $index == "$((transcripts+1))" && $count =~ ^[1-9][0-9]{0,3}$ ]]
    case "$kind" in
        D) test=chunk-frame-driver;;
        R) test=chunk-frame-raw;;
        *) exit 1;;
    esac
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    [[ $(wc -l < "$work/expected-out") -eq $count ]]
    rc=0
    run "$work/$test" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    if [[ $rc != 0 || -s $work/actual-err ]] || ! cmp -s "$work/expected-out" "$work/actual-out"; then
        printf '%s\n' "Chunk-frame fixture $index ($kind) failed: status $rc." >&2
        exit 1
    fi
    transcripts=$((transcripts+1))
    observations=$((observations+count))
done < "$here/chunk-frame-fixtures.cases"
[[ $transcripts == 381 && $observations == 4747 ]]
printf '%s\n' "PASS: $observations exact extended response-prefix observations in $transcripts transcripts."

# Explicit final API responses: an additive status-aware, fixed-length
# parser independent of the earlier GET/EOF and chunked contracts.
for test in api-response-frame-driver api-response-frame-raw api-response-frame-guards; do
    {
        cat "$root/stdlib/native/io.insi"
        if [[ $test == api-response-frame-driver ]]; then cat "$root/stdlib/native/binary.insi"; fi
        cat "$root/stdlib/web/"{views,response-frame,api-response-frame}.insi "$here/$test.insi"
    } | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
printf 'HTTP/1.1 404 Missing\r\nContent-Length: 3\r\n\r\nabcnext' | run "$work/api-response-frame-guards" | cmp - <(printf A)
transcripts=0 observations=0
while IFS='|' read -r index kind count input output extra; do
    [[ -z $extra && $index == "$((transcripts+1))" && $count =~ ^[1-9][0-9]{0,3}$ ]]
    case "$kind" in
        D) test=api-response-frame-driver;;
        R) test=api-response-frame-raw;;
        *) exit 1;;
    esac
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    [[ $(wc -l < "$work/expected-out") -eq $count ]]
    rc=0
    run "$work/$test" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    if [[ $rc != 0 || -s $work/actual-err ]] || ! cmp -s "$work/expected-out" "$work/actual-out"; then
        printf '%s\n' "API response frame fixture $index ($kind) failed: status $rc." >&2
        exit 1
    fi
    transcripts=$((transcripts+1))
    observations=$((observations+count))
done < "$here/api-response-frame-fixtures.cases"
[[ $transcripts == 100 && $observations == 342 ]]
printf '%s\n' "PASS: $observations exact API final response observations in $transcripts transcripts."

# Pure bounded GET request serialization, with synthetic offline byte
# round-trip through the existing request parser. No socket or authority.
cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/web/"{views,api-get-request}.insi "$here/api-get-request-driver.insi" | "${compiler[@]}" > "$work/api-get-request-driver"
cat "$root/stdlib/native/io.insi" "$root/stdlib/web/"{views,request}.insi "$here/api-get-request-roundtrip.insi" | "${compiler[@]}" > "$work/api-get-request-roundtrip"
chmod 700 "$work/api-get-request-driver" "$work/api-get-request-roundtrip"
cases=0 roundtrips=0 last=0
while IFS='|' read -r index kind input output extra; do
    [[ -z $extra && $index == "$((cases+1))" && ( $kind == D || $kind == R || $kind == L ) ]]
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    rc=0
    run "$work/api-get-request-driver" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    if [[ $rc != 0 || -s $work/actual-err ]]; then
        printf '%s\n' "API GET fixture $index failed: status $rc." >&2
        exit 1
    fi
    if [[ $kind == L ]]; then
        size=$(wc -c < "$work/expected-out")
        [[ $size -ge 1 && $size -le 4096 ]]
        { head -c "$((1048576-size))" /dev/zero; cat "$work/expected-out"; } > "$work/expected-last"
        cmp "$work/expected-last" "$work/actual-out"
        last=$((last+1))
    else
        cmp "$work/expected-out" "$work/actual-out"
    fi
    if [[ $kind == R ]]; then
        rc=0
        run "$work/api-get-request-roundtrip" < "$work/actual-out" > "$work/roundtrip-out" 2> "$work/roundtrip-err" || rc=$?
        [[ $rc == 0 && ! -s $work/roundtrip-err ]]
        cmp "$work/roundtrip-out" <(printf A)
        roundtrips=$((roundtrips+1))
    fi
    cases=$((cases+1))
done < "$here/api-get-request-fixtures.cases"
[[ $cases == 100 && $roundtrips == 18 && $last == 1 ]]
printf '%s\n' "PASS: $cases exact API GET serialization/refusal cases, $roundtrips offline parser round trips and $last last-byte output boundary."

# Pure exact-request policy matching, synthetic contexts only; no transport.
cat "$root/stdlib/native/io.insi" "$root/stdlib/native/binary.insi" \
    "$root/stdlib/web/views.insi" "$root/stdlib/web/api-get-request.insi" \
    "$root/stdlib/web/api-get-policy.insi" "$here/api-get-policy-driver.insi" \
    | "${compiler[@]}" > "$work/api-get-policy-driver"
chmod 700 "$work/api-get-policy-driver"
cases=0
while IFS='|' read -r index input output extra; do
    [[ -z $extra && $index == "$((cases+1))" ]]
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    rc=0
    run "$work/api-get-policy-driver" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    [[ $rc == 0 && ! -s $work/actual-err ]]
    cmp "$work/expected-out" "$work/actual-out"
    cases=$((cases+1))
done < "$here/api-get-policy-fixtures.cases"
[[ $cases == 144 ]]
printf '%s\n' "PASS: $cases immutable GET policy-match/refusal cases; no transport."

# Immutable unique-header lookup over a complete independently admitted
# final API frame. Synthetic local byte fixtures only.
cat "$root/stdlib/native/"{io,binary}.insi \
    "$root/stdlib/web/"{views,response-frame,api-response-frame,api-response-header}.insi \
    "$here/api-response-header-driver.insi" | "${compiler[@]}" > "$work/api-response-header-driver"
chmod 700 "$work/api-response-header-driver"
cases=0
while IFS='|' read -r index input output extra; do
    [[ -z $extra && $index == "$((cases+1))" ]]
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    rc=0
    run "$work/api-response-header-driver" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    [[ $rc == 0 && ! -s $work/actual-err ]]
    cmp "$work/expected-out" "$work/actual-out"
    cases=$((cases+1))
done < "$here/api-response-header-fixtures.cases"
[[ $cases == 189 ]]
printf '%s\n' "PASS: $cases immutable final API header lookup, accessor and refusal cases."

# Immutable narrow JSON media label classification; synthetic offline bytes.
cat "$root/stdlib/native/"{io,binary}.insi \
    "$root/stdlib/web/"{views,response-frame,api-response-frame,api-response-header,api-json-media}.insi \
    "$here/api-json-media-driver.insi" | "${compiler[@]}" > "$work/api-json-media-driver"
chmod 700 "$work/api-json-media-driver"
cases=0
while IFS='|' read -r index input output extra; do
    [[ -z $extra && $index == "$((cases+1))" ]]
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    rc=0
    run "$work/api-json-media-driver" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    [[ $rc == 0 && ! -s $work/actual-err ]]
    cmp "$work/expected-out" "$work/actual-out"
    cases=$((cases+1))
done < "$here/api-json-media-fixtures.cases"
[[ $cases == 228 ]]
printf '%s\n' "PASS: $cases immutable JSON media label cases."

# Offline exact JSON body admission with the existing parser and query handles.
cat "$root/stdlib/native/"{io,binary,utf8,utf8_text}.insi \
    "$root/stdlib/json/"{parse,query}.insi \
    "$root/stdlib/web/"{views,response-frame,api-response-frame,api-response-header,api-json-media,api-json-body}.insi \
    "$here/api-json-body-driver.insi" | "${compiler[@]}" > "$work/api-json-body-driver"
chmod 700 "$work/api-json-body-driver"
cases=0
while IFS='|' read -r index input output extra; do
    [[ -z $extra && $index == "$((cases+1))" ]]
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    rc=0
    run "$work/api-json-body-driver" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    [[ $rc == 0 && ! -s $work/actual-err ]]
    cmp "$work/expected-out" "$work/actual-out"
    cases=$((cases+1))
done < "$here/api-json-body-fixtures.cases"
[[ $cases == 125 ]]
rc=0
run "$work/api-json-body-driver" </dev/null > "$work/actual-out" 2> "$work/actual-err" || rc=$?
[[ $rc == 2 && ! -s $work/actual-out ]]
cmp "$work/actual-err" <(printf '%s\n' 'Missing JSON response fixture arguments.')
printf '%s\n' "PASS: $cases exact immutable framed JSON body admission/query cases and one malformed fixture refusal."

# Strict optional/required typed JSON member admission; inert local fixtures.
cat "$root/stdlib/native/"{io,binary,utf8,utf8_text}.insi \
    "$root/stdlib/json/"{parse,query,member}.insi "$here/json-member-driver.insi" \
    | "${compiler[@]}" > "$work/json-member-driver"
chmod 700 "$work/json-member-driver"
cases=0
while IFS='|' read -r index input output extra; do
    [[ -z $extra && $index == "$((cases+1))" ]]
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    rc=0
    run "$work/json-member-driver" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    [[ $rc == 0 && ! -s $work/actual-err ]]
    cmp "$work/expected-out" "$work/actual-out"
    cases=$((cases+1))
done < "$here/json-member-fixtures.cases"
[[ $cases == 267 ]]
rc=0
run "$work/json-member-driver" </dev/null > "$work/actual-out" 2> "$work/actual-err" || rc=$?
[[ $rc == 2 && ! -s $work/actual-out ]]
cmp "$work/actual-err" <(printf '%s\n' 'Missing JSON member fixture arguments.')
printf '%s\n' "PASS: $cases exact strict JSON member cases and one malformed fixture refusal."

# Immutable actual GET wire agreement against the existing offline policy.
# Shared descriptor transcripts amortize launch cost; no network or auth.
cat "$root/stdlib/native/"{io,binary}.insi \
    "$root/stdlib/web/"{views,api-get-request,api-get-policy,api-get-grant-wire}.insi \
    "$here/api-get-grant-wire-driver.insi" | "${compiler[@]}" > "$work/api-get-grant-wire-driver"
chmod 700 "$work/api-get-grant-wire-driver"
transcripts=0 observations=0 mutations=0 lengths=0 valid_contexts=0 refusals=0
while IFS='|' read -r index kind count input output extra; do
    [[ -z $extra && $index == "$((transcripts+1))" && $count =~ ^[1-9][0-9]{0,2}$ && $count -le 512 ]]
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    [[ $(wc -c < "$work/input") -le 65536 ]]
    rc=0
    run "$work/api-get-grant-wire-driver" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    if [[ $rc != 0 || -s $work/actual-err ]] || ! cmp -s "$work/expected-out" "$work/actual-out"; then
        printf '%s\n' "GET grant-wire fixture $index ($kind) failed: status $rc." >&2
        exit 1
    fi
    case $kind in
        M) mutations=$((mutations+count));;
        L) lengths=$((lengths+count));;
        V) valid_contexts=$((valid_contexts+count));;
        R) refusals=$((refusals+count));;
        *) exit 1;;
    esac
    transcripts=$((transcripts+1))
    observations=$((observations+count))
done < "$here/api-get-grant-wire-fixtures.cases"
[[ $transcripts == 90 && $observations == 1148 && $mutations == 912 && $lengths == 121 && $valid_contexts == 15 && $refusals == 100 ]]
# Driver input corruption, not matching statuses. No result/output on failure.
rc=0
run "$work/api-get-grant-wire-driver" </dev/null > "$work/actual-out" 2> "$work/actual-err" || rc=$?
[[ $rc == 2 && ! -s $work/actual-out ]]
cmp "$work/actual-err" <(printf '%s\n' 'Missing grant-wire fixture header.')
size=$(wc -c < "$work/input")
head -c "$((size-1))" "$work/input" > "$work/truncated-outer"
rc=0
run "$work/api-get-grant-wire-driver" < "$work/truncated-outer" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
[[ $rc == 2 && ! -s $work/actual-out ]]
cmp "$work/actual-err" <(printf '%s\n' 'Invalid grant-wire fixture record.')
{ cat "$work/input"; printf X; } > "$work/trailing-outer"
rc=0
run "$work/api-get-grant-wire-driver" < "$work/trailing-outer" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
[[ $rc == 2 && ! -s $work/actual-out ]]
cmp "$work/actual-err" <(printf '%s\n' 'Trailing grant-wire fixture bytes.')
printf '%s\n' "PASS: $observations immutable GET wire-agreement observations in $transcripts transcripts; $mutations single-bit mutations and three malformed fixture refusals; no transport."

# Exact final whole-response admission under the existing GET agreement.
# All observations and wire bytes are independent synthetic offline literals.
for test in api-get-response-admission-driver api-get-response-admission-raw; do
    cat "$root/stdlib/native/"{io,binary}.insi \
        "$root/stdlib/web/"{views,api-get-request,api-get-policy,api-get-grant-wire,response-frame,api-response-frame,api-get-response-admission}.insi \
        "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
transcripts=0 observations=0 valid=0 prefixes=0 mutations=0 payloads=0 exact=0 grammar=0 limits=0 descriptor=0 timing=0 inherited=0 raw=0
while IFS='|' read -r index kind count input output extra; do
    [[ -z $extra && $index == "$((transcripts+1))" && $count =~ ^[1-9][0-9]{0,2}$ && $count -le 512 ]]
    case $kind in
        V) valid=$((valid+count));;
        L) prefixes=$((prefixes+count));;
        M) mutations=$((mutations+count));;
        B) payloads=$((payloads+count));;
        E) exact=$((exact+count));;
        F) grammar=$((grammar+count));;
        C) limits=$((limits+count));;
        D) descriptor=$((descriptor+count));;
        T) timing=$((timing+count));;
        I) inherited=$((inherited+count));;
        R) raw=$((raw+count));;
        *) exit 1;;
    esac
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    [[ $(wc -l < "$work/expected-out") -eq $count ]]
    size=$(wc -c < "$work/input")
    if [[ $kind == R ]]; then
        [[ $size -eq 65536 && $count -eq 1 ]]
        test=api-get-response-admission-raw
        cp "$work/input" "$work/raw-fixture"
    else
        [[ $size -ge 12 && $size -le 65536 ]]
        test=api-get-response-admission-driver
        if [[ $transcripts == 0 ]]; then cp "$work/input" "$work/ordinary-fixture"; fi
    fi
    rc=0
    run "$work/$test" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    if [[ $rc != 0 || -s $work/actual-err ]] || ! cmp -s "$work/expected-out" "$work/actual-out"; then
        printf '%s\n' "GET response admission fixture $index ($kind) failed: status $rc." >&2
        exit 1
    fi
    transcripts=$((transcripts+1))
    observations=$((observations+count))
done < "$here/api-get-response-admission-fixtures.cases"
[[ $transcripts == 57 && $observations == 419 && $valid == 17 && $prefixes == 41 && $mutations == 120 && $payloads == 24 && $exact == 14 && $grammar == 31 && $limits == 19 && $descriptor == 101 && $timing == 11 && $inherited == 39 && $raw == 2 ]]
# Four malformed driver inputs: not frame admission results.
rc=0
run "$work/api-get-response-admission-driver" </dev/null > "$work/actual-out" 2> "$work/actual-err" || rc=$?
[[ $rc == 2 && ! -s $work/actual-out ]]
cmp "$work/actual-err" <(printf '%s\n' 'Missing GET response fixture header.')
size=$(wc -c < "$work/ordinary-fixture")
head -c "$((size-1))" "$work/ordinary-fixture" > "$work/outer-short"
rc=0
run "$work/api-get-response-admission-driver" < "$work/outer-short" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
[[ $rc == 2 && ! -s $work/actual-out ]]
cmp "$work/actual-err" <(printf '%s\n' 'Invalid GET response fixture record.')
{ cat "$work/ordinary-fixture"; printf X; } > "$work/outer-long"
rc=0
run "$work/api-get-response-admission-driver" < "$work/outer-long" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
[[ $rc == 2 && ! -s $work/actual-out ]]
cmp "$work/actual-err" <(printf '%s\n' 'Trailing GET response fixture bytes.')
head -c 65535 "$work/raw-fixture" > "$work/raw-short"
rc=0
run "$work/api-get-response-admission-raw" < "$work/raw-short" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
[[ $rc == 2 && ! -s $work/actual-out ]]
cmp "$work/actual-err" <(printf '%s\n' 'Invalid raw GET response fixture size.')
printf '%s\n' "PASS: $observations exact GET response-admission observations in $transcripts transcripts, $mutations single-bit framing mutations, two full-size views and four malformed driver refusals; no transport."

# Host-owned one-shot GET lifecycle, independent inert serial transcripts.
# Preserve all previous immutable wire and admission regressions above.
for test in api-get-exchange-driver api-get-exchange-raw; do
    cat "$root/stdlib/native/"{io,binary}.insi \
        "$root/stdlib/web/"{views,api-get-request,api-get-policy,api-get-grant-wire,response-frame,api-response-frame,api-get-response-admission,api-get-exchange}.insi \
        "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
ex_count=0 ex_cases=0 ex_raw=0
while IFS='|' read -r index count input output extra; do
    [[ -z $extra && $index == "$((ex_cases+1))" && $count =~ ^[1-9][0-9]{0,3}$ && $count -le 1024 ]]
    decode_field "$input" > "$work/ex-input"
    decode_field "$output" > "$work/ex-expected"
    [[ $(wc -l < "$work/ex-expected") -eq $count ]]
    [[ $(wc -c < "$work/ex-input") -ge 2 && $(wc -c < "$work/ex-input") -le 65536 ]]
    run "$work/api-get-exchange-driver" < "$work/ex-input" > "$work/ex-output" 2> "$work/ex-error"
    [[ ! -s "$work/ex-error" ]]
    cmp "$work/ex-output" "$work/ex-expected"
    ex_count=$((ex_count+count))
    ex_cases=$((ex_cases+1))
done < "$here/api-get-exchange-fixtures.cases"
[[ $ex_count == 1886 && $ex_cases == 16 ]]
# Replay both exact full-size prior response views through the lifecycle.
while IFS='|' read -r index kind count input output extra; do
    [[ $kind == R ]] || continue
    [[ -z $extra && $count == 1 ]]
    decode_field "$input" > "$work/ex-raw"
    decode_field "$output" > "$work/ex-expected"
    [[ $(wc -c < "$work/ex-raw") -eq 65536 ]]
    run "$work/api-get-exchange-raw" < "$work/ex-raw" > "$work/ex-output" 2> "$work/ex-error"
    [[ ! -s "$work/ex-error" ]]
    cmp "$work/ex-output" "$work/ex-expected"
    ex_raw=$((ex_raw+1))
done < "$here/api-get-response-admission-fixtures.cases"
[[ $ex_raw == 2 ]]
printf '%s\n' "PASS: $ex_count one-shot GET exchange observations across $ex_cases independent transcripts and $ex_raw exact full-size prior response views; no transport."
