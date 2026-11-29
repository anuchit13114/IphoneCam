# AlphaMonitor — iPhone & iPad Field Monitor สำหรับ Sony A7R III

แอป Native iOS / iPadOS (SwiftUI + ImageCaptureCore + AVFoundation + Metal CoreImage) สำหรับเปลี่ยน **iPhone** และ **iPad** ให้เป็น **External Field Monitor** เมื่อเชื่อมต่อกับกล้อง **Sony A7R III (ILCE-7RM3)** ผ่านสาย USB-C

---

## ข้อเท็จจริงสำคัญของ Sony A7R III กับสาย USB-C

กล้อง **Sony A7R III** (ออกปี 2017) **ไม่มีโหมด UVC Webcam ผ่าน USB-C ในตัว** (Sony เริ่มใส่ UVC ในรุ่นหลังอย่าง A7S III / A7 IV / ZV-1) ดังนั้นแอปนี้จึงรองรับ **2 โหมดการเชื่อมต่อจริง** ครบในตัวเดียว:

| โหมด | อุปกรณ์ที่รองรับ | สิ่งที่ต้องใช้ | ความสามารถ |
| :--- | :--- | :--- | :--- |
| **1. USB-C (PC Remote / PTP)** *(แนะนำ)* | **iPhone และ iPad** (iOS 16+) | สาย USB-C to USB-C แบบ Data Transfer เพียงเส้นเดียว *(หรืออะแดปเตอร์ Lightning-to-USB Camera Adapter สำหรับ iPhone รุ่น Lightning)* | ดึง Live View ตรงผ่าน Sony PTP (`ImageCaptureCore` + Handshake `0x9201`/`0x9202` + `0xFFFFC002`) **และกด AF / ชัตเตอร์ / เริ่ม-หยุดอัดวิดีโอจากหน้าจอได้** |
| **2. HDMI Capture (UVC)** | **iPad ที่มีพอร์ต USB-C** (iPadOS 17+) | สาย Micro-HDMI + การ์ดจับภาพ HDMI-to-USB-C (UVC) | ภาพ Full HD 60fps คมชัดสูงสุด ไร้ดีเลย์ (Clean HDMI) ผ่าน `AVCaptureDevice.DeviceType.external` |
| **3. Demo Feed** | iPhone / iPad / Xcode Simulator | ไม่ต้องเสียบกล้อง | ภาพจำลองพร้อมแถบ IRE และเป้าโฟกัส สำหรับทดสอบเครื่องมือ Monitor ทุกชิ้นทันที |

---

## ฟีเจอร์ Field Monitor ระดับมืออาชีพ (ประมวลผลบน GPU ด้วย Metal/CoreImage)

- **Focus Peaking**: ไฮไลต์ขอบโฟกัสคมชัด เลือกสีได้ 4 สี (แดง / เขียว / ฟ้า / เหลือง) + ปรับความไวได้
- **Zebra Stripes**: เตือนจุดแสงโอเวอร์ เลือกระดับได้ 70% / 80% / 90% / 95% / 100% IRE
- **False Color**: แผนที่สีวัดแสง IRE พร้อมแถบสเกลอ้างอิง (Purple / Blue / Green 42% / Pink Skin / Yellow / Red Clip)
- **Live RGB / Luma Histogram**: กราฟวัดแสงแบบเรียลไทม์มุมจอ
- **Frame Guides & Aspect Masks**: เส้นจุดตัด 9 ช่อง (3×3), Golden Ratio, กึ่งกลาง (Crosshair), Safe Area (90%/80%) และกรอบสัดส่วนภาพ (`16:9`, `2.39:1`, `4:3`, `9:16`, `1:1`)
- **Pinch-to-Zoom & Pan**: ถ่างนิ้วซูมเช็กโฟกัสสูงสุด 4× และแตะสองครั้งเพื่อรีเซ็ต
- **Mirror / Flip**: กลับภาพซ้าย-ขวา (สำหรับถ่าย Vlog) และกลับภาพบน-ล่าง (ติด Rig กลับหัว)
- **Clean Fullscreen**: แตะหน้าจอ 1 ครั้งเพื่อซ่อน/แสดงแถบเมนูทั้งหมด + โหมดเร่งความสว่างสุด (Outdoor) + ล็อกหน้าจอไม่ให้ดับ
- **Remote Camera Controls (โหมด USB-C PTP)**: ปุ่ม **AF (S1)**, **ถ่ายภาพ (S2)** และ **REC วิดีโอ** บนหน้าจอ
- **Diagnostics Log**: ดู Log การเชื่อมต่อ Sony PTP แบบเรียลไทม์ในแอป

---

## วิธีตั้งค่ากล้อง Sony A7R III ก่อนเสียบสาย USB-C

