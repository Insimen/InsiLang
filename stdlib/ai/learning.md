# Online multiclass perceptron

[learning.insi](learning.insi) trains a linear classifier one labeled
example at a time. Each feature is a signed 8-bit integer in a byte
view. The model uses signed 64-bit integer weights and biases. All
score and update arithmetic is checked. The module stands alone.

Use a common feature order and scale for training and prediction. A
value of `0x80` represents −128 and `0xff` represents −1. Reading the
bytes directly avoids a copy or a temporary vector for each row.

## API

| Function | Result |
| --- | --- |
| `perceptron_slots(width, classes)` | Number of scratch slots required |
| `perceptron_clear(base, width, classes)` | Zero the model and return the first slot after it |
| `perceptron_score(base, width, classes, data, offset, label)` | Bias plus dot product for one class |
| `perceptron_predict(base, width, classes, data, offset)` | Class with the highest score, breaking ties by lowest label |
| `perceptron_train(base, width, classes, data, offset, label)` | 1 for a mistake and update, 0 for a correct prediction with no update |

Reserve `(width + 1) * classes` consecutive slots at `base`. Use the
same dimensions and base for the life of the model. The first slot of
each class row holds its bias. The next `width` slots hold the weights.
Width ranges from 1 to 256, classes from 2 to 256. The complete region
must fit in scratch slots 0 through 65,535. The caller must keep other
scratch data outside this region. Model state lasts for one invocation.

Labels run from zero to `classes - 1`. The feature window starts at
`offset` relative to the supplied byte view and spans exactly `width`
bytes. Invalid ranges and labels fail. With predicted class `p`, correct
class `y` and features `x`, a mistake adds `x` to row `y` and subtracts
it from row `p`. It also adds 1 to the correct bias and subtracts 1
from the predicted bias. The learning rate is fixed at one.

Each prediction evaluates every class once in `O(classes * width)`
time. The comparison uses at most 256 nested calls. An update visits
the features once more, touching only the two affected rows. Neither
operation allocates vectors. The native call budget and checked
integer bounds still apply. A score is a raw decision value. It cannot
be interpreted as a probability.

## Train and predict from binary input

Use the [native Linux build session](../../compiler/README.md#reproduce-the-compiler)
with `$work/insic` available at the repository root. The
[example](../../examples/ai/learn.insi) accepts a five-byte header, then
the training rows and finally the queries. Each field in the header
is one unsigned byte.

| Byte | Meaning |
| ---: | --- |
| 0 | Features per row, 1–255 |
| 1 | Classes, 2–255 |
| 2 | Passes over the labeled rows, 1–255 |
| 3 | Number of labeled rows, 1–255 |
| 4 | Number of queries, 1–255 |

Each training row starts with its unsigned class label followed by the
signed feature bytes. Each query contains just the features. The example
requires the exact input length, subject to the 65,536-byte input limit.
It caps `(passes * labeled_rows + queries) * classes * width` at
2,000,000 multiply-adds for scoring.

```sh
cat stdlib/native/io.insi stdlib/ai/learning.insi examples/ai/learn.insi |
    "$work/insic" > "$work/learn"
chmod 700 "$work/learn"
{
    printf '\003\003\003\003\006'
    printf '\000z!!\001!z!\002!!z'
    printf '%s' 'x#%u01#x%0u1#%x01u'
} | "$work/learn" > "$work/predictions"
printf '0\n0\n1\n1\n2\n2\n' | cmp - "$work/predictions"
```

The printable bytes encode three-dimensional features. The three
training rows have a large value in a different position in each row.
The six queries vary those values. For this toy task, a zeroed model
gets 2 of 6 correct because ties select class 0. The three training
passes make 2, 1 and 0 updates respectively. After training all six
unseen queries are correct. The model holds 12 slots (96 bytes),
excluding the program, input, stack and runtime. This small separable
fixture verifies the update rule. Real datasets require independent
evaluation, and a linear classifier cannot represent every boundary.

## Reproduce the checks

```sh
cat stdlib/native/io.insi stdlib/ai/learning.insi compiler/tests/learning.insi |
    "$work/insic" > "$work/check-learning"
chmod 700 "$work/check-learning"
"$work/check-learning" < /dev/null
printf '\200\000\177' | "$work/check-learning"
head -c 255 /dev/zero | "$work/check-learning"
```

The [checks](../../compiler/tests/learning.insi) print
`Held-out correct = 2/6 before, 6/6 after`, `Signed input passed` and
`Full scratch passed`. Single-byte inputs A through F each exercise a
rejection case. Expect exit status 2 and empty stdout in each case.
