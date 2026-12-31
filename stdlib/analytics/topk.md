# Stable top-k ranking

[topk.insi](topk.insi) selects and ranks a bounded range of integer
scores. It returns source indices rather than copying the scores, so an
application can find the associated records itself. Equal scores retain
their original source order, including ties at the kth position.

## API

`topk_ints(source,start,end,k,descending,base)`

- `source`: existing integer vector of up to 256 signed64 values.
- `start,end`: half-open range, with
  `0 <= start <= end <= len(source)`.
- `k`: number of selected items, from 0 through `end-start`.
- `descending`: 1 ranks largest first; 0 ranks smallest first.
- `base`: start of the caller's reservation of exactly k scalar
  scratch slots. It must be between 0 and 65,535, with
  `base+k <= 65,536`.

Return 1 means success. For each rank `j` in `0..k`,
`get(base+j)` is the original absolute index of the ranked item.
Return -1 means invalid arguments. Invalid arguments leave scratch
untouched. A valid empty range with k=0 returns success and also
writes nothing. The portable vector itself is nonempty.

Include `native/io.insi` and `analytics/topk.insi` before the program:

```insi
fn main(n)
    let scores=[70,90,90,10]
    let status=topk_ints(scores,0,4,3,1,0)
    if status!=1
        fail "Ranking refused."
    else
        write_lf(write_int(write_byte(write_int(write_byte(write_int(0,get(0)),44),get(1)),44),get(2)))
```

It prints `1,2,0`. Indices 1 and 2 both score 90, and index 1 stays
first. Scores and source vector order are unchanged.

## Resource and correctness bounds

The implementation uses the output reservation as a worst-first
binary heap of indices. It never stores copied scores, a rank for
every input, or a secondary vector. First it inserts k indices.
For each remaining source index, only one that ranks before the
current worst is admitted, replacing that worst. Finally it moves
the worst index to the end of the remaining heap and repeats until
the reservation is in desired rank order.

The strict ranking compares scores directly (no subtraction,
negation or scaling) and then compares indices, with smaller index
first when scores are equal. It therefore admits the signed64
minimum and maximum. The heap ordering and replacement ensure
the retained indices are the best k under this total ordering.
Heap sorting those indices preserves the same total order, making
ties stable.

All index arithmetic is bounded. There are at most 256 heap items,
zero-based child indices are at most 511 before testing size, and
recursive rise or sink has at most eight heap edges. It uses exactly
k scalar scratch slots and bounded scalar call state. Heap operations
give an upper bound of O(m log(k+1) + k log(k+1)) for a window of m
items; an empty selection returns immediately. These are operation
and scratch bounds, not a measured whole-process memory or speed
claim. Keep the reservation disjoint from any other live scratch user.

## Verification

Run `bash compiler/tests/test-topk.sh /path/to/insic-linux-x64` or
`bash compiler/tests/test-topk.sh /path/to/wasi-run /path/to/insic.wasm`.
The independent synthetic oracle compares with a stable sort,
including exhaustive short vectors over signed64 extrema and zero,
both directions, all possible k, partial ranges, random scores,
maximum-length vectors, ties, invalid arguments, and unchanged
scratch outside the selected prefix. An additional fixture checks
the first and last scratch reservations.
