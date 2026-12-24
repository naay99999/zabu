# Zabu

[ไทย](README.md) · English

**Knows you better every day**

Speak Thai mixed with English and get text at the cursor of any app on your Mac. Everything runs on the Mac. Free and open source.

> Status: experimental 0.1.0 ([what is in it](CHANGELOG.md))

## Using it

- **Hold the mic key (F5)** and talk. Let go, and the text lands at the cursor
- **Tap it once** to talk for longer without holding it (5 minutes at most). Tap again to finish
- **Esc** cancels
- A small bar shows a draft while you talk. The pasted text is more accurate. Choose where the bar appears in the settings
- Choose Fn or another key in the settings

Zabu writes developer terms the usual way (คอมมิต → commit), drops filler words and remembers words you correct in the **History** window. It never presses Enter, so you always get to read before you send.

It also **listens for** the words you taught it and for developer terms, with a second small model that comes with the app. In a [test](Tests/BoostCases/README.md) with 10 real sentences, the terms it got right rose from 29 to 34 out of 44, for about 0.03 seconds more. It listens for up to 150 words. You can turn it off in the settings, under Words.

## The AI key (experimental)

Press **⌥F5** instead of F5, and Zabu rewrites what you said before pasting it. It drops what you took back halfway through a sentence, and makes a list when you ask for several things. Choose the mode in the menu: AI prompt, polite, casual, formal or to English. It needs a rewriting model of 2.27 GB and also runs on the Mac.

- A short text takes about 1 second more, a long one of 1,000 characters about 25 seconds. Past 2,000 characters (about 2 minutes of speech) Zabu pastes the original at once
- When rewriting fails, Zabu pastes the original. The original of every text is in the history, if that is on
- Every mode is still marked "Experimental", because a [test](Tests/RewriteCases/README.md) found a wrong meaning in 2 to 6 of 36 cases, before the latest prompt changes. Read before you send. Formal goes wrong most often
- Every mode except translation leaves out swear words before rewriting
- **To English** uses a separate translation model (2.65 GB). A short text takes about 1 second, and the limit is 1,000 characters. When you correct yourself in a sentence, both models are needed, which takes about 10 seconds. Only one is in memory at a time, so the first text after changing modes waits about 3 seconds
- **Correct an AI result** with the pencil in the history. Zabu keeps the 3 latest examples of each mode and sentence ending on the Mac and shows them to the model the next time. The model is not trained. See and delete them in the settings. Translations use none, because they got worse with them in tests
- **Careful in a terminal:** a result can have several lines. Programs without support for pasting several lines (bracketed paste) may run them one by one at once

## Installing

You need a Mac with Apple silicon and macOS 15 or later. The speech model takes 0.4 GB (the download needs about 3 GB free), the model of the AI key another 2.3 GB, and the translation model another 2.7 GB.

### With Homebrew (recommended)

```bash
brew install --cask naay99999/tap/zabu
```

| To | Run |
|---|---|
| Update | `brew update && brew upgrade --cask naay99999/tap/zabu` |
| Remove the app and keep your data | `brew uninstall --cask naay99999/tap/zabu` |
| Remove the app, the history, the settings and the models | `brew uninstall --zap --cask naay99999/tap/zabu` |

### With the `.dmg`

