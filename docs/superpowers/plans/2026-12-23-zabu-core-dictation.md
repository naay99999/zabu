# Zabu Core Dictation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** แอป menu bar บน macOS ที่กดปุ่มไมค์ F5 แล้วพูดไทยปนอังกฤษ ได้ข้อความลงที่ cursor โดยทำงานบนเครื่องทั้งหมด

**Architecture:** SwiftPM package เดียว แบ่งเป็น `ZabuCore` (logic ล้วน ทดสอบได้โดยไม่ต้องมีสิทธิ์หรือโมเดล), `ZabuSpeech` (Core ML และการดาวน์โหลดโมเดล), `ZabuSystem` (ปุ่ม, ไมค์, วางข้อความ) และ `Zabu` (แอป) ลำดับการทำงานถูกคุมด้วย state machine แบบ pure function ส่วนที่แตะระบบเป็นแค่ตัวรับคำสั่ง

**Tech Stack:** Swift 6.4, SwiftPM, Swift Testing, Core ML, Accelerate, AVFoundation, NaturalLanguage, Carbon hotkeys, IOKit HID, AppKit + SwiftUI ไม่มี dependency ภายนอก

**Spec:** `docs/superpowers/specs/2026-12-23-zabu-core-dictation-design.md`

## Global Constraints

- macOS 15 ขึ้นไป, Apple Silicon เท่านั้น (`platforms: [.macOS(.v15)]`)
- เสียงและข้อความห้ามออกจากเครื่อง ใช้ network เฉพาะดาวน์โหลดโมเดล ไม่มี telemetry ห้าม log เนื้อหาที่ถอดเสียง
- ห้ามกด Enter หรือใส่ขึ้นบรรทัดใหม่ท้ายข้อความ
- ห้ามบันทึกเสียงลงดิสก์ ข้อความล่าสุดอยู่ในหน่วยความจำเท่านั้น
- `local/` เป็นข้อมูลส่วนตัว ห้าม commit ห้ามคัดลอกเนื้อหาไปไว้ใน test ที่ commit test ที่ใช้โฟลเดอร์นี้ต้องข้ามเมื่อไม่มีไฟล์
- โค้ดใช้ MIT โมเดล CC BY-SA 4.0 ให้เครดิต VISAI AI และ `tawankri` ใน README และหน้า About
- หน้าตาใช้ของมาตรฐาน macOS เท่านั้น ข้อความใน UI เป็นภาษาไทย
- **Commit:** ขั้น Commit ทำได้เฉพาะเมื่อเจ้าของโปรเจกต์อนุญาตแล้ว ถ้ายังไม่อนุญาตให้ข้าม ห้าม push ทุกกรณี ข้อความ commit เป็น Conventional Commits ภาษาอังกฤษ
- test ที่ไม่พึ่งกันรันขนานได้ แต่การวัดเวลาต้องรันเดี่ยว

## ค่าที่ตรวจจากไฟล์โมเดลจริงแล้ว

- **Mel:** preemphasis `y[i] = x[i] - 0.97*x[i-1]`, `y[0] = x[0]`; เติมศูนย์ให้ครบ 480000 samples; pad ศูนย์ 256 ทั้งสองข้าง; frame 512, hop 160 (3001 frames); window เป็น periodic Hann 400 จุด วางที่ index 56..<456; power spectrum 257 bins; mel แบบ Slaney (scale และ norm) 80 bins ช่วง 0–8000 Hz; `log(x + 5.960464477539063e-08)`; แล้ว `(x - mean) / std` ตาม `docs/superpowers/plans/assets/visai-mel-stats.json`
- **ความยาว:** `frames = n/160 + 1`, `encLen = ceil(frames/8)`
- **Encoder inputs (float32):** `_frontend_Div_output_0` `[1,3001,80]` = mel; `_frontend_Unsqueeze_5_output_0__f` `[1,3001,1]` = 1 เมื่อ `t >= frames` มิฉะนั้น 0; `_encoder_Cast_1_output_0` `[1,376,1]` = 1 เมื่อ `t < encLen` มิฉะนั้น 0; `unf{1,6,11,…,86}_bias` (18 ตัว) `[1,1,1,376]` = 0 เมื่อ `t < encLen` มิฉะนั้น -80
- **Encoder outputs:** `ctc_ids` int32 `[1,376]`, `enc` float16 `[1,376,768]`
- **Decoder (float16):** `decoder_cross_w8`: `enc` → `cross_k0…5`, `cross_v0…5` `[1,12,376,64]`; `decoder_step_w8`: `x` `[1,768]`, `self_add` `[1,1,1,257]`, `cross_add` `[1,1,1,376]`, `past_k/v0…5` `[1,12,256,64]`, `cross_k/v0…5` → `new_k/v0…5` `[1,12,1,64]`, `next_ids`
- **Tokens:** blank 0, eot 3, prompt `[2, 18, 12, 14, 16, 7, 9]`, ข้อความเริ่มที่ id 888; `emb.npy` float32 `[21888,768]`, `pos.npy` float32 `[576,768]`

## Review Focus

1. แตะปุ่มแล้วไม่ได้พูด หรือมีแค่เสียงรบกวน: ต้องไม่วางข้อความมั่ว (Task 4, 9)
2. ผู้ใช้สลับแอประหว่างถอดเสียง: ต้องไม่วางลงแอปที่ไม่ตั้งใจ ให้เก็บใน clipboard และแจ้ง (Task 8)
3. ไมค์หลุดกลางคัน เช่น ถอด AirPods: ถอดเสียงส่วนที่อัดได้แล้ว ไม่ค้างในสถานะฟัง (Task 7)
4. clipboard เดิมเป็นรูปหรือไฟล์: ต้องกลับมาครบทุกชนิดข้อมูล (Task 8)
5. โมเดลวนคำซ้ำจนเต็มโควตา: ใช้ผล CTC ของช่วงนั้นแทน (Task 5)

## File Structure

```
Package.swift
Sources/ZabuCore/     DictationMachine, ThaiText, Vocabulary, DevVocabulary, FillerFilter,
                      CorrectionFinder, UserSettings, AudioSegmenter, MelFrontend, SentencePieceDecoder,
                      NpyArray, KeyRemap, Hotkey, PasteDecision
  Resources/          visai-mel-stats.json, dev-vocabulary.json
Sources/ZabuSpeech/   TranscriptionEngine, VisaiEngine, VisaiDecoder, ModelManifest, ModelStore
Sources/ZabuSystem/   KeyRemapper, HotkeyCenter, AudioRecorder, TextInserter, Permissions
Sources/Zabu/         ZabuApp, DictationController, MenuContent, SettingsView, OnboardingView, CorrectionView
Sources/zabu-eval/    main.swift
Tests/ZabuCoreTests, ZabuSpeechTests, ZabuSystemTests
scripts/build-app.sh  Support/Info.plist  README.md  LICENSE  .gitignore
```

