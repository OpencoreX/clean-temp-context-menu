# ล้าง Temp Folder (Right-click Context Menu)

เพิ่มเมนู **"ล้าง Temp Folder"** ในคลิกขวาของ Windows (ระดับผู้ใช้ปัจจุบัน ไม่ต้องใช้ Administrator)

## ใช้งาน

หลังติดตั้ง ให้คลิกขวาที่ตำแหน่งใดก็ได้ต่อไปนี้:

| ตำแหน่ง | ผล |
| --- | --- |
| พื้นหลัง Desktop | เห็นเมนู "ล้าง Temp Folder" |
| พื้นที่ว่างในโฟลเดอร์ (File Explorer) | เห็นเมนู "ล้าง Temp Folder" |
| ไอคอนโฟลเดอร์ | เห็นเมนู "ล้าง Temp Folder" |

> **Windows 11**: เมนูใหม่อยู่ใน **"แสดงตัวเลือกเพิ่มเติม" (Show more options)** หรือกด `Shift + คลิกขวา` เพื่อเปิดเมนูคลาสสิกโดยตรง

เมื่อกดเมนู **ล้างทันทีโดยไม่มีการถามยืนยัน**:
1. หน้าต่าง Progress ไม่มีปุ่ม แสดงสถานะ "กำลังล้าง Temp Folder..." + แถบ Progress + ไฟล์ที่กำลังลบ + สรุปสด (ลบแล้วกี่รายการ / คืนพื้นที่กี่ MB / ข้ามกี่รายการ)
2. ลบไฟล์/โฟลเดอร์ทั้งหมดใน `%LOCALAPPDATA%\Temp` — **ไฟล์ที่ลบไม่ได้ (กำลังใช้งาน/ไม่มีสิทธิ์) จะถูกข้ามเงียบ ๆ** ไม่มี error เด้ง
3. เมื่อเสร็จ แสดงผลสรุปค้างไว้ ~1.8 วินาที แล้วหน้าต่างปิดเอง
4. บันทึก log ที่ `%LOCALAPPDATA%\CleanTempContextMenu\clean-temp.log`

ถ้ารันด้วยสิทธิ์ Administrator จะล้าง `C:\Windows\Temp` เพิ่มให้ด้วย

## ไฟล์ในโปรเจกต์

| ไฟล์ | หน้าที่ |
| --- | --- |
| `install.ps1` | ติดตั้งเมนูคลิกขวาลง registry (`HKCU\Software\Classes\...\shell\CleanTempFolder`) |
| `uninstall.ps1` | ถอนเมนูออกจาก registry |
| `clean-temp.ps1` | ตัวล้าง Temp (Progress window ไม่มีปุ่ม → ล้าง → ข้ามที่ลบไม่ได้ → log) |
| `tests\verify.ps1` | ชุดทดสอบจริง (sandbox, Progress window, ไม่มี dialog, registry, รันคำสั่งจริงจาก registry) |

## ติดตั้ง / ถอน

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\uninstall.ps1
```

## ตัวเลือกของ clean-temp.ps1 (สำหรับเรียกเอง)

```powershell
# ล้าง Temp จริงแบบไม่มีหน้าต่าง progress (โหมดเงียบ)
powershell -NoProfile -ExecutionPolicy Bypass -File .\clean-temp.ps1 -Quiet
# ทดสอบกับโฟลเดอร์สมมติ + ไม่เขียน log
powershell -NoProfile -ExecutionPolicy Bypass -File .\clean-temp.ps1 -Quiet -NoLog -TempPath D:\tmp-test
```

| พารามิเตอร์ | ความหมาย |
| --- | --- |
| `-Quiet` | ไม่แสดงหน้าต่าง Progress พิมพ์ `deleted=.. freedMB=.. skipped=..` แทน |
| `-TempPath <dir[]>` | ล้างเฉพาะโฟลเดอร์ที่ระบุ |
| `-NoLog` | ไม่เขียน log |

## ทดสอบ

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\verify.ps1
```

ผลล่าสุด: **pass=35 fail=0** (exit 0) — สถานะสุดท้ายคือติดตั้งเมนูไว้แล้ว

## หมายเหตุ

- ทุกอย่างอยู่ใน `HKCU` ลบ/ถอนได้เอง ไม่กระทบระบบ
- คำสั่งที่ผูกใน registry: `powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "<path>\clean-temp.ps1>"`
- ถ้าย้ายโฟลเดอร์โปรเจกต์นี้ ให้รัน `install.ps1` ใหม่เพื่ออัปเดต path
- สคริปต์ `.ps1` เก็บเป็น UTF-8 with BOM เพื่อให้ Windows PowerShell 5.1 อ่านข้อความไทยได้ถูกต้อง
