# Zabu Stage 4: English UI and Ready to Distribute

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Somebody who does not know this project can install Zabu, read it in Thai or English, and trust what is in it. Nothing is published.

**Architecture:** Both languages stand next to each other in the code: `L("ไทย", "English")`. The compiler then makes sure that no text lacks a translation. The language is macOS's own per-app setting (`AppleLanguages` in the app's defaults), so Zabu's picker and System Settings always agree. A script turns the signed app into a `.dmg`, notarized when the Mac has a Developer ID.

**Tech Stack:** Swift 6, SwiftUI, Swift Testing, `hdiutil`, `codesign`, `notarytool`, GitHub Actions. No new dependency.

**Spec:** [2026-12-23-zabu-full-mvp-design.md](../specs/2026-12-23-zabu-full-mvp-design.md), sections 5 and 6

**Why not `.xcstrings`:** the `native` build system, which this project needs for MLX, does not compile them. With two languages and about 250 texts, a function is less to maintain than two key files.

## Global Constraints

- macOS 15+, Apple Silicon. Always `--build-system native`.
- Thai texts keep their wording, unless this plan says otherwise. English is short, in sentence case, and calls the dog "Zabu".
- The language changes after reopening the app. What the user said, taught words, prompts and language data are never translated.
- F5 must not get slower. The language is read once per process.
- Nothing from `local/` in git, tests or documents. No transcribed text in logs.
- **Not without the owner:** create a repository, push, publish, enrol with Apple, merge into `main`.
- Never put an "Apple Development" certificate on a file for others: it carries the owner's name.
- One build configuration at a time. About 4 to 5 GB stay free during the work. Stop below 3.5 GB.
- Commits: Conventional Commits in English, on `feat/mvp`.

## Review Focus

1. **A Mac set to neither Thai nor English, or to several languages:** the first of the two in the list wins, otherwise English (Task 1).
2. **English texts that are longer than the Thai ones:** nothing is cut off in the bar, the tabs, the buttons and the onboarding (Task 2).
3. **A text put together from parts** (verb + notice, key name + instruction): reads as a sentence in both languages (Tasks 1 and 2).
4. **The first start from the `.dmg` or from Downloads, with Hardened Runtime on:** the microphone, pasting, the F5 key and both kinds of models still work (Task 4).
5. **A fresh clone without `local/`, models or certificates:** it builds, the tests pass, and the app starts (Task 6).

## Files

| File | Responsibility |
|---|---|
| `Sources/ZabuCore/Language.swift` (new) | `Language`, `L(_:_:)`, which language to use |
| `Sources/Zabu/LanguagePicker.swift` (new) | reads and writes the per-app language |
| `Support/{th,en}.lproj/InfoPlist.strings` (new) | the microphone question in both languages |
| `Support/Zabu.entitlements` (new) | the microphone, for Hardened Runtime |
| `scripts/make-dmg.sh` (new) | `.dmg`, signed and notarized when possible |
| `scripts/third-party-licenses.sh`, `Licenses/THIRD-PARTY.txt` (new) | licences of everything that is linked in |
| `README.en.md`, `CHANGELOG.md`, `Support/zabu-cask.rb` (new) | documents, and a Homebrew cask to fill in |
| `.github/workflows/test.yml` (new) | build and test |
| `Tests/ZabuTests/LanguageTests.swift` (new) | no Thai text without English |

---

### Task 1: Two languages below the windows

**Files:** Create `Language.swift`, `Tests/ZabuCoreTests/LanguageTests.swift`. Modify `BarPosition.swift`, `Presentation.swift`, `Rewrite.swift` (names), `DictationController.swift`, `Shortcut.swift`, `Tests/TestSupport`.

**Produces:**

```swift
public enum Language: String, Sendable, CaseIterable {
    case thai = "th", english = "en"
    @TaskLocal public static var current: Language   // default: best(of: Locale.preferredLanguages), once per process
    public static func best(of preferred: [String]) -> Language
}
public func L(_ thai: String, _ english: String) -> String
// TestSupport: a suite trait `.language(.thai)` that sets Language.current while the tests run
```

- [ ] **Step 1: Write the failing tests:** `best(of:)` gives `["th-TH"]` → thai, `["en-US", "th-TH"]` → english, `["ja-JP", "th-TH"]` → thai, `["ja-JP"]` → english, `[]` → english. In English: `RewriteMode.translate.name == "To English"`, `Presentation` while listening hands-free says `Tap F5 when you are done`, `BarPosition.bottom.name == "Bottom center"`, `Shortcut.name(of: .micKey) == "Mic key (F5)"`. In `DictationControllerTests`: silence gives `No speech heard`, and a failed translation gives `Could not translate. Pasted the original text.`
- [ ] **Step 2: Run** `.superpowers/t.sh 'Language|Presentation|DictationController'`. Expected: FAIL, the new tests only.
- [ ] **Step 3: Implement.** Put `L` around every text a user sees in these files. Write notices that are put together from parts as whole sentences per case. Names of the modes: `AI prompt`, `Polite`, `Casual`, `Formal`, `To English`.
- [ ] **Step 4: Give the existing suites that compare Thai texts the trait** `.language(.thai)`. The Mac that runs them may be set to English, as this one is. Run the same command. Expected: PASS.
- [ ] **Step 5: Commit** `feat: status and notices in English`