---

### Task 1: Package และ state machine ของปุ่ม

**Files:** Create `Package.swift`, `.gitignore` (`.build/`, `build/`, `local/`, `.DS_Store`), `LICENSE` (MIT), `Sources/ZabuCore/DictationMachine.swift` · Test `Tests/ZabuCoreTests/DictationMachineTests.swift`

**Interfaces — Produces:**

```swift
public struct DictationMachine: Sendable, Equatable {
  public enum State: Sendable, Equatable { case idle, held(since: TimeInterval), latched, transcribing }
  public enum Event: Sendable { case press(TimeInterval), release(TimeInterval), cancel, stopRequested, finished }
  public enum Effect: Sendable, Equatable { case none, startRecording, stopAndTranscribe, discardRecording, cancelTranscription, notifyBusy, notifyNotReady }
  public static let tapThreshold: TimeInterval = 0.3
  public private(set) var state: State
  public var isReady: Bool          // โมเดลโหลดแล้วและมีสิทธิ์ไมค์
  public init(isReady: Bool = false)
  public mutating func handle(_ event: Event) -> Effect
}
```

`stopRequested` ใช้เมื่อครบ 5 นาทีหรือไมค์หลุด target ที่ยังไม่มีไฟล์ให้เพิ่มใน `Package.swift` ตอนถึง task นั้น

- [ ] **Step 1: เขียน test**

```swift
@Test func holdThenRelease() {
  var m = DictationMachine(isReady: true)
  #expect(m.handle(.press(10)) == .startRecording)
  #expect(m.handle(.release(11)) == .stopAndTranscribe)
  #expect(m.state == .transcribing)
  #expect(m.handle(.finished) == .none); #expect(m.state == .idle)
}
@Test func tapLatchesThenTapStops() {
  var m = DictationMachine(isReady: true)
  _ = m.handle(.press(10))
  #expect(m.handle(.release(10.29)) == .none); #expect(m.state == .latched)
  #expect(m.handle(.press(20)) == .stopAndTranscribe)
  #expect(m.handle(.release(20.1)) == .none); #expect(m.state == .transcribing)
}
@Test func releaseAtThresholdIsHold() // press 0, release 0.3 → .stopAndTranscribe
@Test func cancelWhileHeldIgnoresLaterRelease() // press, cancel → .discardRecording, release → .none, idle
@Test func cancelWhileTranscribing() // → .cancelTranscription, idle
@Test func pressWhileTranscribingIsBusy() // → .notifyBusy, state คงเดิม
@Test func pressWhenNotReady() // isReady false → .notifyNotReady, idle
@Test func stopRequestedEndsHeldAndLatched() // ทั้งสองแบบ → .stopAndTranscribe
@Test func idleIgnoresReleaseCancelStopFinished() // ทุก event → .none, idle
```

- [ ] **Step 2:** `swift test --filter DictationMachineTests` → FAIL (ไม่พบ `DictationMachine`)
- [ ] **Step 3:** เขียน `DictationMachine` ตาม signature
- [ ] **Step 4:** รันคำสั่งเดิม → PASS
- [ ] **Step 5: Commit** `feat: add package and dictation state machine`

### Task 2: พจนานุกรมและคำติดปาก

**Files:** Create `Sources/ZabuCore/{ThaiText,Vocabulary,DevVocabulary,FillerFilter}.swift`, `Sources/ZabuCore/Resources/dev-vocabulary.json` · Test `Tests/ZabuCoreTests/{VocabularyTests,FillerFilterTests}.swift`

**Interfaces — Produces:**

```swift
public enum ThaiText { public static func wordBoundaries(in: String) -> Set<String.Index> } // NLTokenizer(.word), ภาษาไทย รวมต้นและท้ายข้อความ
public struct VocabularyEntry: Codable, Sendable, Equatable, Identifiable { public var term: String; public var aliases: [String]; public var id: String { term } }
public struct Vocabulary: Sendable {
  public init(user: [VocabularyEntry], builtIn: [VocabularyEntry], disabledBuiltIn: Set<String>)
  public func apply(to text: String) -> String
}
public enum DevVocabulary { public static func load() throws -> [VocabularyEntry] }
public enum FillerFilter { public static let words: Set<String> /* เอ่อ อืม เอิ่ม */; public static func apply(to text: String) -> String }
```

**กติกาการแทนที่:** ไล่จากซ้ายไปขวา เลือก alias ที่ยาวที่สุด ถ้ายาวเท่ากันให้ของ user ชนะ และ alias ของ user ทับ built-in ที่ซ้ำกัน ไม่สนตัวพิมพ์เล็กใหญ่ ข้อความที่แทนแล้วไม่ถูกแทนซ้ำ alias ที่มีอักษรไทยใช้ได้เมื่อ (ก) ตัวก่อนหน้าไม่ใช่ `เแโใไ` (ข) ตัวถัดไปไม่ใช่สระตามหรือวรรณยุกต์ (U+0E30–0E3A, U+0E45, U+0E47–0E4E) และ (ค) ถ้า alias สั้นกว่า 5 Unicode scalars ขอบทั้งสองด้านต้องเป็น word boundary alias ที่เป็นละตินล้วนต้องไม่ติดกับตัวอักษรหรือตัวเลขละติน เติมช่องว่างหนึ่งช่องระหว่างไทยกับละตินเฉพาะตรงที่แทน และไม่เกิดช่องว่างซ้อน

**ชุด dev เริ่มต้น:** 60–100 คำทั่วไปของงาน dev ครอบ git, test/build/deploy, web/API, database, ภาษาและ framework รูปทับศัพท์มาจากการสะกดไทยที่ใช้กันจริง ห้ามใส่คำที่มีความหมายไทยอื่น (เช่น ล็อก, พุธ, ฟุต, บาส, สวิตช์) และห้ามใส่คำที่โมเดลฟังผิดเป็นคำอื่น (เช่น `skype` → Stripe)

- [ ] **Step 1: เขียน test**