### โหมดที่ 1: ต่อตรงด้วยสาย USB-C เส้นเดียว (iPhone & iPad)
1. กด **MENU** → แท็บ **Network 1** → **Ctrl w/ Smartphone** → ตั้งเป็น **`Off`**
2. กด **MENU** → แท็บ **Setup 4** (รูปกระเป๋า หน้า 4) → **USB Connection** → เลือก **`PC Remote`**
3. กด **MENU** → แท็บ **Setup 4** → **USB Power Supply** → แนะนำตั้งเป็น **`Off`** (กันกล้องดูดแบต iPhone เร็วเกินไป)
4. ใช้สาย **USB-C to USB-C แบบถ่ายโอนข้อมูล (Data Cable)** *(สายชาร์จอย่างเดียวจะมองไม่เห็นกล้อง)* เสียบเข้ากับ iPhone/iPad แล้วเปิดแอป **AlphaMonitor**

### โหมดที่ 2: ต่อผ่าน Micro-HDMI + UVC Capture Card (iPadOS 17+)
1. กด **MENU** → แท็บ **Setup 3** → **HDMI Settings** → **HDMI Info. Display** → ตั้งเป็น **`Off`**
2. เสียบสาย Micro-HDMI จากกล้องเข้า UVC Capture Card แล้วเสียบเข้าพอร์ต USB-C ของ iPad

---

## วิธี Build และติดตั้งลง iPhone / iPad

### วิธี A: ใช้เครื่อง Mac + Xcode (แนะนำที่สุด)
1. เปิดไฟล์ `AlphaMonitor.xcodeproj` ด้วย Xcode 15/16 ขึ้นไป
2. เลือก Target **AlphaMonitor** → แท็บ **Signing & Capabilities** → เลือก Apple ID (Team) ของคุณ
3. เสียบ iPhone หรือ iPad กับ Mac แล้วกด **Run (⌘R)** เพื่อติดตั้งลงเครื่องจริง

> หากต้องการสร้างไฟล์ `.xcodeproj` ใหม่จากสเปก สามารถรัน `xcodegen generate` (มี `project.yml` เตรียมไว้ให้แล้ว)

### วิธี B: อยู่บน Windows (ไม่มีเครื่อง Mac) — Build อัตโนมัติผ่าน GitHub Actions
โปรเจกต์นี้มีไฟล์ `.github/workflows/build-ios.yml` พร้อมใช้งานแล้ว:
1. สร้าง Repository บน GitHub แล้ว Push โฟลเดอร์นี้ขึ้นไป
2. เข้าแท็บ **Actions** บน GitHub → เลือก **Build iOS & iPadOS IPA (AlphaMonitor)** → รอเครื่อง Mac บน Cloud คอมไพล์เสร็จ (~2–3 นาที)
3. ดาวน์โหลดไฟล์ **`AlphaMonitor-unsigned.ipa`** จากส่วน Artifacts
4. ติดตั้งไฟล์ `.ipa` ลง iPhone / iPad จากเครื่อง Windows ด้วยโปรแกรม **Sideloadly** หรือ **AltStore / SideStore**

---

## โครงสร้างโปรเจกต์

```text
PhoneCam/
├── AlphaMonitor.xcodeproj/              # Xcode project พร้อมเปิดใช้งานทันที
├── project.yml                          # สเปกสำหรับ XcodeGen
├── .github/workflows/build-ios.yml      # Cloud build .ipa บน macOS runner
└── AlphaMonitor/
    ├── AlphaMonitorApp.swift            # จุดเริ่มต้นของแอป
    ├── Models/
    │   └── MonitorTypes.swift           # โครงสร้างข้อมูล โหมดเชื่อมต่อ และการตั้งค่า
    ├── PTP/
    │   ├── SonyPTPProtocol.swift        # OpCodes / SDIO Handshake / ตัวแยก JPEG Live View
    │   └── SonyUSBPTPManager.swift      # ตัวจัดการ USB-C PTP ผ่าน ImageCaptureCore
    ├── Capture/
    │   ├── UVCCaptureManager.swift      # ตัวรับสัญญาณ HDMI Capture Card (iPadOS 17+)
    │   └── DemoFeedManager.swift        # ตัวสร้างภาพจำลองสำหรับทดสอบเครื่องมือ Monitor
    ├── Processing/
    │   └── MonitorImageProcessor.swift  # Metal/CoreImage (Peaking, Zebra, False Color, Histogram)
    ├── ViewModels/
    │   └── MonitorViewModel.swift       # ตัวประสานงานหลัก + Backpressure + FPS/Latency
    ├── Views/
    │   ├── MonitorView.swift            # หน้าจอ Monitor หลัก + Gesture ซูม/แพน + ปุ่มคุมกล้อง
    │   ├── MonitorOverlayViews.swift    # เส้นไกด์ Aspect Mask + Live Histogram + IRE Scale
    │   └── MonitorSheets.swift          # หน้าตั้งค่า + คู่มือ A7R III + Log วินิจฉัย
    └── Resources/
        ├── Assets.xcassets/             # สีและไอคอนแอป
        └── Info.plist                   # สิทธิ์กล้องและการตั้งค่าหน้าจอเต็ม (Full Screen)
```
