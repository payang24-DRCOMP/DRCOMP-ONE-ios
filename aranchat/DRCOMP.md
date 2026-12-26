# DRCOMP ONE iOS — ทำต่อบน MacBook

ฐานโค้ด: AranChat iOS (`payang24-DRCOMP/ARANCHAT` โฟลเดอร์ `element-x-ios`, commit `ed1a9632`) = Element X iOS + ฟีเจอร์ AranChat
(การ์ดแจ้งเตือน · เมนู/ปุ่มตอบด่วนของบอท · สติกเกอร์ · โน้ต/อัลบั้ม · เพื่อน/ลิงก์ชวน/QR · keyvault · ถอดเสียง)
แล้วเปลี่ยนแบรนด์เป็น DRCOMP ONE ด้วย `aranchat/apply-drcomp.py` (22 พ.ย. 2026)

> ⚠️ **ยังไม่เคย build** — เตรียมบนเครื่อง DGX (Linux ไม่มี Xcode) · ต้องเปิดบน Mac แล้วแก้ error ที่เหลือ

## ค่าแบรนด์ (ตรงกับ Android `element-x-android/aranchat/brand.env` และเว็บ)

| | ค่า |
|---|---|
| ชื่อแอป | DRCOMP ONE |
| bundle id / app group | `th.co.drcomp.chat` / `group.th.co.drcomp.chat` (ทดสอบด้วย Apple ID ฟรี: `th.co.drcomp.chat.dev`) |
| เซิร์ฟเวอร์ (ล็อกไว้) | `drcomp.co.th` → `https://app.drcomp.co.th` |
| บอท | `@drcomp-ai:drcomp.co.th` ("DRCOMP AI") |
| API ร้าน | `https://app.drcomp.co.th/api/notify/*` · keyvault `/api/keyvault` · พูดสั่งงาน `wss://…/api/voice/stream` · ถอดไฟล์เสียง `/api/notify/asr` |
| push | Sygnal ของร้าน `https://app.drcomp.co.th/_matrix/push/v1/notify` · app id `th.co.drcomp.chat.ios.prod` (debug: `.ios.dev`) |
| สี | `#1447E6` (มืด `#5B8CFF`) · ไอคอน = โลโก้ DR. ดำบนพื้นขาว (ชุดเดียวกับ Android) |
| แผนที่ | ปิด (ร้านไม่มี server แผนที่ → เมนูแชร์ตำแหน่งถูกซ่อน) |

## ขั้นตอนบน Mac (ครั้งแรก)

```bash
git clone https://github.com/payang24-DRCOMP/DRCOMP-ONE-ios.git && cd DRCOMP-ONE-ios
brew install xcodegen swiftgen
# Xcode 26.2 ขึ้นไป · ล็อกอิน Apple ID ใน Xcode > Settings > Accounts
TEAM=<Team ID> ./aranchat/build-device.sh        # ลง iPhone ที่ต่อสายด้วย Apple ID ฟรี (ไม่มี push, หมดอายุ 7 วัน)
```
ปล่อยจริง (TestFlight/App Store) ต้องมีบัญชี Apple Developer ของร้าน:
1. `app.yml` → `DEVELOPMENT_TEAM: <Team ID>` แล้ว `xcodegen`
2. สร้าง App ID `th.co.drcomp.chat` (+ NSE `th.co.drcomp.chat.nse`, ShareExtension) และ App Group `group.th.co.drcomp.chat`
3. **push**: สร้างกุญแจ APNs (.p8) → เพิ่มใน `drcomp-chat/sygnal/sygnal.yaml`
   ```yaml
   th.co.drcomp.chat.ios.prod:
     type: apns
     keyfile: /secrets/apns-AuthKey.p8      # วางไฟล์ใน data/sygnal/ (ความลับ — backup.sh สำรองให้)
     key_id: <Key ID>
     team_id: <Team ID>
     topic: th.co.drcomp.chat
   ```
   แล้ว `docker compose restart sygnal` (ตัว `.ios.dev` ใช้ `platform: sandbox`)
4. ลิงก์ชวน `https://app.drcomp.co.th/i/<รหัส>` เปิดแอปตรง (Universal Link): แก้ `web/app/apple-app-site-association` ใส่ `<TeamID>.th.co.drcomp.chat`
   - ฝั่งแอปตั้ง `applinks:app.drcomp.co.th` แล้ว (24 ธ.ค. 2026) · ฝั่งเซิร์ฟเวอร์ต้องเสิร์ฟไฟล์ที่ `/.well-known/apple-app-site-association` เป็น JSON ด้วย (ตอนนี้ตอบหน้าเว็บ HTML)
   - ยังไม่มีโค้ดรับลิงก์ `/i/<รหัส>` ใน `AppRoutes.swift` → ต้องเพิ่มก่อน ไม่งั้นลิงก์เปิดแอปแต่ไม่พาไปหน้าชวน
   - ข้อความขอสิทธิ์: แก้ทั้ง `target.yml` และ `Localizations/{th,en}.lproj/InfoPlist.strings` (ไฟล์ภาษาทับค่าใน Info.plist) · รัน `i18n-th.py` แล้วไฟล์ th จะกลับเป็นอังกฤษ ต้อง `git checkout` คืน