```swift
let v = Vocabulary(user: [], builtIn: [
  .init(term: "commit", aliases: ["คอมมิต", "คอมมิท"]), .init(term: "test", aliases: ["เทส", "เทสต์"]),
  .init(term: "webhook", aliases: ["เว็บ hook", "เว็บฮุก"]), .init(term: "TypeScript", aliases: ["typescript", "type script"])], disabledBuiltIn: [])
@Test func replacesInsideUnspacedThai() { #expect(v.apply(to: "ผ่านแล้วค่อยคอมมิตแต่ยังไม่ต้อง") == "ผ่านแล้วค่อย commit แต่ยังไม่ต้อง") }
@Test func longestAliasWins() { #expect(v.apply(to: "รันเทสต์ให้หมด") == "รัน test ให้หมด") }
@Test func mixedScriptAlias() { #expect(v.apply(to: "เพิ่มเว็บ hook endpoint") == "เพิ่ม webhook endpoint") }
@Test func caseInsensitiveLatin() { #expect(v.apply(to: "ใน Type Script นะ") == "ใน TypeScript นะ") }
@Test func latinNeedsWordEdge() // alias "test" → term "TEST": "latest" คงเดิม
@Test func rejectsWhenVowelFollows() // alias "ลีก" → "leak": "ลีกา" คงเดิม
@Test func shortAliasNeedsBoundary() // alias "กา" → "GA": "การทำงาน" คงเดิม
@Test func userOverridesBuiltIn() // user commit ← "คอมมิต" term "Commit" → ได้ "Commit"
@Test func disabledBuiltInIsSkipped()
@Test func emptyAndPlainTextUnchanged()
@Test func bundledListIsValid() // load ได้ 60...100 รายการ term ไม่ซ้ำ alias ไม่ซ้ำข้ามรายการ ไม่มีคำต้องห้าม 5 คำข้างต้นกับ "skype"
// Filler
@Test func removesLeadingFiller() { #expect(FillerFilter.apply(to: "เอิ่มคือช่วยสร้าง") == "คือช่วยสร้าง") }
@Test func removesSpacedFiller() { #expect(FillerFilter.apply(to: "ช่วย เอ่อ สร้าง branch") == "ช่วย สร้าง branch") }
@Test func keepsFillerInsideWord() // "เออ" และ "อืมมม" คงเดิม
```

- [ ] **Step 2:** `swift test --filter "VocabularyTests|FillerFilterTests"` → FAIL
- [ ] **Step 3:** เขียนตาม signature และกติกา `FillerFilter` ลบ token ของ NLTokenizer ที่ตรงกับ `words` ทั้งคำ แล้วยุบช่องว่างซ้อนและ trim
- [ ] **Step 4:** รันคำสั่งเดิม → PASS
- [ ] **Step 5: Commit** `feat: add vocabulary and filler filtering`

### Task 3: จำคำที่แก้ และการตั้งค่า

**Files:** Create `Sources/ZabuCore/{CorrectionFinder,UserSettings,Hotkey}.swift` · Test `Tests/ZabuCoreTests/{CorrectionFinderTests,UserSettingsTests}.swift`

**Interfaces — Consumes:** `VocabularyEntry`, `ThaiText` · **Produces:**

```swift
public struct Correction: Sendable, Equatable { public var heard: String; public var wanted: String }
public enum CorrectionFinder { public static func find(original: String, edited: String) -> [Correction] }
public enum Hotkey: Codable, Sendable, Equatable { case micKey, fn, combo(keyCode: UInt32, carbonModifiers: UInt32) }
public enum EngineMode: String, Codable, Sendable, CaseIterable { case accurate, fast }
public struct UserSettings: Codable, Sendable, Equatable {
  public var hotkey: Hotkey = .micKey; public var micKeyConsent = false; public var mode: EngineMode = .accurate
  public var removeFillers = true; public var useDevVocabulary = true
  public var disabledBuiltIn: Set<String> = []; public var vocabulary: [VocabularyEntry] = []
  public mutating func learn(_ c: Correction)   // เพิ่ม alias ให้ term เดิม (ไม่สนตัวพิมพ์) หรือสร้างใหม่ ไม่ซ้ำ
}
public final class SettingsStore: Sendable { public init(url: URL); public func load() -> UserSettings; public func save(_: UserSettings) throws }
```

`find` แบ่ง token ด้วย NLTokenizer เทียบด้วย LCS แล้วรวมช่วงที่เปลี่ยนติดกันเป็นคู่ ข้ามคู่ที่ฝั่งใดว่าง ต่างแค่ช่องว่าง หรือฝั่งใดยาวเกิน 40 ตัวอักษร

- [ ] **Step 1: เขียน test**

```swift
@Test func findsLatinReplacement() { #expect(CorrectionFinder.find(original: "จาก skype แล้ว", edited: "จาก Stripe แล้ว") == [.init(heard: "skype", wanted: "Stripe")]) }
@Test func mergesAdjacentThaiTokens() { #expect(CorrectionFinder.find(original: "แล้วค่อยคอมมิตแต่", edited: "แล้วค่อย commit แต่") == [.init(heard: "คอมมิต", wanted: "commit")]) }
@Test func ignoresPureInsertionAndDeletion() // → []
@Test func ignoresWhitespaceOnlyChange() // → []
@Test func ignoresFullRewriteOver40Characters() // → []
@Test func learnAddsAliasToExistingTerm(); @Test func learnTwiceDoesNotDuplicate()
@Test func settingsRoundTrip(); @Test func missingFileGivesDefaults()
@Test func corruptFileGivesDefaultsAndKeepsBackup() // ไฟล์เดิมถูกย้ายเป็น settings.corrupt.json
@Test func unknownOrMissingKeysKeepOtherValues() // JSON ที่มีแค่ {"mode":"fast"} → mode fast ที่เหลือ default
```

- [ ] **Step 2:** `swift test --filter "CorrectionFinderTests|UserSettingsTests"` → FAIL
- [ ] **Step 3:** เขียนตาม signature ใช้ `init(from:)` แบบ `decodeIfPresent` และเขียนไฟล์แบบ atomic แอปใช้ไฟล์ `~/Library/Application Support/Zabu/settings.json`
- [ ] **Step 4:** รันคำสั่งเดิม → PASS
- [ ] **Step 5: Commit** `feat: add correction learning and settings`

### Task 4: เตรียมเสียงและ token

**Files:** Create `Sources/ZabuCore/{MelFrontend,AudioSegmenter,SentencePieceDecoder,NpyArray}.swift`, `Sources/ZabuCore/Resources/visai-mel-stats.json` (คัดลอกจาก `docs/superpowers/plans/assets/`) · Test `Tests/ZabuCoreTests/{MelFrontendTests,AudioSegmenterTests,SentencePieceDecoderTests,LocalAssets}.swift`