Download `Zabu-<version>.dmg` from the [Releases](https://github.com/naay99999/zabu/releases) page and drag Zabu to Applications.

### The first start

Open Zabu and follow the 4 steps in the first window: the Microphone permission, the Accessibility permission, the speech model and the key.

**If macOS does not open it:** Apple has not checked (notarized) Zabu, so you have to allow it once. Try to open it, then go to System Settings → Privacy & Security, scroll down and click **Open Anyway** ([Apple's guide](https://support.apple.com/en-au/102445)). Only do this with a file whose source you trust.

**After an update:** a version that is not signed with a Developer ID needs the Microphone and Accessibility permissions again every time. If a permission is on but does not work, remove Zabu from the list and add it again.

**Language:** Zabu follows the language of the Mac. Choose Thai or English in the settings, under General.

### Building it yourself

You need an Xcode with Swift 6 and about 5 GB of free space.

```bash
scripts/build-app.sh
rm -rf /Applications/Zabu.app
cp -R build/Zabu.app /Applications/
open /Applications/Zabu.app
```

Set `ZABU_SIGN_IDENTITY` to the name of your certificate before building, so that you do not have to give the permissions again every time (`security find-identity -v -p codesigning` lists the names).

`scripts/make-dmg.sh` makes the file to give to other people.

## Permissions and privacy

| Permission | What for |
|---|---|
| Microphone | Listens only while you use the key |
| Accessibility | Pastes the text into the app you are using, checks that it is not a password field, and receives the Fn key if you choose it |

- Sound is never written to disk
- Texts stay on the Mac as a history for 30 days. Change that to 7 or 90 days, turn it off or delete it in the settings. Only your user account can read the file, and Time Machine leaves it out, but it has no extra encryption
- AI results you corrected are kept as examples on the Mac, together with what you said, and do not expire. Deleting the history does not delete them. Delete them in the settings, under AI Key
- What you say into a password field is not kept, except in terminals and apps that do not mark it as a password field
- The internet is used only to download models from Hugging Face. There is no telemetry
- Text passes through the clipboard for a moment to be pasted. What was there before is put back

## The mic key (F5)

While Zabu is open, the mic key acts as F18, so it does not start Dictation or Siri. It goes back to normal when you quit. If the app ended unexpectedly, open and quit Zabu again, restart the Mac, or run `hidutil property --set '{"UserKeyMapping":[]}'`, which also clears the key changes of other apps.

## Limits

- The model still gets some names wrong, such as Stripe. Correct it once and Zabu remembers
- The AI key can change the meaning, above all when you correct yourself several times in one sentence
- It is made for Thai mixed with English, not for English alone or other languages
- It translates only from Thai to English, and can get days, times and numbers wrong

## Development

```bash
swift test --build-system native
swift run --build-system native -c release zabu-eval <folder of 16 kHz mono wav files> --model <model folder>
```

Tests that need the real models and recordings skip themselves without a `local/` folder.

## Contributing

Bug reports, words and code are all welcome.

- **Report a problem or suggest something:** open an [issue](https://github.com/naay99999/zabu/issues) with the version of Zabu, the version of macOS, your Mac, the app you were typing in and the steps that cause it. Issues are public, so leave out private texts and recordings
- **Add developer terms:** edit [`dev-vocabulary.json`](Sources/ZabuCore/Resources/dev-vocabulary.json). The right spelling goes in `term`, and what Zabu hears instead in `aliases`. Avoid aliases that are everyday Thai words
- **Change the code:** for something big, open an issue first

How to send code

1. Fork the repo and make a branch from `main`
2. Make the change, with tests for it
3. Make sure `swift test --build-system native` passes
4. Write commit messages in English as [Conventional Commits](https://www.conventionalcommits.org/), such as `fix: keep a dragged bar position`
5. Open a pull request that says what changes, why, and how you tested it

What has to stay true

- Sound and texts never leave the Mac, and there is no telemetry
- Every text on screen is in both languages: `L("ไทย", "English")`
- A change to a prompt of the AI key comes with results from the [test](Tests/RewriteCases/README.md)
- After changing a package, run `scripts/third-party-licenses.sh`
- `README.md` and `README.en.md` say the same

What you contribute is published under [MIT](LICENSE), like the rest of the project.

## Licences

Zabu's code is under [MIT](LICENSE). You may use, change and share it, also commercially, as long as you keep the copyright notice. **The models and the files made from them have their own licences:**

| Part | From | Licence |
|---|---|---|
| Speech model (downloaded) | [VISAI OpenSpeech](https://huggingface.co/VISAI-AI/visai-openspeech-offline-flash-preview) by VISAI AI, [converted to Core ML](https://huggingface.co/tawankri/visai-openspeech-flash-coreml) by tawankri | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| `visai-mel-stats.json` (in the app) | Values from VISAI OpenSpeech | CC BY-SA 4.0 |
| Word-listening model `typhoon-edge` (in the app) | [Typhoon ASR Edge](https://huggingface.co/typhoon-ai/typhoon-asr-edge) by SCB 10X. This project converted only its encoder and CTC part to 8-bit Core ML ([how](scripts/edge/convert.py)) | CC BY-SA 4.0 |
| Rewriting model (downloaded) | [Typhoon 2.5 4B](https://huggingface.co/tawankri/typhoon2.5-qwen3-4b-mlx-4Bit) by SCB 10X, converted to MLX by tawankri | Apache 2.0 |
| Translation model (downloaded) | [ChindaMT 4B](https://huggingface.co/veha/ChindaMT-4B-MLX-4bit) by iApp AI Research, converted to MLX by veha | Apache 2.0 |
| Word search in `WordSearch.swift` and `ThaiSpelling.swift` | Adapted from [code by Warit Sirichotedumrong](https://github.com/warit-s/typhoon-asr-edge) | [Apache 2.0](Licenses/Apache-2.0.txt) |

The AI key runs on [MLX](https://github.com/ml-explore/mlx) and [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) (MIT) with [swift-transformers](https://github.com/huggingface/swift-transformers) (Apache 2.0). All software inside the app and its licences are listed in [THIRD-PARTY.txt](Licenses/THIRD-PARTY.txt).