## ฟีเจอร์ DRCOMP ที่เพิ่มในชุดนี้

| | ไฟล์ |
|---|---|
| 🎙️ **พูดสั่งงาน** — ปุ่มเหนือช่องพิมพ์ ถอดเสียงไทยสดระหว่างพูด (OpenThai2.0-ASR-Streaming บน DGX) → ใส่ช่องพิมพ์ / ส่งเลย | `ElementX/Sources/Services/AranChat/AranVoiceDictate.swift` + hook ใน `ComposerToolbar.swift` (`AranVoiceDictateBar`) |
| 🎧 **คุยสด** — ไอคอน ✨ ข้างปุ่มไมค์ในช่องแชท เปิดหน้าคุยกับ DRCOMP AI ด้วยเสียง (AI ตอบเป็นเสียง F5-TTS-THAI บน DGX · พูดแทรกได้) | `ElementX/Sources/Services/AranChat/AranVoiceLive.swift` (`AranVoiceLiveButton` ใน `ComposerToolbar.swift` ข้าง `voiceMessageRecordingButton`) · ตอนนี้แสดงทุกห้อง — ถ้าอยากให้แสดงเฉพาะห้องที่มีบอท ต้องส่งข้อมูลห้องเข้า ComposerToolbar |
| **เมนูลัดหน้าแรก** — ลงชื่องาน · ถาม AI (พิมพ์ถามได้) · รวม DRCOMP (โปรไฟล์+QR ลงเวลา/ลา/คอนเทนต์/เบิก/OT) · งานช่าง (อ่านฉลาก/ค้นหาอุปกรณ์ใน Wi-Fi/ใบงานซ่อม) | `ElementX/Sources/Services/AranChat/AranShortcuts.swift` (หน้าจอ) · `AranFieldTools.swift` (API) · hook ใน `HomeScreenContent.swift` และ `AranBotBar` · server `drcomp-chat/bot/field.mjs` · เข้าเว็บอัตโนมัติต้องมี `POST /api/notify/field/weblogin` (ไม่มี = เปิดหน้าเว็บให้ล็อกอินเอง) |
| ถอดไฟล์เสียงเป็นข้อความ (ปุ่มใต้ข้อความเสียง) | ของเดิม `AranTranscribeView.swift` → server: `drcomp-chat/bot/voice.mjs handleAsr` (มีแล้ว 22 พ.ย.) |

โปรโตคอลพูดสั่งงาน (ชุดเดียวกับเว็บ/Windows/Android): ดูหัวไฟล์ `drcomp-chat/bot/voice.mjs`
ทดสอบ server ได้ก่อนเปิด Xcode: เว็บ https://app.drcomp.co.th → ปุ่มไอคอน "ถอดเสียง" ข้างไมค์ในช่องพิมพ์

### จุดที่น่าจะต้องแก้ตอน build ครั้งแรก
- `AranVoiceDictate.swift`: ชื่อ field ของ `OpenIdToken` จาก MatrixRustSDK (`accessToken`/`tokenType`/`matrixServerName`/`expiresIn` — ไฟล์อื่นใช้ 2 ตัวแรกอยู่แล้ว)
  · `AVAudioApplication.requestRecordPermission()` ต้อง iOS 17+ · font token (`.compound.bodyMDSemibold` ฯลฯ) ถ้าชื่อไม่ตรงให้เปลี่ยนตาม Compound
- `NSMicrophoneUsageDescription` มีแล้ว (ใช้ร่วมกับข้อความเสียง)

## หน้าระหว่างคุยสาย (Element Call) ภาษาไทย
Element X iOS ฝัง Element Call ผ่าน Swift Package — ถ้าไฟล์ web ของ Element Call อยู่ในแพ็กเกจ (มี `index.html` + `assets/en-app-*.json`)
ใช้สคริปต์เดียวกับเว็บ/Android ใส่ภาษาไทย:
```bash
python3 -I <drcomp-chat>/scripts/element-call-thai.py <โฟลเดอร์ element-call ในแพ็กเกจ> <drcomp-chat>/i18n/element-call-th.tsv
```
(ถ้า iOS เปิด Element Call จาก URL แทน ให้ชี้ไป `https://app.drcomp.co.th/widgets/element-call/` ซึ่งเป็นภาษาไทยแล้ว)

## ดึงของใหม่จาก AranChat
```bash
# คัดลอก element-x-ios รุ่นใหม่จาก ARANCHAT ทับ (ยกเว้น .git) แล้ว
python3 aranchat/apply-drcomp.py      # เปลี่ยนแบรนด์ซ้ำ (รันซ้ำได้) — ตรวจ git diff ก่อน commit
SHARP_PATH=<…/node_modules/sharp> node aranchat/make-brand.mjs <element-x-android/aranchat/icon.png>   # ไอคอน/โลโก้
```
ไฟล์ DRCOMP เพิ่มเอง (ต้องเก็บไว้เมื่อคัดลอกทับ): `aranchat/DRCOMP.md`, `aranchat/apply-drcomp.py`, `AranVoiceDictate.swift`, `AranVoiceLive.swift`, `AranFieldTools.swift`, hook ใน `ComposerToolbar.swift`