**Interfaces — Produces:**

```swift
public struct MelFrontend: Sendable { public init() throws; public func features(_ samples: [Float]) -> [Float] /* 3001*80 row-major */
  public static func frameCount(samples: Int) -> Int; public static func encoderLength(samples: Int) -> Int }
public enum AudioSegmenter { public static func hasSpeech(_: [Float]) -> Bool; public static func split(_: [Float]) -> [Range<Int>] }
public struct SentencePieceDecoder: Sendable { public init(modelData: Data) throws; public init(pieces: [(piece: String, type: Int)]); public func decode(_ ids: [Int]) -> String }
public struct NpyArray: Sendable { public init(url: URL) throws; public let shape: [Int]; public func row(_ i: Int) -> [Float] } // float32, C order, mmap
enum LocalAssets { static let root: URL /* <repo>/local จาก #filePath */; static let available: Bool; static func wav(_ stem: String) throws -> [Float] }
```

- `hasSpeech`: มีช่วง 100 ms ใดที่ RMS ≥ 0.005 และเสียงรวมยาว ≥ 0.2 วินาที (เสียงทดสอบจริงมี RMS เฉลี่ยราว 0.045)
- `split`: ไม่เกิน 480000 samples คืนช่วงเดียว ยาวกว่านั้นตัดที่กึ่งกลางของช่วง 100 ms ที่เบาที่สุดระหว่างวินาทีที่ 20–30 ของแต่ละช่วง ต่อเนื่องกันโดยไม่มีเสียงหาย
- `SentencePieceDecoder`: อ่าน protobuf field 1 (repeated) ที่มี field 1 = piece, field 3 = type (1 normal, 2 unknown, 3 control, 6 byte) ข้าม control, byte pieces `<0xNN>` รวมเป็น UTF-8, `▁` เป็นช่องว่าง, ตัดช่องว่างแรกออก id นอกช่วงถูกข้าม

- [ ] **Step 1: เขียน test**

```swift
@Test func lengths() { #expect(MelFrontend.frameCount(samples: 117675) == 736); #expect(MelFrontend.encoderLength(samples: 117675) == 92); #expect(MelFrontend.encoderLength(samples: 480000) == 376) }
@Test func silenceIsConstant() // ทุก frame ของศูนย์ล้วน = (log(5.960464477539063e-08) - mean)/std; bin 0 ≈ -1.3348567 ±1e-4
@Test(.enabled(if: LocalAssets.available)) func matchesReferenceMel() // wav "01" เทียบ local/golden/mel-01.f32 (Float32 LE) max abs diff < 0.01
@Test func silenceAndNoiseHaveNoSpeech() // ศูนย์ 1 s, noise แอมพลิจูด 0.002, เสียงดังแต่ยาว 0.1 s → false; sine 0.1 ยาว 1 s → true
@Test func shortAudioIsOneSegment(); @Test func exactly30sIsOneSegment()
@Test func splitsAtQuietSpot() // 40 s sine มีเงียบ 24.0–24.5 s → จุดตัดอยู่ในช่วงนั้น
@Test func segmentsCoverAllAudio() // 95 s: ช่วงติดกันไม่มีรู แต่ละช่วง ≤ 480000
@Test func decodesPiecesBytesAndControls() // ▁ชื่อ + ▁status + control → "ชื่อ status"; bytes E0 B8 81 → "ก"
@Test(.enabled(if: LocalAssets.available)) func matchesReferenceText() // ทุก entry ใน golden/aed.json: decode(ids) == text
```

- [ ] **Step 2:** `swift test --filter "MelFrontendTests|AudioSegmenterTests|SentencePieceDecoderTests"` → FAIL
- [ ] **Step 3:** เขียนตามสเปกในหัวข้อ "ค่าที่ตรวจจากไฟล์โมเดลจริงแล้ว" ใช้ vDSP FFT 512 จุด ระวัง scaling ของ `vDSP_fft_zrip` (ผลเป็น 2 เท่า) และคำนวณเฉพาะ frame ที่มีเสียง ที่เหลือเติมค่าคงที่ของความเงียบ
- [ ] **Step 4:** รันคำสั่งเดิม → PASS
- [ ] **Step 5: Commit** `feat: add audio front end and token decoding`

### Task 5: ตัวถอดเสียง VISAI และเครื่องมือวัดผล

**Files:** Create `Sources/ZabuSpeech/{TranscriptionEngine,VisaiEngine,VisaiDecoder}.swift`, `Sources/zabu-eval/main.swift` · Test `Tests/ZabuSpeechTests/{VisaiEngineTests,TranscriptAssemblyTests}.swift`

**Interfaces — Consumes:** Task 2, 4 · **Produces:**

```swift
public protocol TranscriptionEngine: Sendable { func prepare() async throws; func transcribe(_ samples: [Float]) async throws -> String } // 16 kHz mono
public actor VisaiEngine: TranscriptionEngine {
  public init(modelDirectory: URL, compiledCache: URL, mode: EngineMode)
  public func setMode(_: EngineMode)
}
enum TranscriptAssembly {
  static func collapseCTC(_ ids: [Int32], length: Int) -> [Int]      // รวมตัวซ้ำที่ติดกัน ตัด 0
  static func choose(aed: [Int], reachedLimit: Bool, ctc: [Int]) -> [Int] // reachedLimit → ctc
  static func join(_ parts: [String]) -> String                       // ข้ามส่วนว่าง คั่นด้วยช่องว่างเดียว
}
```

- โหลดด้วย `MLModel.compileModel(at:)` ครั้งแรก เก็บ `.mlmodelc` ใน `compiledCache` ใช้ `.cpuAndNeuralEngine` `prepare()` รันเสียงเงียบ 1 วินาทีหนึ่งรอบเพื่ออุ่นเครื่อง
- decode แบบ greedy ตาม `aed()` ใน `example.py` ของชุดโมเดล: input `x = emb[token] + pos[p]` โดย `p = slot` เมื่อ `slot < 7` มิฉะนั้น `64 + slot - 7`; mask เริ่มที่ -10000 ช่องที่ใช้แล้วและช่องสุดท้าย (index 256) ของ `self_add` เป็น 0; เขียน `new_k/v` ลง slot ปัจจุบัน; หยุดที่ eot หรือ slot 256 (`reachedLimit`)
- เรียก `Task.checkCancellation()` ทุก token เพื่อให้ Esc หยุดได้ทันที

