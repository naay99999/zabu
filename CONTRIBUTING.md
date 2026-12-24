# Contributing

[ไทย](#ไทย) · [English](#english)

## ไทย

ทุกคนที่ร่วมโครงการต้องทำตาม [Code of Conduct](CODE_OF_CONDUCT.md)

### พัฒนา

```bash
swift test --build-system native
swift run --build-system native -c release zabu-eval <โฟลเดอร์ wav 16 kHz mono> --model <โฟลเดอร์โมเดล>
```

test ที่ใช้โมเดลและเสียงจริงจะข้ามเองถ้าไม่มีโฟลเดอร์ `local/`

### ร่วมพัฒนา

ยินดีรับทั้งการแจ้งปัญหา คำศัพท์ และโค้ด

- **แจ้งปัญหาหรือเสนอไอเดีย:** เปิด [issue](https://github.com/naay99999/zabu/issues) บอกรุ่นของ Zabu, รุ่นของ macOS, รุ่นของ Mac, แอปที่กำลังพิมพ์อยู่ และขั้นตอนที่ทำให้เกิด issue เป็นสาธารณะ อย่าใส่ข้อความหรือเสียงที่เป็นความลับ
- **เพิ่มคำศัพท์ dev:** แก้ [`dev-vocabulary.json`](Sources/ZabuCore/Resources/dev-vocabulary.json) โดยใส่คำที่ถูกใน `term` และคำที่ Zabu ฟังได้ใน `aliases` เลี่ยงคำที่ตรงกับคำไทยทั่วไป
- **แก้โค้ด:** ถ้าเป็นเรื่องใหญ่ เปิด issue คุยกันก่อน

ขั้นตอนส่งโค้ด

1. Fork แล้วแตก branch จาก `main`
2. แก้โค้ด พร้อมเพิ่ม test ของสิ่งที่เปลี่ยน
3. รัน `swift test --build-system native` ให้ผ่าน
4. ตั้งชื่อ commit ตาม [Conventional Commits](https://www.conventionalcommits.org/) เป็นภาษาอังกฤษ เช่น `fix: keep a dragged bar position`
5. เปิด pull request บอกว่าเปลี่ยนอะไร เพราะอะไร และทดสอบอย่างไร

สิ่งที่ต้องรักษาไว้

- เสียงและข้อความไม่ออกจากเครื่อง และไม่มี telemetry
- ข้อความในหน้าจอมีสองภาษาเสมอ: `L("ไทย", "English")`
- ถ้าแก้ prompt ของปุ่ม AI ให้วัดด้วย[ชุดทดสอบ](Tests/RewriteCases/README.md)แล้วแนบผล
- ถ้าเปลี่ยน package ให้รัน `scripts/third-party-licenses.sh`
- แก้ `README.md` และ `README.en.md` ให้ตรงกัน

โค้ดที่ส่งเข้ามาจะเผยแพร่ภายใต้ [MIT](LICENSE) เหมือนส่วนอื่นของโครงการ

## English

Everyone who takes part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

### Development

```bash
swift test --build-system native
swift run --build-system native -c release zabu-eval <folder of 16 kHz mono wav files> --model <model folder>
```

Tests that need the real models and recordings skip themselves without a `local/` folder.

### Contributing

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
