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

## After the review: text that is already right

A review found that this version also changed correct text: แบรนด์ became branch, จ่ายบิล became build, and a written
"pull request" was doubled. The app now leaves a place alone when it holds a listed term, a known everyday word, or a word
both models heard letter by letter. This part exists only in Swift (`WordPlacer.swift`), and `measure.py` describes the
version before it. The rules were tried out on made-up speech. The real recordings were measured twice with them: the first
version of the rules gave 33/44, and after a change made for the made-up speech (words that lost their end) it was 34/44.

`zabu-eval --boost`, release build, M4. "Right text" gives the sentence itself to the search instead of VISAI's text, so any
change is a mistake.

| | Terms | Wrong: known / 40 absent / 150 words | Right text changed |
|---|---|---|---|
| Made-up speech (180 clips) | 77 → 122/144 | 0 / – / 0 | 0 |
| Everyday sentences, `scripts/edge/ordinary.txt` (135 clips) | | 6 / – / 6 | 0 |
| 10 real recordings | 29 → 34/44 | 0 / 1 / 1 | 0 |

The 6 wrong ones are places VISAI had already misheard (จ่ายบิล as จ่ายบิ้ว), which then became a dev term (build).
Boosting adds 10–40 ms to the median.

`absent.txt` holds product names that none of the recordings contain. The first 40 are the absent-words check.

## Ordinary words taught as terms

Somebody whose "branch" sounds like บ้าน can teach that. Such a word is only replaced where the talk is about code
(`CodeContext.swift`), and the second model does not listen for it. Measured with `--teach`: บ้าน, บ๊าน and บาส as branch,
พุธ as push, list of known words.

| | Terms | Wrong | Worse |
|---|---|---|---|
| 10 real recordings, without → with | 35 → 35/44 | 0 → 0 | 0 → 0 |
| Everyday sentences (135 clips) | 14 → 14/24 | 6 → 6 | 6 → 6 |
| Everyday sentences, right text | 24 → 24/24 | 0 → 0 | 0 → 0 |