`zabu-eval <wavdir> [--mode accurate|fast] [--raw] [--sentences FILE] --model DIR` พิมพ์ข้อความ เวลาต่อไฟล์ ค่ากลางของเวลา และเมื่อมี `--sentences` นับศัพท์: ดึง `[A-Za-z]+` จากบรรทัดที่ตรงกัน นับว่าถูกเมื่อพบในผลลัพธ์ที่ลบช่องว่างและแปลงเป็นตัวพิมพ์เล็ก ค่าปริยายใช้พจนานุกรม dev และตัดคำติดปาก `--raw` ปิดทั้งสอง

- [ ] **Step 1: เขียน test**

```swift
@Test func collapse() { #expect(TranscriptAssembly.collapseCTC([0,5,5,0,5,7,7,9], length: 7) == [5,5,7]) }
@Test func limitFallsBackToCTC(); @Test func joinSkipsEmpty() // ["ก","","b"] → "ก b"
@Test(.enabled(if: LocalAssets.available)) func fastMatchesReference() async throws // 10 ไฟล์ == golden/ctc.json text
@Test(.enabled(if: LocalAssets.available)) func accurateMatchesReference() async throws // 10 ไฟล์ == golden/aed.json text
@Test(.enabled(if: LocalAssets.available)) func longAudioKeepsAllSegments() async throws // ต่อ wav 01…05 คั่นเงียบ 1 s (>30 s): มีทั้ง "logic" และ "status"
@Test(.enabled(if: LocalAssets.available)) func cancellationThrows() async throws // cancel ทันที → CancellationError
```

- [ ] **Step 2:** `swift test --filter "VisaiEngineTests|TranscriptAssemblyTests"` → FAIL
- [ ] **Step 3:** เขียนตาม signature ใช้โมเดลจาก `local/models/visai/offline` ใน test และ engine ร่วมกันหนึ่งตัวต่อ suite (`.serialized`) เพราะโหลดครั้งแรกใช้ราว 15 วินาที
- [ ] **Step 4:** รันคำสั่งเดิม → PASS ถ้าต่างจาก reference แค่บาง token ให้หาสาเหตุที่ mel หรือ mask ก่อน ห้ามคลายเกณฑ์
- [ ] **Step 5: วัดผล (รันเดี่ยว)** `swift run -c release zabu-eval local/voice-samples --sentences local/voice-samples/sentences.txt --model local/models/visai/offline` ทั้งแบบมีและไม่มี `--raw`
  Expected: `--raw` ได้ 19/44; ค่ากลาง ≤ 0.5 วินาที; แบบใช้พจนานุกรมตั้งเป้า ≥ 30/44 บันทึกตัวเลขจริงไว้รายงาน ถ้าไม่ถึงให้เพิ่มคำ dev ทั่วไปที่ขาดจริงตามกติกา Task 2 ห้ามเพิ่มเพื่อให้ผ่านชุดนี้
- [ ] **Step 6: Commit** `feat: add on-device Thai transcription engine`

### Task 6: ดาวน์โหลดโมเดล

**Files:** Create `Sources/ZabuSpeech/{ModelManifest,ModelStore}.swift` · Test `Tests/ZabuSpeechTests/ModelStoreTests.swift`

**Interfaces — Produces:**

```swift
public struct ModelFile: Sendable, Equatable { public let path: String; public let size: Int64; public let sha256: String }
public struct ModelManifest: Sendable { public let baseURL: URL; public let files: [ModelFile]; public static let visaiOffline: ModelManifest; public var totalSize: Int64 { get } }
public actor ModelStore {
  public enum Status: Sendable, Equatable { case missing, partial(Int64), ready }
  public init(root: URL, manifest: ModelManifest, session: URLSession = .shared)
  public nonisolated let modelDirectory: URL
  public func status() -> Status
  public func download(progress: @Sendable (Int64) -> Void) async throws  // ข้ามไฟล์ที่ครบ ใช้ HTTP Range ต่อไฟล์ .part ตรวจ SHA-256 ก่อนย้าย
  public func delete() throws
}
public enum ModelStoreError: Error, Equatable { case checksumMismatch(String), notEnoughDisk(needed: Int64), http(Int) }
```

`baseURL` = `https://huggingface.co/tawankri/visai-openspeech-flash-coreml/resolve/ce0ec8bd956d4f569d7dac98aa25d4443b7c1bb3/offline/` เก็บที่ `~/Library/Application Support/Zabu/Models/visai-offline/`

| path | size | sha256 |
|---|---|---|
| `decoder_cross_w8.mlpackage/Data/com.apple.CoreML/model.mlmodel` | 27764 | `a8e26afa71530b3dc2ad45c6164cea602256e2606f864d25f10b46ca77781c8d` |
| `decoder_cross_w8.mlpackage/Data/com.apple.CoreML/weights/weight.bin` | 7118272 | `16d26b78134fde320b920616f35c6d7996be99ffb7783c99ab473c29142d97f3` |
| `decoder_cross_w8.mlpackage/Manifest.json` | 617 | `a21ac451815c3dc3c1e416b7e2be0e86aaea50988f49004fe291af5af24e81c2` |
| `decoder_step_w8.mlpackage/Data/com.apple.CoreML/model.mlmodel` | 125510 | `c69b9f50eb3162c252732bec8f1330650e747522e00c53bd8faaa82be38c19bd` |
| `decoder_step_w8.mlpackage/Data/com.apple.CoreML/weights/weight.bin` | 66719232 | `66e6569a7d7fb7d8ae4669876d05e6e6fe50412e49e1ccb924e003b4549dc08a` |
| `decoder_step_w8.mlpackage/Manifest.json` | 617 | `4874ddbc2f2e71969f291bab62984695cd417031269e75db3e698df1ad333b18` |
| `encoder_w8.mlpackage/Data/com.apple.CoreML/model.mlmodel` | 1171277 | `eca275fe9a538a9b8d30649574fa347747824a73dc10acf8135c299fe2a8c2f5` |
| `encoder_w8.mlpackage/Data/com.apple.CoreML/weights/weight.bin` | 264772556 | `fadc66c3e3644a36149593d8bdea285579056e6421737876ebe5a3c7b6505fbc` |
| `encoder_w8.mlpackage/Manifest.json` | 617 | `18d932c3a42721e1441cf2e0945938d2f973260aba50e1bfbda75b9de6541c55` |
| `emb.npy` | 67240064 | `bbf384eda0407b88ea71f11381a2e2e604a9ccaf4ec105a3df9c7cbc77028696` |
| `pos.npy` | 1769600 | `265e44f1199b50eed5a29761c4f7e9d8c041e59854deb925c1a3b8ff232d4a51` |
| `tokenizer.model` | 437113 | `09932f3fff6cd869cc91de5bfb4f76599bff373e22bc1d26fe334a21dba3775f` |