### Task 2: Windows, menu and the choice of language

**Files:** Create `LanguagePicker.swift`, `Support/*.lproj`, `Tests/ZabuTests/LanguageTests.swift`. Modify every view in `Sources/Zabu`, `AppModel.swift`, `ModelDownloads.swift`, `Info.plist`, `build-app.sh`, `RenderSheet.swift`.

**Consumes:** `L`, `Language`. **Produces:** `AppLanguage.chosen(in: UserDefaults) -> Language?` and `AppLanguage.choose(_ language: Language?, in: UserDefaults)`; nil means the language of the Mac.

- [ ] **Step 1: Write the failing tests:**
  - `everyThaiTextHasEnglish`: reads `Sources/Zabu/*.swift`, `DictationController.swift`, `Shortcut.swift`, `BarPosition.swift` and `Presentation.swift`. Every string literal with a Thai letter must follow `L(` directly. A short list of exceptions stands in the test, each with its reason (the name "ไทย", examples of what somebody said, ครับ/ค่ะ).
  - `choosingALanguage`: choosing `.english` stores `["en"]` under `AppleLanguages`, choosing nil removes the key, and a value that System Settings wrote (`["th-TH", "en-US"]`) is read as thai. Uses its own `UserDefaults` suite.
- [ ] **Step 2: Run** `.superpowers/t.sh '^ZabuTests\.Language'`. Expected: FAIL, with the list of texts.
- [ ] **Step 3: Translate all views.** Dates in the history follow the language. Picker in the general tab: `ภาษา / Language` with `ตามเครื่อง`/`Same as this Mac`, `ไทย`, `English`, and below it `มีผลเมื่อเปิด Zabu ใหม่`/`Applies after reopening Zabu`, with a button `เปิดใหม่ตอนนี้`/`Reopen now`. The button waits until no dictation is running.
- [ ] **Step 4: `Info.plist`:** `CFBundleDevelopmentRegion` = `en`, `CFBundleLocalizations` = `en`, `th`. The microphone text goes into both `InfoPlist.strings`, which `build-app.sh` copies.
- [ ] **Step 5: Render every window in English and Thai**, light and dark, and the bar with its longest texts. Look at them. Expected: nothing cut off, no Thai in the English windows apart from the exceptions.
- [ ] **Step 6: Run the tests** and commit `feat: Zabu in English`

### Task 3: What a new user would trip over

Small things that were put aside in stages 1 to 3 and that a stranger would meet. One test each, seen failing first.

- [ ] **Step 1: Keys.** ⌥F5 recorded through `กำหนดเอง…` is stored as `.optionMicKey` and named `⌥F5`.
- [ ] **Step 2: First start.** The onboarding opens at once and not only after the model has loaded.
- [ ] **Step 3: Downloads.** The message about too little space says how much has to be freed, not only the total. Cancelling answers within a second while a file is being checked.
- [ ] **Step 4: Translating.** When Typhoon leaves a correction cue in its answer, `mayKeepCorrection` is true.
- [ ] **Step 5: Examples.** A file of which no entry can be read is set aside and not overwritten. Deleting the last single example keeps a set-aside file. Quitting tries again to save examples that could not be saved. The list shows the ending next to `สุภาพ`, and the caption says `ของแต่ละโหมดและคำลงท้าย`.
- [ ] **Step 6: Memory.** `RewriterHost.unload()` waits for a release that has already begun, so two models never overlap.
- [ ] **Step 7: A damaged app.** Without the speech bundle, boosting is off and dictation works, instead of a crash.
- [ ] **Step 8: Run** `test-all.sh`. Expected: all pass. Commit `fix: rough edges for new users`

### Task 4: A file to install

**Files:** Create `Zabu.entitlements`, `make-dmg.sh`. Modify `build-app.sh`.

- [ ] **Step 1: Hardened Runtime for every build**, also the owner's, so that what is tested is what ships: `codesign --options runtime --entitlements Support/Zabu.entitlements` with only `com.apple.security.device.audio-input`. Use `--timestamp` for a Developer ID only.
- [ ] **Step 2: Build with the owner's certificate and check.** `codesign -d --entitlements -` lists the one entitlement, `--self-test-rewrite` says `ok`, and a dictation from a file gives a text. The microphone itself is a check for the owner (Task 7).
- [ ] **Step 3: `scripts/make-dmg.sh`:**
  - Builds the app, puts it with a link to `/Applications` into `build/Zabu-<version>.dmg` (`hdiutil`, `UDZO`), and prints size and SHA-256. The version comes from `Info.plist`.
  - Signs with `Developer ID Application` when there is one, and otherwise ad hoc. It refuses an `Apple Development` identity and says why.
  - With `ZABU_NOTARY_PROFILE` (a `notarytool` keychain profile) it notarizes and staples. Without it, it says that the file is not notarized. No password is ever an argument or in a file.
