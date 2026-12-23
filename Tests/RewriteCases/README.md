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