- [ ] **Step 1: เขียน test** ใช้ `URLProtocol` จำลอง server ไม่แตะ network จริง

```swift
@Test func manifestTotal() { #expect(ModelManifest.visaiOffline.files.count == 12); #expect(ModelManifest.visaiOffline.totalSize == 409_383_239) }
@Test func downloadsAndVerifies() // status .missing → download → .ready และ progress ตัวสุดท้าย == totalSize
@Test func resumesPartialFile() // มี .part 5 bytes → request มี header "Range: bytes=5-" และผลถูกต้อง
@Test func serverIgnoringRangeRestartsFile() // ตอบ 200 แทน 206 → เขียนใหม่ ไม่ต่อท้าย
@Test func checksumMismatchThrowsAndRemovesPart()
@Test func httpErrorThrows() // 503 → .http(503) และ .part คงอยู่
@Test func deleteReturnsToMissing()
```

- [ ] **Step 2:** `swift test --filter ModelStoreTests` → FAIL
- [ ] **Step 3:** เขียนตาม signature ต้องมีพื้นที่ว่างอย่างน้อย 2 เท่าของส่วนที่เหลือ และ `delete()` ลบ `.mlmodelc` ที่ compile ไว้ด้วย
- [ ] **Step 4:** รันคำสั่งเดิม → PASS
- [ ] **Step 5: Commit** `feat: add verified resumable model download`

### Task 7: ปุ่มลัด, remap F5 และไมโครโฟน

**Files:** Create `Sources/ZabuCore/KeyRemap.swift`, `Sources/ZabuSystem/{KeyRemapper,HotkeyCenter,AudioRecorder}.swift` · Test `Tests/ZabuCoreTests/KeyRemapTests.swift`, `Tests/ZabuSystemTests/AudioRecorderTests.swift`

**Interfaces — Consumes:** `Hotkey` · **Produces:**

```swift
public struct KeyMapping: Sendable, Hashable { public var source: UInt64; public var destination: UInt64
  public static let micToF18 = KeyMapping(source: 0xC000000CF, destination: 0x70000006D) }
public enum KeyRemap { public enum Failure: Error, Equatable { case conflict(existing: KeyMapping) }
  public static func adding(_: KeyMapping, to: [KeyMapping]) throws -> [KeyMapping]; public static func removing(_: KeyMapping, from: [KeyMapping]) -> [KeyMapping] }
@MainActor public final class KeyRemapper { public init(); public func apply() throws; public func restore() }
@MainActor public final class HotkeyCenter { public init(); public var onPress: (() -> Void)?; public var onRelease: (() -> Void)?; public var onEscape: (() -> Void)?; public var onFnChord: (() -> Void)?
  public func register(_: Hotkey) throws; public func setEscapeEnabled(_: Bool) }
public enum HotkeyError: Error { case unavailable(OSStatus), accessibilityRequired }
@MainActor public final class AudioRecorder { public init(); public static let maxDuration: TimeInterval = 300; public var onInterrupted: (() -> Void)?
  public func start() throws; public func stop() -> [Float]; public func discard() }
struct SampleBuffer { mutating func append(_: AVAudioPCMBuffer) throws; var samples: [Float] { get } } // แปลงทุก format เป็น 16 kHz mono
```

- `KeyRemapper` ใช้ `IOHIDEventSystemClientCreateSimpleClient` กับ property `UserKeyMapping` (อ่านแล้วใช้ได้บน macOS 27.2) key ของแต่ละรายการคือ `HIDKeyboardModifierMappingSrc` และ `HIDKeyboardModifierMappingDst` อ่านค่าเดิมทุกครั้งก่อนเขียน ใช้ซ้ำได้โดยผลไม่เปลี่ยน เรียก `apply()` ซ้ำเมื่อ `NSWorkspace.didWakeNotification` และเมื่อมี keyboard ใหม่ (`IOHIDManager` matching callback)
- `HotkeyCenter`: `.micKey` ลงทะเบียน `kVK_F18` ด้วย `RegisterEventHotKey` รับทั้ง pressed และ released; `.combo` ใช้วิธีเดียวกัน; `.fn` ใช้ `NSEvent` global และ local monitor ของ `.flagsChanged` ต้องมี Accessibility และถ้ามี keyDown อื่นระหว่างกด Fn ค้างให้เรียก `onFnChord` (แอปถือเป็นการยกเลิก) ถ้า `register` ใหม่ล้มเหลว ปุ่มเดิมต้องยังใช้ได้ Esc ลงทะเบียนเฉพาะช่วงที่เปิดใช้
- `AudioRecorder` ใช้ `AVAudioEngine` สร้างใหม่ทุกครั้งที่เริ่ม `AVAudioEngineConfigurationChange` หรือครบ `maxDuration` เรียก `onInterrupted` หนึ่งครั้ง โดย `stop()` หลังจากนั้นยังคืนเสียงที่อัดได้

- [ ] **Step 1: เขียน test**

```swift
@Test func addKeepsOthers(); @Test func addIsIdempotent()
@Test func addConflictThrows() // มี mic → อื่น → .conflict และไม่เปลี่ยนค่าเดิม
@Test func removeOnlyOurs() // mic → อื่น ของผู้ใช้ต้องไม่ถูกลบ
@Test func converts48kStereoTo16kMono() // 1 s → 16000 ±200 samples, sine 440 Hz ยังมี RMS ±5%
@Test func appendsAcrossFormatChange() // 48k แล้ว 24k ไม่เสียของเดิม
@Test @MainActor func interruptionKeepsAudio() // เรียก handleInterruption() ภายใน 2 ครั้ง → onInterrupted 1 ครั้ง, stop() คืน samples เดิม
```

- [ ] **Step 2:** `swift test --filter "KeyRemapTests|AudioRecorderTests"` → FAIL
- [ ] **Step 3:** เขียนตาม signature test ห้ามเขียน `UserKeyMapping` จริงและห้ามเปิดไมค์จริง
- [ ] **Step 4:** รันคำสั่งเดิม → PASS
- [ ] **Step 5: Commit** `feat: add hotkeys, mic key remap and audio capture`

### Task 8: วางข้อความ