- [ ] **Step 4: Check the file:** mount it, compare the app with `build/`, verify the signature, run the self-test from the mounted copy, unmount. Add the quarantine attribute to a copy and record what `spctl --assess` says. Expected without a Developer ID: `rejected`. The README has to say so.
- [ ] **Step 5: Commit** `feat: build a disk image to install from`

### Task 5: Documents and licences

- [ ] **Step 1: `third-party-licenses.sh`** collects name, version, link and full licence text of every package linked into the app (from `Package.resolved` and the checkouts, without build-only ones such as `swift-syntax`) and of the MLX shaders into `Licenses/THIRD-PARTY.txt`. It fails when a package has no licence file. The app contains the file, and the about window opens it. Test: the file names every linked package in `Package.resolved`.
- [ ] **Step 2: `README.md` and `README.en.md`,** linked to each other and with the same content: what it does, installing from the `.dmg`, opening an app that is not notarized, building it, privacy, limits, licences. The way to open it, as [Apple describes it](https://support.apple.com/en-au/102445): try to open it once, then System Settings → Privacy & Security → Open Anyway. Also said plainly: an ad-hoc signed version asks for its permissions again after every update.
- [ ] **Step 3: `CHANGELOG.md`** with `0.1.0 (unreleased)`, written for users.
- [ ] **Step 4: `Support/zabu-cask.rb`** with `OWNER`, version and SHA-256 to fill in. Check it with `ruby -c` and `brew style`. The [official Homebrew casks need a notarized app](https://docs.brew.sh/Acceptable-Casks), so it is for the owner's own tap until then. The README does not mention Homebrew before there is something to install.
- [ ] **Step 5: `.gitignore`:** `.agents/`, `.claude/`, `skills-lock.json`, so that they are not published by accident.
- [ ] **Step 6: Commit** `docs: English README, changelog and licences`

### Task 6: A clean copy works, and CI

- [ ] **Step 1: `.github/workflows/test.yml`:** on push and pull request, on the arm64 macOS image with the Xcode this project is built with (look the label up in `actions/runner-images` first), `swift build` and `swift test` with `--build-system native`, SwiftPM cache, `permissions: contents: read`, and actions pinned to a commit.
- [ ] **Step 2: Do by hand what CI will do:** `git clone` the branch into the scratchpad, without `local/` and without a certificate, and run exactly the commands of the workflow. Then run `build-app.sh` there and the self-test for resources. Expected: tests pass, those with models are skipped, and the app is built. Delete the clone.
- [ ] **Step 3: Check the workflow file** as YAML. Whether GitHub runs it is only known after the first push. Say so.
- [ ] **Step 4: Commit** `ci: build and test`

### Task 7: The whole app, and a clean history

- [ ] **Step 1: `docs/mvp.md`:** stage 4 done, and checks 31–34: switch to English and back; install from the `.dmg` into Applications and go through the first start; dictate with F5 and ⌥F5 from that copy; open the licences. Order all 34 checks so that the owner can do them in one go.
- [ ] **Step 2: Run** `test-all.sh`. Measure plain F5 three times. Expected: all pass, and a median as in stage 3 (0.14 to 0.18 s on a busy Mac). Commit `docs: stage 4`.
- [ ] **Step 3: Final review** by a fresh reviewer, one round of fixes, tests, signed app and `.dmg`.
- [ ] **Step 4: Look for private things in all commits:** home paths, names, e-mail addresses, keys, sound files, texts from `local/`. Report kinds and counts, never contents. Known: two `.pyc` files with the owner's home path, added in 349eed4 and deleted in 4430c0e.
- [ ] **Step 5: Remove those two files from the history of `feat/mvp`.** First write a backup with `git bundle create local/zabu-before-cleanup.bundle --all` and verify it. Then rewrite only the commits from 349eed4 on. `main` is older and stays as it is. Expected: the tree is identical before and after (`git diff` empty), `main` is still an ancestor, no `.pyc` in any commit of a branch.
- [ ] **Step 6: Delete** `.build`, the plan workspace and temporary files.

## Left for the owner

- Test the 34 checks, then decide on merging into `main`.
- Choose the name on GitHub, and whether the commits may show the current e-mail address. It is in every commit and becomes public with the first push. Changing it rewrites `main` too, so it is best done right before that.
- Apple Developer ($99 a year), for an app that opens without a warning.
- Check the name Zabu against trademarks (DIP in Thailand, USPTO). One web search found no app of that name, which proves nothing.
