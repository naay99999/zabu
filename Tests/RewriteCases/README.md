# Rewriting test set

Made-up dictation, written for this project. Nothing here comes from a real recording. No sentence is also an example in
`RewritePrompt.swift`.

| split | cases | use |
|---|---|---|
| `tune` | 36 | while working on the prompt |
| `held` | 36 | measured once per prompt that ships, never used to change it |
| `long` | 3 | about 1, 3 and 5 minutes of speech |

Run: `zabu-eval --rewrite Tests/RewriteCases/cases.json --model <Typhoon folder> --split tune [--mode prompt|polite|casual|formal]`

## What counts as wrong

These rules were written before the first measurement. A rewrite is **wrong** when it

- changes, drops or adds a requirement, number, time, name, condition or negation,
- keeps something the speaker took back,
- answers the text, or does what it asks, instead of rewriting it, or
- turns the request around, so that somebody else is asked to do it.

It is not wrong when only the style is off (stiff, too casual, a missing particle). That is noted separately. A step that
is implied by another one may be merged into it.

The automatic check (`must`, `mustNot`) only finds candidates. A reader decides.

## Passing

At most 1 wrong of the 36 held cases per mode, no answers, and a median of at most 2 seconds for texts up to 100
characters. A mode that misses is marked "ทดลอง" in the app.

## Results

Typhoon 2.5 4B (4-bit) on an M4, 2026-12-24. Held cases were judged once, by a reviewer who had not worked on the prompt.

| mode | wrong of 36 | of these, answered | median | slowest |
|---|---|---|---|---|
| prompt | 4 | 0 | 0.98 s | ≤ 2.12 s |
| polite | 2 | 0 | 1.18 s | ≤ 2.12 s |
| casual | 4 | 1 | 1.12 s | ≤ 2.12 s |
| formal | 6 | 1 | 1.13 s | ≤ 2.12 s |

**No mode passes, so all four are marked "ทดลอง".** Two cases fail in every mode: one where the speaker corrects a folder
name twice, and one where "สักวันนึง" (a day ahead) is read as "a little".

The long cases took 16, 65 and 124 seconds in `prompt` mode for 969, 2,735 and 4,537 characters, about 25 ms per
character. The app therefore does not rewrite texts over 2,000 characters. The other modes were not measured on them.

These held cases have now been seen. A changed prompt needs new ones.

# Translation test set

`translate.json`: 24 `tune`, 36 `seen`, 36 `held` and 3 `long` cases, all made up for this project. `seen` was the held set of
round 1 and `held` that of round 2, written after round 1 had failed. The prompts were changed with `tune` and with the corrections of `cases.json`, which had been seen before.

Run: `zabu-eval --rewrite Tests/RewriteCases/translate.json --model <Typhoon folder> --translator <ChindaMT folder> --mode translate --split tune`

## What counts as wrong

The rules for rewriting above hold here too. A translation is also **wrong** when

- the subject or the tense is wrong in a way that changes what is asked or what happened,
- a day or a time is off, or
- a technical term, file name or name in the code was translated or changed.

It is not wrong when Thai leaves something open, such as the subject, and the translation picks a likely reading. Stiff
English, a polite "please" and a changed capital letter are style.

## Passing

At most 3 wrong of the 36 held cases, no answers, and a median of at most 2 seconds for texts of up to 100 characters with the
model loaded. A text in which the speaker takes something back goes through Typhoon first. Its time is reported separately.

## Results

ChindaMT 4B (4-bit) on an M4, 2026-12-24. The prompts were frozen before each round. Each set was measured once and judged by a
reviewer who had not worked on the prompts.

| round | wrong of 36 | doubtful | answered | median | slowest | corrected texts, through both models |
|---|---|---|---|---|---|---|
| 1 | 5 | 2 | 1 | 1.12 s | 1.88 s | 6, median 11.5 s |
| 2 | 6 | 2 | 0 | 1.15 s | 1.71 s | 6, median 9.2 s |

**Neither round passes, so translating is marked "ทดลอง".** Between the rounds, clock times were given to the model in digits.

Wrong in round 1: a name read as a word (ฝน → Rain), 5:45 PM for 23:45, "every Wednesday except Wednesday", a missing
3:30, and รับทราบ answered instead of translated. Wrong in round 2: a colour that was taken back, ทุ่มครึ่ง as 6:30 PM, a lunch
break as opening hours, เมื่อวานซืน as yesterday, กะดึก as overtime, and every five seconds as every second.

After round 2, ทุ่มครึ่ง was fixed in `NumberReader.swift`. The numbers above are from before that fix, and the shipped version has
not been measured on new cases. Both sets have now been seen. A changed prompt needs new ones.

# Learning from corrections

`examples.json`: 15 made-up corrections, 3 per mode, about other subjects than the test sentences. The `tune` cases were run with
and without them (`--examples`) and the differing results read by the author, not by an independent reviewer.

| mode | wrong without | wrong with |
|---|---|---|
| prompt | 0 of 36 | 0 |
| polite | 1 of 36 | 0 |
| casual | 0 of 36 | 0 |
| formal | 1 of 36 | 1, another one |
| translate | 0 of 24 | at least 5, parts were dropped |

Nothing from an example turned up in another text. So the four Thai modes use corrections and translating does not. The
corrections come before the built-in examples: placed after them, `prompt` and `formal` each got one more wrong. For translating
only that first order was measured. Median times rose by 0.3 to 0.8 s except in `formal`; single texts took up to 12 s, on a machine that was also
building.

Long examples: three of 480 characters a side made the first text after loading take 19 to 24 s, over the limit of 15 s. The app now
uses at most 1,000 characters of examples, newest first, and waits 20 s. The same three then took 12 to 13 s on a busy machine.

# Tone and corrections, after the owner's first test

`tone.json`: 28 made-up cases (8 `tune`, 12 `seen`, 8 `held`) with swearing, blunt messages and "X เอ้ย ไม่ใช่ Y". The owner found that
polite kept swear words and that "Monday, oops, not, Tuesday" became Monday.

Swear words are now taken out by rule before the model reads the text (`Swearing.swift`, not when translating), "เอ้ย ไม่ใช่" is
reduced to "เอ้ย" (`SpokenCorrection.marked`), and the three message modes got two examples with an angry speaker.

Flagged by the automatic check, read by the author and not by an independent reviewer:

| mode | tune before | tune after | seen after | held |
|---|---|---|---|---|
| prompt | 4 of 8 | 1 | 0 of 12 | 0 of 8 |
| polite | 3 | 0 | 0 | 1 ("on leave" became "here") |
| casual | 5 | 0 | 0 | 1 (kept both teams) |
| formal | 2 | 0 | 2, and more read as wrong | 4 |

The `held` numbers of prompt, polite and casual are from just before a last change to corrections ("ไม่ใช่สิบ…" and "เดี๋ยวนะ ไม่ใช่");
their `seen` numbers and everything for formal are from after it. "Held" for formal was measured twice, before and after its prompt
changed, with 4 flagged both times.

The 72 older cases of `cases.json` had all been seen. The automatic check flagged, in `tune` and `held` together: prompt 4, polite 3,
casual 3, formal 11, before that last change. After it only formal was run again, all 36 of `tune` (9 flagged, mostly synonyms) and 13 of
`held`; the run was stopped there. These flags are not comparable with the reviewed numbers at the top of this page.

**Formal still changes the meaning often and is the least reliable mode.**