**Files:** Create `Sources/ZabuCore/PasteDecision.swift`, `Sources/ZabuSystem/{TextInserter,Permissions}.swift` · Test `Tests/ZabuCoreTests/PasteDecisionTests.swift`, `Tests/ZabuSystemTests/TextInserterTests.swift`

**Interfaces — Produces:**

```swift
public enum PasteDecision: Sendable, Equatable { case paste, clipboardOnly(Reason)
  public enum Reason: Sendable, Equatable { case noAccessibility, secureField, appChanged }
  public static func decide(trusted: Bool, secureField: Bool, targetPID: pid_t?, frontmostPID: pid_t?) -> PasteDecision }
@MainActor public final class TextInserter {
  public init(pasteboard: NSPasteboard = .general, sendPaste: @escaping () -> Void = TextInserter.postCommandV, restoreDelay: Duration = .milliseconds(500))
  public func insert(_ text: String, targetPID: pid_t?) async -> PasteDecision }
public enum Permissions { public static var accessibility: Bool { get }; public static func requestAccessibility(); public static var microphone: AVAuthorizationStatus { get }; public static func requestMicrophone() async -> Bool }
```

- `targetPID` คือแอปที่อยู่หน้าสุดตอนจบการอัด
- ช่องรหัสผ่านตรวจจาก AX focused element ที่ subrole เป็น `AXSecureTextField` **ห้ามใช้ `IsSecureEventInputEnabled()`** เพราะ terminal ที่เปิด Secure Keyboard Entry จะถูกมองเป็นช่องรหัสผ่านทั้งหมด
- ก่อนวางเก็บทุก item และทุก type ของ clipboard เขียนข้อความพร้อม type `org.nspasteboard.TransientType` ส่ง key code 9 พร้อม `.maskCommand` รอ `restoreDelay` แล้วคืนค่าเฉพาะเมื่อ `changeCount` ยังเป็นของเรา
- กรณี `clipboardOnly` เขียนข้อความลง clipboard แบบปกติและไม่คืนค่าเดิม
- ตัดช่องว่างและขึ้นบรรทัดใหม่ที่หัวท้าย ข้อความว่างไม่ทำอะไร

- [ ] **Step 1: เขียน test** ใช้ `NSPasteboard.withUniqueName()` และ `sendPaste` ปลอม

```swift
@Test func decisions() // ปกติ → .paste; ไม่ trusted → .noAccessibility; secure → .secureField; PID ต่างกัน → .appChanged; targetPID nil → .appChanged
@Test @MainActor func restoresAllTypes() async // item ที่มี .png และ .string กับ item ที่สอง .fileURL กลับมาครบ
@Test @MainActor func doesNotOverwriteUserCopy() async // sendPaste เขียน "ใหม่" ทับ → หลังจบยังเป็น "ใหม่"
@Test @MainActor func trimsTrailingNewline() async // "ทดสอบ\n" → ตอน sendPaste ถูกเรียก clipboard == "ทดสอบ"
@Test @MainActor func emptyTextDoesNothing() async // sendPaste ไม่ถูกเรียก clipboard เดิมอยู่ครบ
```

แยกส่วนที่อ่าน AX กับแอปหน้าสุดเป็น closure ที่ฉีดได้ภายใน module เพื่อให้ test กำหนดผลเป็น `.paste`

- [ ] **Step 2:** `swift test --filter "PasteDecisionTests|TextInserterTests"` → FAIL
- [ ] **Step 3:** เขียนตาม signature
- [ ] **Step 4:** รันคำสั่งเดิม → PASS
- [ ] **Step 5: Commit** `feat: add safe text insertion`

### Task 9: ประกอบเป็นแอป

**Files:** Create `Sources/Zabu/{ZabuApp,DictationController,MenuContent,SettingsView,OnboardingView,CorrectionView}.swift`, `Support/Info.plist`, `scripts/build-app.sh`, `README.md` · Modify `Package.swift` · Test `Tests/ZabuSystemTests/DictationControllerTests.swift`

ให้ `DictationController` อยู่ใน `ZabuSystem` เพื่อให้ test ได้ และเพิ่ม dependency `ZabuSpeech` ให้ target นี้

**Interfaces — Consumes:** ทุก task ก่อนหน้า · **Produces:**

```swift
@MainActor @Observable public final class DictationController {
  public enum Status: Equatable { case needsSetup, loadingModel, ready, listening, transcribing, notice(String) }
  public private(set) var status: Status; public private(set) var lastTranscript: String?
  public init(engine: any TranscriptionEngine, recorder: any Recording, inserter: any TextInserting, settings: @escaping () -> UserSettings, frontmostPID: @escaping () -> pid_t?, now: @escaping () -> TimeInterval)
  public func load() async; public func press(); public func release(); public func cancel(); public func interrupted()
}
public protocol Recording: AnyObject { func start() throws; func stop() -> [Float]; func discard() }          // @MainActor, AudioRecorder ทำตาม
public protocol TextInserting: AnyObject { func insert(_ text: String, targetPID: pid_t?) async -> PasteDecision } // @MainActor, TextInserter ทำตาม
```

**ลำดับ:** หยุดอัด → `hasSpeech` → engine → `FillerFilter` (ถ้าเปิด) → `Vocabulary` → insert ข้อความแจ้ง: "ไม่ได้ยินเสียงพูด", "กำลังถอดเสียงอยู่", "กำลังโหลดโมเดล", "คัดลอกข้อความไว้แล้ว กด ⌘V เพื่อวาง" (ทุกกรณี `clipboardOnly`) พร้อมเสียง beep แล้วกลับเป็น `ready` ใน 3 วินาที

