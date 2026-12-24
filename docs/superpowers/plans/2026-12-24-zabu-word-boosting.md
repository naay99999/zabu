# Zabu Word Boosting Implementation Plan (stage 2 of 4)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Zabu hears the words on the user's list more often, and the speech model takes up 394 MB instead of 715 MB.

**Architecture:** A second, small speech model (Typhoon ASR Edge) runs next to VISAI and gives, per 80 ms, how likely every piece of text is. A search looks for each listed word in that, and a found word replaces the matching part of VISAI's text. The search and the replacement are pure code in `ZabuCore`. Running the model and combining the two is in `ZabuSpeech`, behind the existing `TranscriptionEngine` protocol. Any failure returns VISAI's text unchanged.

**Tech Stack:** Swift 6, Core ML, Accelerate, Swift Testing. Only on the development Mac, only for the conversion: Python 3.12, torch 2.8.0, NeMo 3.1.0, coremltools 9.0.

**Spec:** `docs/superpowers/specs/2026-12-23-zabu-full-mvp-design.md` (sections 2 and 3, and วัดผล). Section 3's "learning from AI results" belongs to stage 3.

**What the reference does, and what is taken over:** The [reference](https://github.com/warit-s/typhoon-asr-edge/tree/HEAD/boosting) (Apache 2.0) has three layers: a search in the CTC output, a second opinion from the transducer (TDT) head, and 300 decision trees that accept or reject. It took 2–3.5 s and wrote 6 wrong words when none of 40 listed words were spoken. Zabu starts with the first layer only, for two reasons. The bundled word list already has Thai spellings written by people, so no spelling model is needed. And VISAI's text is independent evidence about what was said, which can take the place of the second opinion. Task 2 measures whether that is enough before any Swift is written.

## Global Constraints

- macOS 15+, Apple Silicon, Swift 6. Every `swift build` and `swift test` uses `--build-system native`.
- Nothing leaves the Mac. Nothing large downloads without a click.
- `local/` holds the owner's voice and words. Print totals only. Nothing derived from it (words, texts, file names with words) goes into the repo.
- **On by default only when all hold** on the owner's 10 recordings, with 93 dev words + the 4 taught ones: ≥ 34 of 44 terms; at most 2 wrong insertions with the 40 absent words alone, and at most 2 with a full list of 150; at most 0.3 s added (median, M4, 150 words). Otherwise the feature ships switched off, with the real numbers reported. The limits are not changed to make it pass.
- The 10 recordings are the acceptance test. Thresholds are tuned on made-up sentences spoken by the system voice (`say -v Kanya`), never on the recordings.
- With boosting off, F5 stays at a median of ≤ 0.15 s and the Edge model is not loaded.
- Keep ≥ 8 GB free. Check `df -h` before Task 1 and before every release build.
- Work on `feat/mvp`. Local commits only, through `bash .superpowers/commit.sh "<message>"`. No push, no merge.

## Review Focus

1. **A listed word that sounds like an ordinary Thai word** (`test` / เทศ, `log` / ล็อก, `API` / เอพี): ordinary speech stays as it is (Tasks 2 and 4).
2. **The Edge model is missing, damaged or slow:** the user gets VISAI's text, no later than 1 s after VISAI finished, and nothing is lost (Task 5).
3. **Speech longer than 30 s, or a word at the join of two segments:** replacements land in the right segment and no word is doubled (Task 5).
4. **The user quits, or the disk is full, while VISAI's files are being cleaned up:** the next start either has a working model or offers the download, never a model that looks ready and is not (Task 6).
5. **A word VISAI already wrote correctly, or that the word list would have fixed anyway:** it appears once, with the user's spelling (Tasks 3 and 5).

## Files

| File | Responsibility |
|---|---|
| `scripts/edge/convert.py` | `.nemo` → Core ML, plus the reference numbers for tests |
| `scripts/edge/measure.py` | reference measurement and threshold tuning |
| `scripts/edge/speak.sh`, `scripts/edge/sentences.txt` | made-up tuning speech |
| `Sources/ZabuSpeech/Resources/typhoon-edge.mlmodelc`, `typhoon-edge.model` | the bundled model and its tokenizer |
| `Sources/ZabuCore/WordList.swift` | which words to listen for, and their spellings |
| `Sources/ZabuCore/WordSearch.swift` | finds one word in the CTC output |
| `Sources/ZabuCore/WordPlacer.swift` | which finds are accepted, and where they go in the text |
| `Sources/ZabuSpeech/EdgeModel.swift` | samples → CTC output |
| `Sources/ZabuSpeech/BoostingEngine.swift` | VISAI + Edge + search, with a time limit |

---

### Task 1: Convert Typhoon Edge

**Files:** Create `scripts/edge/convert.py`, `scripts/edge/requirements.txt`; the two resources; `local/golden/edge/` (not committed).

**Interfaces:**
- Produces: a Core ML model with input `mel` `[1, 80, 3001]` Float32 and `length` `[1]` Int32 (valid mel frames), output `logp` `[1, 376, 2049]` (log probabilities; the blank is 2048). Normalisation per utterance happens before the model.
- Produces: `local/golden/edge/<stem>.{mel,logp}.f32` from NeMo for all 10 recordings.

- [ ] **Step 1:** Free space: delete `.build/arm64-apple-macosx/debug` (rebuilt later). Create the Python environment in the scratchpad with `UV_LINK_MODE=clone uv venv --python 3.12`, installing the versions in `asrenv-packages.txt`. `df -h` shows ≥ 8 GB, otherwise stop and tell the owner.
- [ ] **Step 2:** Load `typhoon_asr_edge.nemo` (revision `292f9ef53c50c5ca7c07970dd8d7a56dc05b4e80`, SHA-256 `5a66e44bf6467c91ca01898cd166c7c57dc1482f5da66026fc87102fd78aa3b9`) and write the golden files.
- [ ] **Step 3:** Trace encoder + CTC head with the fixed shape above and convert twice: 16-bit and 8-bit weights. Compare with the golden files on valid frames.
  Expected: the best piece per frame is the same on ≥ 99% of frames (16-bit) and ≥ 98% (8-bit), with padding after the audio making no difference.
- [ ] **Step 4:** Take the 8-bit model when Task 2 scores the same with it, otherwise the 16-bit one. Compile with `xcrun coremlcompiler compile`. If `coremlcompiler` is missing, use `MLModel.compileModel` from a Swift one-liner.
  Expected: ≤ 50 MB. **It is committed to git**, so that anyone can build the app without Python. If it is larger than 50 MB, stop and ask the owner.
- [ ] **Step 5:** Commit `build: convert Typhoon ASR Edge to Core ML`.

### Task 2: Choose the method and the thresholds

**Files:** Create `scripts/edge/measure.py`, `scripts/edge/speak.sh`, `scripts/edge/sentences.txt`, `Tests/BoostCases/{absent.txt,README.md}`.

**Interfaces:**
- Produces: the numbers Tasks 3–5 use as constants, written in `Tests/BoostCases/README.md`: gate on the average score, gate on the worst piece, similarity gate, extra strictness for short words.

- [ ] **Step 1:** Write 60 sentences the way a developer dictates: 40 with one to three dev words, 20 without any that contain sound-alikes (เทศ, ล็อกบ้าน, เอพี, ซีอิ๊ว, แคชเชียร์, คลาสเรียน). None may resemble the owner's 10. `speak.sh` turns them into 16 kHz wav in the scratchpad at three speeds.
- [ ] **Step 2:** `absent.txt`: the 40 product names that no recording contains. Full list = 93 + 4 + 40 + 13 more absent words.
- [ ] **Step 3:** `measure.py` runs two methods over the same CTC output:
  - **A:** the reference search (at most 6 frames per piece, one skipped character at −5), fixed gates, plus a **similarity gate**: the replaced part of VISAI's text has to sound like the word. Spellings come from the word list, then from the reference's rules.
  - **C:** the complete reference (TDT head and trees), as a yardstick only.
- [ ] **Step 4:** Tune A's four numbers on the made-up speech: most words found, with at most 2 wrong insertions in all 180 clips for each list. Write them down.
- [ ] **Step 5:** Only now measure A and C on the 10 recordings, once.
  - **A reaches 34/44 with ≤ 2 wrong in both checks:** continue with A.
  - **A misses, C passes:** stop. Show the owner both results and what C would cost (TDT head in Core ML, 55 features, 300 trees, estimated time), and ask.
  - **Both miss:** continue with A, switched off by default. Tasks 3–5 stay the same.
- [ ] **Step 6:** Write the results (totals only) into the README of the cases. Commit `test: choose how to boost words`.

### Task 3: Which words, and finding them

**Files:** Create `WordList.swift`, `WordSearch.swift`; modify `SentencePieceDecoder.swift`; tests `WordListTests.swift`, `WordSearchTests.swift`.

**Interfaces:**
```swift
public struct ListenedWord: Sendable, Equatable { public var term: String; public var spellings: [String] }
public enum WordList {
    public static let limit = 150
    /// Taught words first (newest first), then the dev words that are switched on.
    public static func words(user: [VocabularyEntry], builtIn: [VocabularyEntry], disabledBuiltIn: Set<String>) -> [ListenedWord]
}
public struct CTCFrames: Sendable { public init(logProbabilities: [Float], frames: Int, pieces: Int) }   // the blank is the last piece
public struct WordFind: Sendable, Equatable { public var term: String; public var spelling: String; public var score: Float; public var worst: Float; public var frames: Range<Int> }
public struct WordSearch: Sendable {
    public init(pieces: [String])
    public func find(_ words: [ListenedWord], in frames: CTCFrames) -> [WordFind]     // the best spelling of each word
}
extension SentencePieceDecoder { public var texts: [String] }    // index = id, "" for control pieces
```

- [ ] **Step 1:** Failing tests for `WordList`: taught words come first and newest first; the total is at most 150; switched-off words are absent; a term in both lists appears once with the spellings of both; the term itself is one of the spellings; spellings are lowercase without spaces and characters no piece contains; empty ones are dropped.
- [ ] **Step 2:** Failing tests for `WordSearch` with a toy set of pieces and hand-made frames: finds a word split into different pieces; prefers one long piece or several short ones by score; reports the right frame range; a word longer than 6 frames per piece is not found; one skipped character costs 5; blanks and repeats inside a word are allowed; nothing is found in silence.
- [ ] **Step 3:** Implement. Precompute each spelling's lattice once per list, use unsafe buffers in the inner loop, spread words over the cores with `DispatchQueue.concurrentPerform`.
- [ ] **Step 4:** Local test (skipped without `local/`): the scores match `measure.py` within 0.01 for all 97 words on two recordings.
  Expected: the search for 150 words in 30 s of speech takes ≤ 60 ms in a release build.
- [ ] **Step 5:** Commit `feat: find listed words in speech`.

### Task 4: Accept and place

**Files:** Create `WordPlacer.swift`; test `WordPlacerTests.swift`.

**Interfaces:**
```swift
public enum WordPlacer {
    /// `heard` is what the Edge model itself understood, with the frame of every character.
    public static func place(_ finds: [WordFind], heard: [(character: Character, frame: Int)], in text: String,
                             spellings: [String: [String]]) -> (text: String, replacements: [Correction])
    static func soundKey(_ text: String) -> String     // merges ร/ล, ศ/ษ/ซ/ส, ท/ธ …, drops tone marks and silenced letters
    static func similarity(_ a: String, _ b: String) -> Double   // 0…1 over sound keys
}
```

- [ ] **Step 1:** Failing tests:
  - replaces the matching part: "ช่วยคอมมิดโค้ด" + `commit` → "ช่วย commit โค้ด", replacement `คอมมิด → commit`
  - leaves a part that does not sound like the word (similarity gate): "ไปเทศบาล" + `test` stays
  - never cuts an English word, never leaves a tone mark or a leading vowel behind
  - two finds over the same frames: the better one wins; a long word beats a short one inside it
  - the word is already there in the user's spelling: text unchanged, no replacement
  - different upper or lower case only: the user's spelling wins
  - the word is missing from the text altogether: inserted only when the score clears the stricter gate from Task 2, otherwise dropped
  - spaces only between Thai and English, as `Vocabulary` does
- [ ] **Step 2:** Implement with the constants from Task 2. Alignment is Levenshtein between `heard` and `text`.
- [ ] **Step 3:** Commit `feat: put found words into the text`.

### Task 5: Run it next to VISAI

**Files:** Create `EdgeModel.swift`, `BoostingEngine.swift`; modify `MelFrontend.swift` (second normalisation), `TranscriptionEngine.swift`, `VisaiEngine.swift`, `DictationController.swift`, `Package.swift` (resources), `zabu-eval/main.swift`; tests `EdgeModelTests.swift`, `BoostingEngineTests.swift`, and additions to `DictationControllerTests.swift`.

**Interfaces:**
```swift
public struct Transcript: Sendable, Equatable { public var text: String; public var replacements: [Correction] }
// TranscriptionEngine: transcribe(_ samples: [Float]) async throws -> Transcript   (preview keeps returning String)
public protocol FrameModel: Sendable { func prepare() async throws; func unload() async; func frames(_ samples: [Float]) async throws -> CTCFrames }
public actor EdgeModel: FrameModel
public actor BoostingEngine: TranscriptionEngine {
    public init(base: any TranscriptionEngine, model: any FrameModel, pieces: [String], patience: Duration = .seconds(1))
    public func setWords(_ words: [ListenedWord]?) async     // nil switches boosting off and frees the model
}
```

- [ ] **Step 1:** Failing local test: `MelFrontend` in its NeMo form matches the golden mel within 0.01 (symmetric Hann window, mean and deviation per utterance over valid frames), and the VISAI form still matches its own golden file.
- [ ] **Step 2:** Failing local test: `EdgeModel` agrees with the golden CTC output on ≥ 98% of the best pieces, for a 3 s and a 25 s recording.
- [ ] **Step 3:** Failing tests for `BoostingEngine` with fakes: both models start at the same time; an Edge error, a slow Edge (> `patience` after the base finished) and an Edge that cannot load each return the base text; `preview` never touches Edge; two segments are boosted separately and joined; `setWords(nil)` unloads; cancelling cancels both; `prepare` succeeds when only Edge fails.
- [ ] **Step 4:** Failing test for the controller: replacements from boosting come first in the history entry, followed by the word list's, so that teaching from the history changes the word that was really heard.
- [ ] **Step 5:** Implement. Pick `.cpuAndNeuralEngine` or `.cpuAndGPU` for Edge by measuring which adds less time next to VISAI.
- [ ] **Step 6:** `zabu-eval --boost LISTS` (a JSON file of word lists, in `local/`) prints terms, wrong insertions and the added median for each list. It reports totals unless `--texts` is given.
- [ ] **Step 7:** Run the acceptance check once in a release build and compare with the limits in Global Constraints. Record the numbers in `Tests/BoostCases/README.md`. Set the default accordingly.
- [ ] **Step 8:** Commit `feat: boost listed words`.

### Task 6: Give back 320 MB

**Files:** Modify `ModelStore.swift`, `ModelManifest.swift`, `ModelDownloads.swift`, `AppModel.swift`, `ModelsSettings.swift`, `ModelSection.swift`; tests `ModelStoreTests.swift`, `ModelDownloadsTests.swift`, `AppModelTests.swift`.

**Interfaces:**
- `ModelFile.isOnlyForCompiling: Bool` (true for everything inside the three `.mlpackage` folders).
- `ModelStore.discardSources() throws`: writes `compiled.json` (manifest revision, and name and total size of each compiled model) into the compiled folder, then deletes the packages. In that order.
- `ModelStore.discardCompiled() throws`: for downloading again.

- [ ] **Step 1:** Failing tests:
  - ready = every kept file is complete **and** (all packages are complete **or** `compiled.json` fits this manifest and what is on disk)
  - after `discardSources` the model is ready, `sizeOnDisk` is smaller, and a fresh store on the same folder agrees
  - stopping after the marker but before the last deletion: still ready, and the next call finishes the deletion
  - a compiled model is missing or has a different size: `.partial`, and a download fetches the packages only
  - a different revision in the marker: `.partial`
  - `compiled.json` cannot be written: nothing is deleted
- [ ] **Step 2:** Implement. The app calls `discardSources` after `controller.load()` succeeded, never the engine itself, so `zabu-eval` keeps its files in `local/`.
- [ ] **Step 3:** When loading fails and the sources are gone, the row shows "ลองใหม่" and "ดาวน์โหลดใหม่ (341 MB)". Test: nothing downloads until the button is pressed.
- [ ] **Step 4:** Commit `feat: keep only the compiled speech model`.

### Task 7: Settings

**Files:** Modify `UserSettings.swift`, `AppModel.swift`, `SettingsView.swift` (VocabularySettings, AboutView), `README.md`; tests `UserSettingsTests.swift`, `AppModelTests.swift`, `RenderSheet.swift`.

- [ ] **Step 1:** Failing tests: `boostsWords` defaults to the result of Task 5 and survives an older `settings.json`; teaching, deleting or switching off a word updates the engine's list without a restart; switching boosting off frees the model.
- [ ] **Step 2:** Tab ศัพท์, above the lists: toggle **"ตั้งใจฟังศัพท์ในรายการนี้"** with the line "ฟังคำที่คุณสอนและศัพท์ dev ได้แม่นขึ้น ใช้เวลาเพิ่มราว X วินาที" (X = measured), and "ใช้ได้สูงสุด 150 คำ คำที่คุณสอนมาก่อน" when the list is longer. If it ships switched off, it carries the "ทดลอง" label.
- [ ] **Step 3:** Credits in the app and README: Typhoon ASR Edge by SCB 10X, CC BY-SA 4.0, converted to Core ML by this project; the search follows the Apache 2.0 reference by Warit Sirichotedumrong. State that the converted model stays under CC BY-SA 4.0.
- [ ] **Step 4:** Render the tab in light and dark, look at the pictures. Commit `feat: add the word boosting setting`.

### Task 8: Check the whole

- [ ] **Step 1:** All tests pass. `zabu-eval` without boosting: ≥ 29/44 terms, median ≤ 150 ms.
- [ ] **Step 2:** Clone the installed VISAI folder (`cp -Rc`) into a temporary folder, start the store on it, and confirm the clean-up there. Expected: about 394 MB, and the model loads. Only then start the signed app, which cleans up the real folder.
- [ ] **Step 3:** Signed app: size, footprint at rest with boosting on (≤ 150 MB above the 97 MB of stage 1), the log has no errors, F5 is restored on quit, `--self-test-rewrite` prints "ok".
- [ ] **Step 4:** Delete the Python environment and the trial files of this stage. `df -h` shows ≥ 8 GB.
- [ ] **Step 5:** Update `docs/mvp.md` (stage 2 done, test items: a taught word is heard better the next time; ordinary sentences with sound-alikes stay as they are). Commit `docs: describe word boosting`.
- [ ] **Step 6:** Final independent review of the branch from the commit before Task 1, with the Review Focus above.
