# Word boosting: how the method and its numbers were chosen

`scripts/edge/measure.py` does the measuring. The numbers were tuned only on `scripts/edge/sentences.txt`, spoken by the
macOS voice Kanya at three speeds (180 clips, 144 terms), and frozen before the real recordings were measured once.

| Constant | Value | Meaning |
|---|---|---|
| average | -2 | lowest average score per piece |
| worst | -11 | lowest score of the worst piece, plus 0.05 per character |
| trade | 2 | taken off the score as the replaced text sounds less like the word |
| short | 0.5 | extra strictness per character under 6 |

Also fixed: at least 0.5 similarity, and the word list's protected ordinary words compete with the listed ones.

| | Terms | Wrong: known words | Wrong: 40 absent words | Wrong: 150 words |
|---|---|---|---|---|
| Made-up speech, no boosting | 77/144 | | | |
| Made-up speech, chosen method | 124/144 | 0 | 0 | 0 |
| 10 real recordings, no boosting | 29/44 | | | |
| 10 real recordings, chosen method | 34/44 | 0 | 1 | 1 |
| 10 real recordings, complete reference method | 36/44 | 4 | 6 | 5 |

"Known words" are the 93 bundled ones plus 4 taught ones. The terms are counted after the word list has run. The limit
for being on by default was 34 terms and 2 wrong insertions, so the method passes with nothing to spare on terms.
Ten recordings of one person are a small sample.

The app itself (`zabu-eval --boost`, release build, M4, second model on the GPU) gives the same counts, and adds 17–33 ms
to the median, at most 42 ms, with lists of 40 to 150 words.

`absent.txt` holds product names that none of the recordings contain. The first 40 are the absent-words check.
