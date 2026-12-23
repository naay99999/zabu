# Zabu

**ยิ่งใช้ ยิ่งรู้ใจ**

พูดไทยปนอังกฤษ แล้วได้ข้อความที่ cursor ในทุกแอปบน Mac ถอดเสียงบนเครื่องทั้งหมด ฟรี และ open source

> สถานะ: รุ่นทดลอง ต้อง build เอง ยังไม่มีไฟล์ติดตั้ง

## ใช้งาน

- **กดปุ่มไมค์ (F5) ค้าง** แล้วพูด ปล่อยแล้วข้อความลงที่ cursor
- **แตะหนึ่งครั้ง** เพื่อพูดยาวโดยไม่ต้องกดค้าง (สูงสุด 5 นาที) แตะอีกครั้งเพื่อจบ
- **Esc** เพื่อยกเลิก
- ข้อความขึ้นบนแถบเล็กระหว่างพูด เป็นฉบับร่าง ข้อความที่วางจริงแม่นกว่า เลือกตำแหน่งแถบได้ในหน้าตั้งค่า
- เปลี่ยนเป็น Fn หรือปุ่มอื่นได้ในหน้าตั้งค่า

Zabu แก้คำทับศัพท์สาย dev ให้ (คอมมิต → commit) ตัดคำติดปาก และจำคำที่คุณแก้จากเมนู **แก้ข้อความล่าสุด** ไม่กด Enter ให้ คุณจึงได้อ่านก่อนส่งเสมอ

## ติดตั้ง

ต้องใช้ Mac ชิป Apple, macOS 15 ขึ้นไป, Xcode ที่มี Swift 6 และพื้นที่ว่างราว 1 GB

```bash
scripts/build-app.sh
cp -R build/Zabu.app /Applications/
open /Applications/Zabu.app
```

ตั้ง `ZABU_SIGN_IDENTITY` เป็นชื่อ certificate ของคุณก่อน build เพื่อไม่ต้องให้สิทธิ์ใหม่ทุกครั้ง (ดูชื่อได้จาก `security find-identity -v -p codesigning`)

## สิทธิ์และความเป็นส่วนตัว

| สิทธิ์ | ใช้ทำอะไร |
|---|---|
| Microphone | ฟังเสียงเฉพาะตอนที่คุณกดปุ่ม |
| Accessibility | วางข้อความลงในแอปที่ใช้อยู่ ตรวจว่าไม่ใช่ช่องรหัสผ่าน และรับปุ่ม Fn ถ้าคุณเลือก |

- เสียงไม่ถูกบันทึกลงดิสก์ ข้อความล่าสุดอยู่ในหน่วยความจำเท่านั้น
- ใช้อินเทอร์เน็ตเฉพาะตอนดาวน์โหลดโมเดลจาก Hugging Face ไม่มี telemetry
- ข้อความผ่าน clipboard ชั่วครู่เพื่อวาง แล้วคืนของเดิมให้

## ปุ่มไมค์ (F5)

ระหว่างเปิด Zabu ปุ่มไมค์ถูกเปลี่ยนเป็น F18 จึงไม่เปิด Dictation และ Siri เมื่อปิดแอปปุ่มจะกลับเป็นเหมือนเดิม ถ้าแอปปิดผิดปกติ ให้เปิดแล้วปิด Zabu อีกครั้งหรือ restart เครื่อง หรือสั่ง `hidutil property --set '{"UserKeyMapping":[]}'` ซึ่งจะล้างการเปลี่ยนปุ่มของแอปอื่นด้วย

## ข้อจำกัด

- โมเดลยังฟังชื่อเฉพาะบางคำผิด เช่น Stripe แก้ครั้งเดียวแล้ว Zabu จะจำ
- ยังไม่มีการปรับโทนหรือแปลภาษา

## พัฒนา

```bash
swift test --build-system native
swift run --build-system native -c release zabu-eval <โฟลเดอร์ wav 16 kHz mono> --model <โฟลเดอร์โมเดล>
```

test ที่ใช้โมเดลและเสียงจริงจะข้ามเองถ้าไม่มีโฟลเดอร์ `local/`

## สัญญาอนุญาต

โค้ดใช้ [MIT](LICENSE) โมเดลที่แอปดาวน์โหลดคือ [VISAI OpenSpeech](https://huggingface.co/VISAI-AI/visai-openspeech-offline-flash-preview) โดย VISAI AI [แปลงเป็น Core ML](https://huggingface.co/tawankri/visai-openspeech-flash-coreml) โดย tawankri ใช้ [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) เช่นเดียวกับไฟล์ `visai-mel-stats.json` ที่ดึงค่าจากโมเดลนั้น

โมเดลเรียบเรียงข้อความคือ [Typhoon 2.5 4B](https://huggingface.co/tawankri/typhoon2.5-qwen3-4b-mlx-4Bit) โดย SCB 10X แปลงเป็น MLX โดย tawankri ใช้ Apache 2.0 รันด้วย [MLX](https://github.com/ml-explore/mlx) และ [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) (MIT) กับ [swift-transformers](https://github.com/huggingface/swift-transformers) (Apache 2.0)