**แอป:**
- `MenuBarExtra` ไอคอน SF Symbols: `hourglass` (โหลด), `mic` (พร้อม), `mic.fill` (ฟัง), `waveform` (ถอดเสียง), `exclamationmark.triangle` (มีปัญหา) เมนู: สถานะ, ข้อความล่าสุด, คัดลอกอีกครั้ง, แก้ข้อความล่าสุด…, ตั้งค่า…, ออก
- Settings: ปุ่มลัด (ไมค์ F5 / Fn / กำหนดเอง), โหมดโมเดล "ละเอียด (แนะนำ)" กับ "เร็ว", ดาวน์โหลดและลบโมเดล, พจนานุกรมผู้ใช้, เปิดปิดชุด dev ทั้งชุดและรายคำ, ตัดคำติดปาก, เครดิตและ license
- เริ่มครั้งแรก: Microphone → Accessibility → ดาวน์โหลดโมเดล 410 MB → ยินยอมใช้ปุ่มไมค์ ("ระหว่างเปิด Zabu ปุ่มนี้จะไม่เปิด Dictation และ Siri") ห้ามเรียก `KeyRemapper.apply()` ก่อน `micKeyConsent == true` ถ้าไม่ยินยอมให้เลือกปุ่มอื่น
- `CorrectionView`: แก้ข้อความ → แสดงคู่จาก `CorrectionFinder` พร้อม checkbox → บันทึกด้วย `learn`
- เรียก `KeyRemapper.restore()` ใน `applicationWillTerminate`, เมื่อเปลี่ยนปุ่ม และเมื่อได้รับ SIGTERM/SIGINT (`DispatchSource`) การเปิดครั้งต่อไปถือว่ารายการที่ตรงกับ `micToF18` เป็นของเรา
- `Info.plist`: bundle id `dev.zabu.Zabu`, `LSUIElement` true, `LSMinimumSystemVersion` 15.0, `NSMicrophoneUsageDescription` "Zabu ใช้ไมโครโฟนเพื่อแปลงเสียงพูดเป็นข้อความบนเครื่องนี้"
- `build-app.sh`: `swift build -c release --arch arm64` สร้าง `build/Zabu.app` พร้อม resource bundle ของ SwiftPM แล้ว codesign ด้วย `$ZABU_SIGN_IDENTITY` ถ้าไม่ได้ตั้งใช้ ad-hoc และเตือนว่าสิทธิ์ Accessibility อาจต้องให้ใหม่ทุกครั้งที่ build
- README: ทำอะไรได้, วิธี build, สิทธิ์ที่ใช้และเหตุผล, ความเป็นส่วนตัว, ข้อจำกัด, วิธีคืนปุ่ม F5 หลัง crash (`hidutil property --set '{"UserKeyMapping":[]}'` ซึ่งล้าง remap อื่นด้วย หรือ restart), เครดิตโมเดล

- [ ] **Step 1: เขียน test** ใช้ engine, recorder และ inserter ปลอม

```swift
@Test @MainActor func fullFlow() async // engine คืน "เอ่อ ช่วยคอมมิต" → inserter ได้ "ช่วย commit", lastTranscript ตรงกัน, status .ready
@Test @MainActor func silenceNeverReachesEngine() async // samples ศูนย์ → engine ไม่ถูกเรียก ไม่วาง status .notice("ไม่ได้ยินเสียงพูด")
@Test @MainActor func targetIsCapturedAtStop() async // PID เปลี่ยนระหว่างถอดเสียง → inserter ได้ PID ตอนหยุด
@Test @MainActor func cancelDuringTranscriptionDoesNotInsert() async
@Test @MainActor func cancelledResultCannotLeakIntoNextRun() async // ยกเลิก เริ่มใหม่ แล้วผลเก่ามาช้า → วางเฉพาะผลใหม่
@Test @MainActor func interruptionTranscribesPartialAudio() async
@Test @MainActor func engineErrorReturnsToReady() async; @Test @MainActor func recorderStartFailureReturnsToIdle() async
@Test @MainActor func clipboardOnlyShowsNotice() async
```

- [ ] **Step 2:** `swift test --filter DictationControllerTests` → FAIL
- [ ] **Step 3:** เขียน controller ใช้หมายเลขรอบ (generation) กันผลเก่า แล้ว PASS
- [ ] **Step 4:** เขียนแอป, script, plist และ README
- [ ] **Step 5:** `swift test` → PASS ทั้งหมด และ `scripts/build-app.sh` → ได้ `build/Zabu.app` ที่ `codesign --verify --deep build/Zabu.app` ไม่มี error
- [ ] **Step 6: Commit** `feat: add menu bar app`

### Task 10: ตรวจรับกับเครื่องจริง

**Files:** Create `docs/acceptance/2026-12-core.md` (ผลจริงแต่ละข้อ ไม่ใส่ข้อความที่พูด) · Modify ตามที่พบปัญหา

ต้องให้เจ้าของโปรเจกต์กดปุ่ม พูด และให้สิทธิ์เอง ผู้ทำเตรียมแอปและคำสั่งให้พร้อม แล้วบันทึกผลตามจริง

- [ ] **Step 1:** ก่อนเปิดแอป `hidutil property --get UserKeyMapping` เก็บค่าเดิมไว้เทียบ
- [ ] **Step 2:** F5 แบบค้าง แบบแตะ และ Esc ใน cmux ข้อความลงที่ cursor และไม่ถูกส่งเอง
- [ ] **Step 3:** วางใน Terminal, VS Code, เบราว์เซอร์ และ Notes โดย clipboard เดิม (ลองทั้งข้อความและรูป) กลับมา
- [ ] **Step 4:** เปิด Terminal → Secure Keyboard Entry แล้วลองซ้ำ บันทึกว่า F5, Fn และการวางใช้ได้หรือไม่ ถ้าไม่ได้ให้เขียนใน README
- [ ] **Step 5:** จับเวลาจากปล่อยปุ่มถึงข้อความขึ้น 10 ครั้ง ประโยคไม่เกิน 10 วินาที → ทุกครั้ง ≤ 0.7 วินาที ใช้ `os_signpost` วัดโดยไม่ log เนื้อหา
- [ ] **Step 6:** ปิด Wi-Fi แล้วเปิดแอปใหม่และใช้งานครบ
- [ ] **Step 7:** ปิดแอป → F5 เปิด Dictation ได้ และ `UserKeyMapping` เท่ากับ Step 1 ทำซ้ำหลัง `kill -9` เฉพาะ PID ของ Zabu แล้วเปิดและปิดใหม่
- [ ] **Step 8:** พูดเกิน 30 วินาที ข้อความครบ และถอดหูฟัง Bluetooth ระหว่างอัด (ถ้ามี) แอปไม่ค้าง
- [ ] **Step 9: Commit** `docs: record core acceptance results`

## นอกแผนนี้

**Word boost:** ไฟล์ Core ML ชุดที่ตรึงไว้เลือก token ให้เสร็จภายในกราฟ (`ctc_ids`, `next_ids`) ไม่ส่งคะแนนออกมา จึงบอกใบ้คำให้โมเดลไม่ได้โดยไม่แปลงโมเดลใหม่ design กำหนดให้ core เสร็จได้โดยไม่มีส่วนนี้ ควรเป็นงานถัดไปหากผลใช้งานจริงยังพลาดคำเฉพาะบ่อย
