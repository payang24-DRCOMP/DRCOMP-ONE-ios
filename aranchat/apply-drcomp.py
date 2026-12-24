#!/usr/bin/env python3
"""เปลี่ยนแบรนด์ AranChat iOS → DRCOMP ONE (รันจากโฟลเดอร์ element-x-ios · รันซ้ำได้)

ค่าทั้งหมดตรงกับ Android (element-x-android/aranchat/brand.env) และเว็บ:
  แอป DRCOMP ONE · bundle th.co.drcomp.chat · เซิร์ฟเวอร์ drcomp.co.th / https://app.drcomp.co.th
  บอท @drcomp-ai · สี #1447e6 · API ร้าน https://app.<server>/api/…
คีย์โปรโตคอล com.arankub.* (การ์ด/ปุ่มตอบด่วน/สติกเกอร์/โน้ต) ห้ามเปลี่ยน — เว็บ/Android/บอทใช้ชื่อนี้ร่วมกัน
ใช้ตอนดึงโค้ด AranChat iOS รุ่นใหม่มาทับ: คัดลอกทับ → python3 aranchat/apply-drcomp.py → ตรวจ git diff
"""
import pathlib, re, sys

ROOT = pathlib.Path(".")
SKIP_DIRS = {".git", "build", "DerivedData"}
EXT = {".swift", ".yml", ".yaml", ".pbxproj", ".strings", ".plist", ".sh", ".mjs", ".py", ".md", ".json", ".entitlements"}

# ลำดับสำคัญ: ยาว/เฉพาะก่อน
SUBS = [
    ("group.com.arankub.aranchat", "group.th.co.drcomp.chat"),
    ("com.arankub.aranchat", "th.co.drcomp.chat"),
    ('serverName: "arankub.com", baseURL: "https://matrix.arankub.com"', 'serverName: "drcomp.co.th", baseURL: "https://app.drcomp.co.th"'),
    ("https://matrix.arankub.com", "https://app.drcomp.co.th"),
    ("https://chat.arankub.com/api/keyvault", "https://app.drcomp.co.th/api/keyvault"),
    ("https://chat.arankub.com/branding/icon-512.png", "https://app.drcomp.co.th/drcomp/icon-512.png"),
    ("https://arankub.com/terms", "https://drcomp.co.th/terms"),
    ("https://arankub.com/privacy", "https://drcomp.co.th/privacy-policy"),
    ('"https://arankub.com"', '"https://drcomp.co.th"'),
    ('"https://chat.\\(', '"https://app.\\('),          # API ร้าน: Android/เว็บใช้ app.<server>
    ("@aranchat:", "@drcomp-ai:"),
    ("ARANKUB AI", "DRCOMP AI"),
    ("#5B3FD9", "#1447E6"),
    # make-brand.mjs: พื้นไอคอนขาว (โลโก้ DR. สีดำ — เหมือน Android LAUNCHER_BG) · พื้นหน้าแรกไล่ฟ้า DRCOMP
    ('stop-color="#33227F"/><stop offset="1" stop-color="#8B5CF0"', 'stop-color="#FFFFFF"/><stop offset="1" stop-color="#FFFFFF"'),
    ('stop-color="#A78BFA"/><stop offset="1" stop-color="#1447E6"', 'stop-color="#7AA2FF"/><stop offset="1" stop-color="#1447E6"'),
    # CompoundHook.swift: สีหลัก/ตอนกด (DRCOMP #1447E6 · กด #1039B8)
    ("red: 0x5B / 255, green: 0x3F / 255, blue: 0xD9 / 255", "red: 0x14 / 255, green: 0x47 / 255, blue: 0xE6 / 255"),
    ("red: 0x49 / 255, green: 0x32 / 255, blue: 0xAE / 255", "red: 0x10 / 255, green: 0x39 / 255, blue: 0xB8 / 255"),
]
# ข้อความที่ผู้ใช้เห็น (เฉพาะในสตริง) — "AranChat" → "DRCOMP ONE"
USER_TEXT = re.compile(r'("[^"\n]*?)AranChat([^"\n]*")')

changed = []
for p in ROOT.rglob("*"):
    if not p.is_file() or p.suffix not in EXT or SKIP_DIRS & set(p.parts):
        continue
    if p.name in {"apply-drcomp.py", "PORTING.md"}:
        continue
    s = p.read_text(encoding="utf-8", errors="surrogateescape")
    o = s
    for a, b in SUBS:
        s = s.replace(a, b)
    if p.suffix in {".swift", ".strings"}:
        # ไม่แตะ header HTTP (X-AranChat-OpenID) และคอมเมนต์
        lines = []
        for line in s.split("\n"):
            if line.lstrip().startswith("//") or "X-AranChat" in line:
                lines.append(line)
                continue
            prev = None
            while prev != line:
                prev, line = line, USER_TEXT.sub(r"\1DRCOMP ONE\2", line)
            lines.append(line)
        s = "\n".join(lines)
    if p.name == "app.yml":
        s = re.sub(r"(APP_DISPLAY_NAME|PRODUCTION_APP_NAME): .*", r"\1: DRCOMP ONE", s)
        s = s.replace("# AranChat (รพ.อรัญ)", "# DRCOMP ONE")
    if p.name == "AppSettings.swift":
        # ร้านไม่มี server แผนที่ → กุญแจว่าง = แอปซ่อนเมนูแชร์ตำแหน่ง (ไม่โชว์แผนที่เปล่า)
        s = re.sub(r'MapTilerConfiguration\(baseURL: "[^"]*",\s*apiKey: "[^"]*"',
                   'MapTilerConfiguration(baseURL: "https://api.maptiler.com/maps",\n                                                                          apiKey: ""', s)
    if s != o:
        p.write_text(s, encoding="utf-8", errors="surrogateescape")
        changed.append(str(p))
# สีเน้นของระบบ (accent-color): สว่าง #1447E6 · มืด #5B8CFF (อ่านง่ายบนพื้นดำ)
import json
acc = ROOT / "ElementX/Resources/Assets.xcassets/colors/accent-color.colorset/Contents.json"
if acc.exists():
    def rgb(r, g, b):
        return {"color-space": "srgb", "components": {"alpha": "1.000", "red": f"{r/255:.3f}", "green": f"{g/255:.3f}", "blue": f"{b/255:.3f}"}}
    new = {"colors": [{"color": rgb(0x14, 0x47, 0xE6), "idiom": "universal"},
                      {"appearances": [{"appearance": "luminosity", "value": "dark"}], "color": rgb(0x5B, 0x8C, 0xFF), "idiom": "universal"}],
           "info": {"author": "xcode", "version": 1}}
    if json.loads(acc.read_text()) != new:
        acc.write_text(json.dumps(new, indent=2) + "\n"); changed.append(str(acc))
print(f"DRCOMP ONE: แก้ {len(changed)} ไฟล์")
for c in changed:
    print("  ", c)
left = [str(p) for p in ROOT.rglob("*.swift") if not SKIP_DIRS & set(p.parts) and re.search(r"arankub\.com|chat\.arankub", p.read_text(errors="ignore"))]
if left:
    print("⚠️ ยังมีโดเมน arankub:", *left, sep="\n   ")
