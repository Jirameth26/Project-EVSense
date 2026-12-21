# EVSense Logger v1 — System Blueprint & Implementation Specification (v1.1)

> **คำแนะนำสำหรับ AI Agent (Google Antigravity):** เอกสารนี้คือพิมพ์เขียวอย่างเป็นทางการสำหรับสร้างแอปพลิเคชัน **EVSense Logger v1** บน Android ด้วย Flutter โดยออกแบบเป็นฐานโค้ดหลัก (Foundation) ของโครงงาน **EVSense** โปรดปฏิบัติตามสเปค โครงสร้างฐานข้อมูล และ **กฎเหล็ก (Hard Rules)** ในหัวข้อที่ 5 อย่างเคร่งครัดเพื่อลดการแก้ไขซ้ำซ้อน

---

## 1. ภาพรวมและเป้าหมาย (Overview & Goals)

**EVSense Logger v1** คือแอปพลิเคชัน Android แบบ **Offline-First** (Package ID: `com.evsense.app`) สำหรับเก็บข้อมูลการขับขี่จริงของรถยนต์ไฟฟ้าในประเทศไทย โดยมีกรณีศึกษาหลักคือ **OMODA C5 EV 2026 MAX+** เพื่อสร้างชุดข้อมูล **Target Domain** สำหรับงานวิจัยและพัฒนาโมเดล Machine Learning (รองรับทั้งแนวทาง **Transfer Learning / Domain Adaptation** ร่วมกับชุดข้อมูลสาธารณะที่เลือกภายหลัง หรือการฝึกสอนโมเดลโดยตรง) โดยไม่พึ่งพา API ของค่ายรถและไม่ใช้ฮาร์ดแวร์ OBD-II

### เป้าหมายหลักของ v1

1. **ขจัดปัญหา Train–Serve Skew:** ใช้โค้ดอ่านพิกัด GPS, `UserAccelerometer` และฐานข้อมูล SQLite ชุดเดียวกับที่จะใช้ในแอป **EVSense ตัวเต็ม** เพื่อให้ลักษณะข้อมูลตอนเทรนตรงกับตอนใช้งานจริง 100%
2. **รองรับผู้ช่วยเก็บข้อมูลหลายคนบนเครื่องส่วนตัว (Multi-Driver APK):** แจกจ่ายเป็นไฟล์ Android APK ลงมือถือส่วนตัวของผู้ช่วยได้ทันที โดยออกแบบให้ใช้งานง่ายที่สุด (**กรอกข้อมูลก่อน–หลังขับรวมไม่เกิน 30 วินาที/ทริป**) และไม่ต้องแตะหน้าจอระหว่างขับขี่
3. **ได้ข้อมูลคุณภาพระดับงานวิจัย:**
   * **เป้าหมายจำนวนทริป:** 60–100 ทริปคุณภาพ (`VALID`)
   * **เกณฑ์ระยะทางแนะนำ:** ตั้งแต่ 15–20 กม. ขึ้นไป หรือแบตเตอรี่ลดลงอย่างน้อย 4–5% ต่อทริป (เพื่อลดความคลาดเคลื่อนจากการปัดเศษ `% แบต` บนหน้าปัด)
   * **ความหลากหลายของข้อมูล:** คละสภาพการขับขี่ครบ 4 กลุ่ม (รถติดในเมือง / ถนนทั่วไปชานเมือง / ทางด่วนความเร็วสูง / กลางวันแดดจัดเทียบกับกลางคืน) และคละผู้ขับหลายคน (`D01`, `D02`, ...)

### ข้อมูลรถกรณีศึกษาตั้งต้น (Default Vehicle Spec)

* **รุ่นรถ:** `OMODA C5 EV 2026 MAX+` (`vehicle_id: omoda_c5_ev_2026_max_plus`)
* **ประเภท:** 100% Battery Electric Vehicle (BEV)
* **มอเตอร์ไฟฟ้า:** 211 แรงม้า
* **แบตเตอรี่:** LFP ความจุ **`50.6 kWh`** *(1% SoC $\approx 0.506\text{ kWh}$)*
* **ระยะทางมาตรฐานโรงงาน:** **`422 กม. (NEDC)`** *(อัตราสิ้นเปลืองฐาน NEDC $\approx 11.99\text{ kWh/100km}$)*
* **การชาร์จเร็ว:** รองรับ DC Fast Charge สูงสุด `110 kW`
* **น้ำหนักรถเปล่า (`curb_weight_kg`):** ตั้งค่าเป็น `NULL` ไว้ก่อน (สามารถอัปเดตเพิ่มจากคู่มือรถได้ภายหลัง)

---

## 2. ขอบเขตงาน (Scope)

### สิ่งที่ต้องทำใน EVSense Logger v1 (In-Scope)

* รองรับ **Android 10 (API 29) ขึ้นไป** (Compile/Target SDK 34–35)
* ระบบจัดการโปรไฟล์ผู้ขับขี่ (`driver_id`) และสเปครถ (`vehicle_id`) แบบจำค่าล่าสุดอัตโนมัติ
* หน้าจอตรวจเช็กสิทธิ์ระบบ (Permission Checklist) พร้อมคู่มือปลดล็อกโหมดประหยัดแบตเตอรี่แยกตามยี่ห้อ Android (Samsung, Xiaomi, OPPO, Vivo) สำหรับผู้ช่วยที่ติดตั้ง APK บนเครื่องส่วนตัว
* ระบบบันทึกเซ็นเซอร์พื้นหลังแบบ **Offline 100%** ผ่าน **Android Foreground Service** (GPS + `UserAccelerometer` ความถี่ `1 Hz`) ลง SQLite ในเครื่อง
* หน้าจอเริ่มทริปและจบทริปสำหรับกรอกค่าเฉลยหน้าปัด (Ground Truth) พร้อมปุ่มถ่ายรูปหน้าปัดแบบ **ไม่บังคับ (Optional แต่แนะนำ)** และย่อขนาดภาพอัตโนมัติ
* ระบบแท็กบริบทการขับขี่แบบแตะเลือก 1 ครั้ง (1-Tap Chips)
* ระบบตรวจสอบความถูกต้องข้อมูลเบื้องต้น (Validation), กู้คืนทริปเมื่อแอปเด้ง (Crash Recovery) และแจ้งเตือนกันลืมกดหยุด (Idle Alert)
* หน้าประวัติทริปและปุ่มแชร์ไฟล์ส่งออกมาตรฐาน **1 ทริป = 1 `.zip`** ส่งเข้ากลุ่ม LINE หรือ Google Drive ได้ทันที

### สิ่งที่ยังไม่ทำใน v1 (Out-of-Scope — ยกไป EVSense Full App)

* ระบบสมัครสมาชิก / Login / OAuth
* การเรียก External API (เช่น Open-Meteo) หรือเชื่อมต่อ FastAPI ภายในแอป *(v1 ต้อง Offline 100% และดึงสภาพอากาศ/ความชันย้อนหลังใน Python)*
* การทำนายผล ML แบบ Real-time, เกจ Virtual SoC, แดชบอร์ดรายวัน/เดือน/ปี และกราฟ SHAP
* แผนที่นำทางสดระหว่างขับขี่
* เวอร์ชัน iOS และระบบเชื่อมต่อ Bluetooth OBD-II

---

## 3. รายละเอียดฟีเจอร์และการทำงาน (Feature Details & Workflows)

### 3.1 ลำดับสถานะของทริป (Trip State Machine & DB Mapping)

`IDLE` $\rightarrow$ `PRE_TRIP` $\rightarrow$ `RECORDING` $\rightarrow$ `END_TRIP` $\rightarrow$ `SAVED_PENDING` $\rightarrow$ `EXPORTED`

| สถานะใน UI / State Machine | การแทนค่าในฐานข้อมูล SQLite (`trips`) |
| :--- | :--- |
| **`RECORDING`** | `status = 'RECORDING'` |
| **`CRASH_RECOVERED`** | ตรวจพบแถวที่มี `status = 'RECORDING'` ค้างอยู่ตอนเปิดแอปใหม่ (ผู้ใช้เลือก *"บันทึกต่อ"* หรือ *"ปิดทริปและกรอกค่าปลายทาง"*) |
| **`SAVED_PENDING`** | `status = 'COMPLETED'` และ `sync_status = 'PENDING'` |
| **`EXPORTED`** | `status = 'COMPLETED'` และ `sync_status = 'EXPORTED'` |
| **`ABORTED`** | `status = 'ABORTED'` (กรณียกเลิกทริป) |

### 3.2 รายละเอียด 6 โมดูลหลัก

#### โมดูลที่ 1: ระบบตรวจสิทธิ์และกันระบบปิดแอป (Permission & OEM Battery Guard)

* ตรวจสอบสิทธิ์ 4 รายการก่อนให้เข้าใช้งานหลัก:
  1. **Location (`Fine` $\rightarrow$ `Always / Allow all the time`):** **ต้องขอเป็น 2 ขั้นตอนตามลำดับ** (ห้ามขอพร้อมกันบน Android 11+ เพราะระบบจะปฏิเสธเงียบๆ) — ขั้นที่ 1 ขอ `ACCESS_FINE_LOCATION` ให้ผ่านก่อน ขั้นที่ 2 จึงพาไปขอ `ACCESS_BACKGROUND_LOCATION`
  2. **Notifications:** จำเป็นสำหรับแสดง Foreground Service Notification บน Android 13+
  3. **Ignore Battery Optimizations (Unrestricted):** มีปุ่มลัดพาไปหน้าตั้งค่าเครื่อง + การ์ดคู่มือย่อแยกตามยี่ห้อ (Samsung / Xiaomi / OPPO / Vivo)
  4. **Camera:** ขอเมื่อผู้ใช้กดปุ่มถ่ายรูปหน้าปัด *(ไม่บังคับล็อกหน้าแรกเพราะรูปถ่ายเป็น Optional)*
* **Android 14+ Guard:** ก่อนสั่งเริ่ม Foreground Service ทุกครั้ง ต้องตรวจเช็กยืนยันว่าสิทธิ์ Location ได้รับอนุญาตแล้ว เพื่อป้องกัน `SecurityException`

#### โมดูลที่ 2: จัดการผู้ขับขี่และรุ่นรถ (Driver & Vehicle Setup)

* แสดงชิปด้านบนหน้าแรก เช่น `ผู้ขับ: D01` | `รถ: OMODA C5 EV 2026 MAX+` แตะเพื่อเปลี่ยนหรือเพิ่มรหัสผู้ขับ/รุ่นรถใหม่ได้
* จำค่าล่าสุดไว้เสมอ เพื่อไม่ต้องตั้งค่าซ้ำทุกครั้งที่เปิดแอป

#### โมดูลที่ 3: หน้าเริ่มทริป (Pre-Trip Screen)

* **การ์ดสถานะ GPS Readiness:** แสดงค่าความแม่นยำปัจจุบันแบบสด
  * สีแดง: ยังไม่จับสัญญาณ (`NO_FIX`)
  * สีเหลือง/ส้ม: คลาดเคลื่อนมากกว่า `20 เมตร` (แจ้งเตือนให้นำรถออกนอกอาคาร)
  * สีเขียว: พร้อมบันทึก (`accuracy <= 20 เมตร`)
* **ช่องกรอกบังคับ (2 ช่อง):**
  * `% แบตเตอรี่เริ่มต้น (Start SoC)` — ตัวเลข `0–100` (รองรับทศนิยมเผื่อรถรุ่นอื่น)
  * `เลขไมล์เริ่มต้น (Start Odometer, km)` — ตัวเลขบวก
* **ปุ่มถ่ายรูปหน้าปัดต้นทาง (Optional):** แสดงข้อความกำกับ *"แนะนำให้ถ่ายรูปหน้าปัดไว้ตรวจสอบย้อนหลัง (ไม่บังคับ)"* หากถ่ายแล้วแสดง Thumbnail เล็กพร้อมปุ่มถ่ายใหม่/ลบรูป
* **ปุ่ม `เริ่มบันทึกทริป (Start Recording)`**

#### โมดูลที่ 4: ระบบบันทึกพื้นหลังและหน้าจอระหว่างขับ (Recording Engine & HUD)

* เปิด **Android Foreground Service** แสดง Persistent Notification ตลอดทริป (เช่น *"EVSense กำลังบันทึกทริป • 12.4 กม. • 18 นาที"*)
* อ่านค่า GPS และ `UserAccelerometer` ที่ความถี่ `1 Hz` พักลง Buffer และทำ **Batch Insert ลง SQLite ทุก 5 วินาที**
* **Fallback กรณีเครื่องไม่มี Gyroscope:** หาก `userAccelerometerEventStream()` ไม่ส่งค่าใดๆ ภายใน `3 วินาที` ให้บันทึก `user_ax`, `user_ay`, `user_az`, `accel_mag_rms` เป็น `NULL` และดำเนินลูปเก็บ GPS ต่อตามปกติ (ห้ามบล็อกการทำงานของทริป)
* **หน้าจอระหว่างขับ (Minimal Car HUD):** แสดงตัวเลขขนาดใหญ่คมชัด ได้แก่ เวลาที่ผ่านไป (`HH:MM:SS`), ระยะทาง GPS สะสม (`กม.`), จำนวนจุดที่บันทึกแล้ว และจุดสีสถานะ GPS
* **ปุ่มหยุดทริปแบบกันกดพลาด:** ใช้การ **"กดค้าง 2 วินาที (Hold to Stop)"** พร้อมวงแหวนความคืบหน้า หรือ Dialog ยืนยัน
* **ระบบเตือนกันลืมกดหยุด (Idle Alert):** หากความเร็ว GPS ต่ำกว่า `1.0 km/h` ต่อเนื่องครบ `10 นาที` ให้ส่ง Notification พร้อมเสียง/สั่นถามว่า *"ถึงที่หมายแล้วหรือยัง? แตะเพื่อปิดทริป"*

#### โมดูลที่ 5: หน้าปิดทริปและแท็กบริบท (End-Trip & Ground Truth Form)

* แสดงแถบอ้างอิงค่าเริ่มต้นด้านบน (เช่น *"เริ่มต้น: 82% • 12,450 กม."*)
* **ช่องกรอกปลายทาง:**
  * `% แบตเตอรี่ปลายทาง (End SoC)` *(บังคับ)*
  * `เลขไมล์ปลายทาง (End Odometer, km)` *(บังคับ)*
  * `อัตราสิ้นเปลืองจากหน้าจอรถ (Dashboard kWh/100km)` *(Optional แต่แนะนำมาก เพราะละเอียดระดับทศนิยม)*
* **ปุ่มถ่ายรูปหน้าปัดปลายทาง (Optional):** แนะนำให้ถ่าย แต่สามารถข้ามได้
* **ปุ่มแตะเลือกบริบท (1-Tap Chips):**
  * **โหมดขับขี่:** `Eco` | `Normal` | `Sport`
  * **ระบบปรับอากาศ:** `ปิดแอร์` | `เย็นจัด (<22°C)` | `ปกติ (22–24°C)` | `ประหยัด (25°C+)`
  * **จำนวนผู้โดยสาร (รวมคนขับ):** `1` | `2` | `3` | `4` | `5+` *(เก็บเป็น `INTEGER` 1–5 โดย `5` แทน 5 คนขึ้นไป)*
  * **สภาพแวดล้อมพิเศษ (เลือกได้หลายข้อ):** `ฝนตก` | `รถติดหนัก` | `ขึ้นเขา/สะพานชัน` | `เปิดโหลดไฟเสริม`
* **ช่องหมายเหตุสั้นๆ (Optional)**
* **กฎตรวจสอบและติดธงคุณภาพ (`quality_flag`):**
  * **Hard Error (บล็อกการบันทึกปกติ):** `end_odo_km <= start_odo_km` หรือ `end_soc > start_soc` *(กรณีแวะชาร์จไฟกลางทริป ให้มีปุ่มแยกสำหรับ "บันทึกเป็นทริปมีชาร์จแทรก (`CHARGED_MID_TRIP`)" หรือ "ยกเลิกทริป")*
  * **Soft Warning & Auto Quality Flags:** ระบบประเมินธงคุณภาพอัตโนมัติ (หากเข้าเงื่อนไขหลายข้อให้เก็บคั่นด้วยจุลภาค เช่น `'SHORT_TRIP,GPS_GAP'` หากไม่เข้าเงื่อนไขใดเลยให้เก็บ `'VALID'`):
    * `SHORT_TRIP`: ระยะทางจากเลขไมล์ต่ำกว่า `15 กม.` หรือ `start_soc == end_soc`
    * `GPS_GAP`: สัญญาณ GPS ขาดหายต่อเนื่องเกิน `60 วินาที` หรือสัดส่วนจุดที่เป็น `NO_FIX` เกิน `10%` ของจุดทั้งหมดในทริป
    * `CHARGED_MID_TRIP`: ผู้ใช้ยืนยันว่ามีการชาร์จไฟแทรกระหว่างทริป

#### โมดูลที่ 6: ประวัติทริปและการแชร์ไฟล์ส่งออก (History & ZIP Export)

* แสดงแถบสรุปความคืบหน้าด้านบน (เช่น *"เก็บแล้ว 18 / 60 ทริป • รอส่ง 2 ทริป"*)
* แสดงรายการทริปเรียงจากใหม่ไปเก่า พร้อมระยะทาง, `ΔSoC`, ค่า `kWh/100km`, ป้ายคุณภาพ (`VALID` / `SHORT_TRIP` / `GPS_GAP` / `CHARGED_MID_TRIP`) และสถานะการส่ง (`รอส่ง` / `ส่งแล้ว`)
* กดเข้าดูรายละเอียดทริปเพื่อแก้ไขตัวเลขหน้าปัดที่อาจพิมพ์ผิด หรือดูรูปหน้าปัดย้อนหลังได้
* ปุ่ม **`แชร์ไฟล์ (.zip)`** (รายทริป หรือเลือกหลายทริป) เพื่อส่งเข้ากลุ่ม LINE หรือ Google Drive ผ่าน Android Share Sheet ทันที

---

## 4. โครงสร้างข้อมูลและ API (Data Structure & API)

### 4.1 โครงสร้างฐานข้อมูล SQLite (`evsense.db` — Schema v1.0)

> **ข้อกำหนด `sqflite` บน Android (สำคัญ):**
>
> * ต้องสั่ง `await db.execute('PRAGMA foreign_keys = ON;');` ภายใน callback **`onConfigure`** (ไม่ใช่ `onCreate`) เพื่อให้มีผลกับทุก Connection
> * ต้องเปิด WAL Mode ด้วย **`await db.rawQuery('PRAGMA journal_mode = WAL;');`** (ห้ามใช้ `db.execute` เพราะจะโยน Error บน Android รุ่นใหม่)

```sql
-- 1. ตารางข้อมูลจำเพาะรถ EV
CREATE TABLE vehicles (
    vehicle_id TEXT PRIMARY KEY,          -- 'omoda_c5_ev_2026_max_plus'
    brand TEXT NOT NULL,                  -- 'OMODA'
    model TEXT NOT NULL,                  -- 'C5 EV MAX+'
    model_year INTEGER NOT NULL,          -- 2026
    battery_type TEXT,                    -- 'LFP'
    battery_kwh REAL NOT NULL,            -- 50.6
    motor_hp INTEGER,                     -- 211
    rated_range_km REAL,                  -- 422.0
    range_standard TEXT,                  -- 'NEDC'
    dc_max_kw REAL,                       -- 110.0
    curb_weight_kg REAL                   -- NULL (อัปเดตภายหลังได้)
);

-- 2. ตารางผู้ขับขี่
CREATE TABLE drivers (
    driver_id TEXT PRIMARY KEY,           -- 'D01', 'D02', ...
    display_name TEXT NOT NULL,
    created_at_utc TEXT NOT NULL          -- ISO-8601 UTC
);

-- 3. ตารางข้อมูลทริปและค่าเฉลย (Ground Truth)
CREATE TABLE trips (
    trip_id TEXT PRIMARY KEY,             -- UUID v4
    schema_version TEXT NOT NULL DEFAULT '1.0',
    app_version TEXT NOT NULL,
    device_model TEXT NOT NULL,
    driver_id TEXT NOT NULL,
    vehicle_id TEXT NOT NULL,

    -- เวลา (UTC เสมอ + Offset เพื่อยิง Open-Meteo ใน Python ไม่คลาดเคลื่อน)
    start_time_utc TEXT NOT NULL,         -- '2026-12-21T01:30:00Z'
    end_time_utc TEXT,
    timezone_offset_min INTEGER NOT NULL, -- +420 สำหรับประเทศไทย (+07:00)
    duration_sec INTEGER,

    -- ค่าเฉลยจากหน้าปัดรถ (Ground Truth)
    start_soc REAL NOT NULL,
    end_soc REAL,
    start_odo_km REAL NOT NULL,
    end_odo_km REAL,
    odo_distance_km REAL,                 -- end_odo_km - start_odo_km
    gps_distance_km REAL,                 -- คำนวณจากพิกัด GPS เพื่อเทียบเช็ก
    dash_kwh_100km REAL,                  -- ค่าจากหน้าจอรถ (Nullable)
    calc_kwh_100km REAL,                  -- ((start_soc - end_soc) * battery_kwh) / odo_distance_km

    -- บริบทการขับขี่ (Context Tags)
    drive_mode TEXT,                      -- 'ECO' | 'NORMAL' | 'SPORT'
    ac_setting TEXT,                      -- 'OFF' | 'COLD' | 'NORMAL' | 'ECO'
    passengers INTEGER,                   -- 1, 2, 3, 4, 5 (5 แทน 5 คนขึ้นไป)
    is_raining INTEGER DEFAULT 0,         -- 0 / 1
    is_heavy_traffic INTEGER DEFAULT 0,   -- 0 / 1
    is_hilly INTEGER DEFAULT 0,           -- 0 / 1
    has_aux_load INTEGER DEFAULT 0,       -- 0 / 1
    notes TEXT,

    -- หลักฐานรูปถ่าย (Optional — เก็บ Path ในเครื่อง Android, NULL ได้หากไม่ถ่าย)
    start_photo_path TEXT,
    end_photo_path TEXT,

    -- สถานะระบบและคุณภาพข้อมูล
    status TEXT NOT NULL,                 -- 'RECORDING' | 'COMPLETED' | 'ABORTED'
    quality_flag TEXT,                    -- 'VALID' หรือคั่นด้วยจุลภาค เช่น 'SHORT_TRIP,GPS_GAP'
    point_count INTEGER DEFAULT 0,
    sync_status TEXT NOT NULL DEFAULT 'PENDING', -- 'PENDING' | 'EXPORTED'
    exported_at_utc TEXT,

    FOREIGN KEY (driver_id) REFERENCES drivers(driver_id),
    FOREIGN KEY (vehicle_id) REFERENCES vehicles(vehicle_id)
);

-- 4. ตารางเซ็นเซอร์รายวินาที (1 Hz Raw Telemetry)
CREATE TABLE telemetry_points (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    trip_id TEXT NOT NULL,
    timestamp_utc_ms INTEGER NOT NULL,    -- Unix Epoch ms (UTC)
    elapsed_sec INTEGER NOT NULL,         -- วินาทีที่ 0, 1, 2, ...
    lat REAL,
    lon REAL,
    speed_ms REAL,                        -- ความเร็วจาก GPS (m/s)
    bearing_deg REAL,                     -- ทิศทาง (0-360)
    altitude_m REAL,                      -- ความสูงดิบจาก GPS
    accuracy_m REAL,                      -- รัศมีความคลาดเคลื่อน GPS (เมตร)
    speed_accuracy_ms REAL,               -- ความคลาดเคลื่อนความเร็ว (Nullable)
    user_ax REAL,                         -- UserAccelerometer แกน X (Nullable หากไม่มี Gyroscope)
    user_ay REAL,                         -- UserAccelerometer แกน Y
    user_az REAL,                         -- UserAccelerometer แกน Z
    accel_mag_rms REAL,                   -- ขนาดความเร่งเฉลี่ย RMS ในรอบ 1 วินาทีนั้น
    gps_provider_status TEXT,             -- 'OK' | 'LOW_ACCURACY' | 'NO_FIX'

    FOREIGN KEY (trip_id) REFERENCES trips(trip_id) ON DELETE CASCADE
);

CREATE INDEX idx_telemetry_trip_time ON telemetry_points(trip_id, timestamp_utc_ms);
```

### 4.2 โครงสร้างไฟล์ส่งออก (Standard Trip ZIP)

1 ทริป = 1 ไฟล์ชื่อ **`trip_{YYYYMMDD}_{HHMM}_{driver_id}_{trip_id_6char}.zip`** *(หมายเหตุ: `YYYYMMDD_HHMM` ในชื่อไฟล์ให้ใช้ **เวลาท้องถิ่น `+07:00`** เพื่อให้ง่ายต่อการไล่ดูในกลุ่ม LINE ส่วนข้อมูลเวลาภายใน JSON/CSV ยังคงเป็น UTC เสมอ)*

* **`trip_meta.json`** *(มีเสมอ)* — ข้อมูลจากตาราง `trips` + `vehicles` ครบทุกฟิลด์ **พร้อมเพิ่มฟิลด์อ้างอิงชื่อไฟล์รูปภายใน ZIP** ได้แก่ `start_photo_file` (`"dash_start.jpg"` หรือ `null`) และ `end_photo_file` (`"dash_end.jpg"` หรือ `null`) เพื่อให้สคริปต์ Python อ่านต่อได้ทันทีโดยไม่ต้องพึ่ง Path ของเครื่อง Android
* **`telemetry.csv`** *(มีเสมอ)* — ข้อมูลจากตาราง `telemetry_points` พร้อม Header มาตรฐาน
* **`dash_start.jpg`** *(แนบเฉพาะเมื่อผู้ใช้ถ่ายรูป)* — ย่อขนาดความกว้างไม่เกิน `1280px`
* **`dash_end.jpg`** *(แนบเฉพาะเมื่อผู้ใช้ถ่ายรูป)* — ย่อขนาดความกว้างไม่เกิน `1280px`

### 4.3 การเติมข้อมูลภายนอกใน Python (Post-Trip Enrichment — Dataset-Agnostic)

แอป v1 ทำงานแบบ **Offline 100%** ไม่มีการเรียก API จากมือถือ โดยสคริปต์ Python ฝั่งคอมพิวเตอร์จะนำไฟล์ `.zip` มาสกัดฟีเจอร์กลางที่รองรับได้กับทุกชุดข้อมูลสาธารณะและโมเดล ML:

* **Open-Meteo Weather API (เลือก Endpoint ตามอายุทริป):**
  * **ทริปที่ขับภายใน 5–7 วันที่ผ่านมา:** ใช้ **Forecast API** (`https://api.open-meteo.com/v1/forecast` พร้อมพารามิเตอร์ `past_days=7`) เนื่องจาก Archive API (ERA5) มีดีเลย์การอัปเดตประมาณ 2–5 วัน
  * **ทริปที่เก่ากว่า 7 วัน:** ใช้ **Historical Archive API** (`https://archive-api.open-meteo.com/v1/archive`)
  * ดึง `temperature_2m`, `relative_humidity_2m`, `precipitation`, `wind_speed_10m` ด้วยพิกัดจุดกึ่งกลางทริป + `start_time_utc` แล้วคำนวณภาระระบบปรับอากาศ $\Delta T_{\text{HVAC}} = |T_{\text{ambient}} - 22^\circ\text{C}|$
* **Open-Meteo Elevation API:** `https://api.open-meteo.com/v1/elevation`
  * สุ่มพิกัด `(lat, lon)` ทุก \~50–100 เมตร ส่งเป็น Batch (สูงสุด 100 พิกัด/Request) เพื่อคำนวณ `elevation_gain_m` และ `elevation_loss_m` ที่แม่นยำกว่าค่าความสูงดิบจาก GPS

---

## 5. ข้อกำหนดทางเทคนิคและกฎเหล็ก (Technical Specs & Hard Rules)

### 5.1 Tech Stack (ปรับจูนให้เหมาะกับ Google Antigravity)

* **Application ID:** `com.evsense.app`
* **Framework:** Flutter (Stable 3.x+) / Dart 3.x
* **Architecture:** Feature-First + Clean-Lite (สร้างในโปรเจคหลัก `EVSense` เพื่อต่อยอดสู่แอปตัวเต็มได้ทันที)
* **State Management:** `flutter_riverpod` *(ใช้ `NotifierProvider` ปกติ — **ห้ามใช้ `riverpod_generator` / `build_runner`** เพื่อลดปัญหา Codegen error)*
* **Navigation:** `go_router`
* **Database:** `sqflite` (Raw SQL + Repository Class — ไม่ใช้ `drift` เพื่อเลี่ยง `build_runner`)
* **Background & Sensors:** `flutter_foreground_task`, `geolocator`, `sensors_plus`
* **Camera, Files & Utilities:** `image_picker`, `flutter_image_compress`, `archive`, `share_plus`, `path_provider`, `shared_preferences`, `permission_handler`, `uuid`, `device_info_plus`, `package_info_plus`, `intl`
* **Fonts (Offline 100%):** **ห้ามใช้แพ็กเกจ `google_fonts`** ให้แนบไฟล์ `.ttf` (`Prompt` หรือ `Noto Sans Thai`) ไว้ใน `assets/fonts/` และประกาศใน `pubspec.yaml` โดยตรง

### 5.2 สิทธิ์บังคับใน `AndroidManifest.xml`

```xml
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_BACKGROUND_LOCATION" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_LOCATION" />
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<uses-permission android:name="android.permission.WAKE_LOCK" />
<uses-permission android:name="android.permission.CAMERA" />
<uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" />
```

*(ต้องระบุ `android:foregroundServiceType="location"` ใน `<service>` สำหรับ Android 14+ และหมายเหตุไว้ว่า `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` ใช้ได้เต็มที่ใน v1 แบบแจก APK ภายในทีม แต่ต้องทบทวนก่อนส่งขึ้น Google Play Store ในเวอร์ชัน Full App)*

### 5.3 กฎเหล็ก 10 ข้อ (Hard Rules — คัดลอกไปใส่ใน `AGENTS.md` ได้เลย)

 1. **Offline 100% ใน v1:** ห้ามใส่ Network Call, ห้ามใช้ `google_fonts` และห้ามเรียก External API ใดๆ ภายในแอป
 2. **Raw First, Clean Later:** ห้ามลบทิ้งจุด GPS ที่ความแม่นยำต่ำภายในตัวแอป ให้เก็บค่า `accuracy_m` ลง SQLite ทั้งหมดเพื่อไปกรองใน Python
 3. **เวลาต้องเป็น UTC เสมอ:** เก็บ `timestamp_utc_ms` และ ISO-8601 `Z` คู่กับ `timezone_offset_min` ทุกครั้ง (ใช้เวลาท้องถิ่น `+07:00` เฉพาะชื่อไฟล์ `.zip` และหน้าแสดงผล UI)
 4. **SQLite WAL Mode + Batch Insert ทุก 5 วินาที:** เปิด WAL ด้วย `rawQuery`, เปิด `foreign_keys` ใน `onConfigure` และห้ามเปิด–ปิด Transaction ทุก 1 วินาที
 5. **เลขไมล์หน้าปัดคือระยะทางจริง:** ใช้ `odo_distance_km` เป็นฐานคำนวณ `calc_kwh_100km` เสมอ โดยเก็บ `gps_distance_km` ไว้เทียบเช็กเท่านั้น
 6. **Orientation-Agnostic & Gyro-Safe Accelerometer:** ห้ามสมมติทิศแกนมือถือ ให้เก็บ `UserAccelerometer` (`user_ax/ay/az`) คู่กับ `accel_mag_rms` และมี Fallback เป็น `NULL` หากเครื่องไม่มี Gyroscope
 7. **รูปถ่ายหน้าปัดเป็น Optional:** ผู้ใช้ต้องสามารถกดเริ่มและจบทริปได้โดยไม่ต้องถ่ายรูป และหากถ่ายรูปต้องบีบอัดให้ด้านกว้างไม่เกิน `1280px` คุณภาพ JPEG `80%`
 8. **Non-Destructive Export:** หลังแชร์ไฟล์ `.zip` สำเร็จ ให้เปลี่ยนเฉพาะ `sync_status = 'EXPORTED'` ห้ามลบข้อมูลใน SQLite อัตโนมัติ
 9. **No Code Generation (`build_runner`):** ใช้ Riverpod และ `sqflite` แบบเขียนตรงเพื่อความเสถียรสูงสุดในการพัฒนาด้วย AI Agent
10. **Strict Responsive & Light Mode:** ห้ามฮาร์ดโค้ดความกว้าง/ความสูงแบบตายตัวที่ทำให้เกิด `RenderFlex overflow` บนจอเล็กหรือเมื่อเปิดโหมดขยายฟอนต์ระบบ

---

## 6. UI / UX & Design References

### 6.1 แนวคิดการออกแบบ (Light Mode Default & High Clarity)

* **Light Mode เป็นค่าเริ่มต้น:** เน้นพื้นหลังสว่างสะอาดตา อ่านง่ายชัดเจนทั้งกลางแจ้งและในรถ มีความเปรียบต่าง (Contrast Ratio) ของข้อความหลักไม่ต่ำกว่ามาตรฐาน WCAG AA
* **Zero-Friction / 30-Second Rule:** ปุ่มกดหลักสูงไม่น้อยกว่า `52–56 dp`, ช่องกรอกตัวเลขเรียกคีย์บอร์ดตัวเลข (`TextInputType.numberWithOptions(decimal: true)`), ใช้ **1-Tap Chips** แทน Dropdown
* **Tabular Numbers:** ตัวเลขจับเวลา ระยะทาง และพิกัดต้องใช้ `FontFeature.tabularFigures()` เพื่อไม่ให้ตัวเลขกระตุกซ้าย–ขวา

### 6.2 ชุดสีหลัก (Light Mode — สอดคล้องกับโลโก้ EVSense)

| องค์ประกอบ | รหัสสี (Hex) | การใช้งาน |
| :--- | :--- | :--- |
| **Background หลัก** | `#F8FAFC` (Slate 50) | พื้นหลังทุกหน้าจอ สบายตาไม่ขาวจ้าเกินไป |
| **Card / Surface** | `#FFFFFF` (Pure White) | การ์ดกรอกข้อมูลและการ์ดประวัติ (มีเส้นขอบ `#E2E8F0` บางๆ) |
| **Text Primary** | `#0F172A` (Deep Navy) | หัวข้อ ตัวเลขสำคัญ และข้อความหลัก |
| **Text Secondary** | `#475569` (Slate 600) | คำอธิบายรองและป้ายกำกับ |
| **Primary Accent** | `#059669` (Emerald 600) | ปุ่มเริ่มทริป, สถานะ GPS พร้อม, สถานะส่งออกแล้ว |
| **Secondary Accent** | `#0284C7` (Sky/Cyan 600) | ชิปที่ถูกเลือก, ปุ่มถ่ายรูป, ปุ่มแชร์ ZIP |
| **Warning** | `#D97706` (Amber 600) | แจ้งเตือน GPS ยังไม่นิ่ง, ทริปสั้นกว่า 15 กม., รอส่ง |
| **Danger / Stop** | `#DC2626` (Red 600) | ปุ่มหยุดบันทึกทริป, ข้อผิดพลาดการกรอกข้อมูล |

* **ฟอนต์ (Bundled Local Assets):** แนบไฟล์ `.ttf` ของ `Prompt` หรือ `Noto Sans Thai` ไว้ใน `assets/fonts/` เพื่อทำงานแบบ Offline 100%

### 6.3 ข้อกำหนด Responsive Design (ชัดเจนทุกขนาดจอ Android)

ใช้เครื่องมือมาตรฐานของ Flutter (`LayoutBuilder`, `MediaQuery`, `SafeArea`, `ConstrainedBox`, `Wrap`) **ไม่ใช้** `flutter_screenutil`:

* **Breakpoints:**
  * **Compact (`width < 360 dp`):** มือถือจอเล็ก — ลด Padding ข้างเหลือ `12 dp`, จัดปุ่มเป็นแนวตั้งเต็มความกว้าง, ใช้ `Wrap` สำหรับ 1-Tap Chips เพื่อไม่ให้ล้นขอบ
  * **Standard (`360 dp <= width < 600 dp`):** มือถือทั่วไป — Padding `16 dp`, การ์ดกรอกค่าเรียง 2 คอลัมน์ได้ในแถวสั้นๆ (เช่น `% แบต` คู่กับ `เลขไมล์`)
  * **Expanded / Landscape (`width >= 600 dp`):** แท็บเล็ตหรือวางมือถือแนวนอนบนแท่นรถ — จำกัดความกว้างฟอร์มตรงกลางด้วย `ConstrainedBox(maxWidth: 640)` และหน้า Recording HUD ปรับเป็น Layout ซ้าย–ขวา (เวลาอยู่ซ้าย ระยะทางอยู่ขวา)
* **Keyboard & Text Scaling Safe:**
  * ทุกหน้าที่มีช่องกรอกข้อมูลต้องครอบด้วย `SafeArea` + `SingleChildScrollView` เพื่อไม่ให้คีย์บอร์ดบังปุ่มกด
  * รองรับการขยายฟอนต์ของระบบ Android (`TextScaler`) โดยห้ามล็อก `height` ของปุ่มหรือการ์ดแบบตายตัว ให้ใช้ `minHeight` และ `Flexible`/`Expanded` เสมอ

### 6.4 ผัง 5 หน้าจอหลัก

1. **Permission & Battery Guard Screen:** เช็กลิสต์ 3 สิทธิ์บังคับ (Location แบบ 2 ขั้นตอน, Notification, Battery) + การ์ดคู่มือปลดล็อกแบตเตอรี่แยกตามยี่ห้อ Android
2. **Home / Pre-Trip Screen:** แถบสลับผู้ขับและรุ่นรถ + การ์ดสถานะ GPS Readiness + ฟอร์ม `% แบตเริ่มต้น` และ `เลขไมล์เริ่มต้น` + ปุ่มถ่ายรูปหน้าปัด (Optional) + ปุ่มสีเขียวขนาดใหญ่ **`เริ่มบันทึกทริป`**
3. **Live Recording HUD Screen:** แถบสถานะกำลังอัด + ตัวเลขเวลาและระยะทาง GPS ขนาดใหญ่ + จำนวนจุดที่เซฟลง SQLite + ปุ่มสีแดง **`กดค้าง 2 วินาที เพื่อจบทริป`**
4. **End-Trip Form Screen:** แถบอ้างอิงค่าเริ่มต้น + ช่อง `% แบตปลายทาง`, `เลขไมล์ปลายทาง`, `Dashboard kWh/100km (Optional)` + ปุ่มถ่ายรูป (Optional) + กล่อง 1-Tap Chips (`1 | 2 | 3 | 4 | 5+`) + ปุ่ม **`บันทึกทริป`**
5. **History & Export Screen:** แถบสรุปความคืบหน้า (`X / 60 ทริป`) + รายการการ์ดทริปพร้อมปุ่ม **`แชร์ ZIP`** และหน้าดู/แก้ไขรายละเอียดทริป

---

## 7. แผนแบ่งเฟส / ลำดับความสำคัญ และโครงสร้างโฟลเดอร์ (Phased Plan)

### 7.1 โครงสร้างโฟลเดอร์โปรเจค (`evsense`)

```text
assets/
└── fonts/                             # Prompt หรือ Noto Sans Thai (.ttf) สำหรับ Offline 100%
lib/
├── main.dart
├── app.dart                           # MaterialApp.router + Light Theme + Responsive Defaults
├── core/
│   ├── constants/                     # สี, Breakpoints, Default Vehicle (OMODA C5 EV 2026 MAX+)
│   ├── database/                      # DatabaseHelper (SQLite WAL via rawQuery), Migrations, DAOs
│   ├── router/                        # go_router config
│   ├── sensors/                       # Foreground Task Handler, GPS + UserAccel (Gyro-Safe) Service
│   ├── utils/                         # Timezone/UTC, Image Compressor, ZIP Packager, Validators
│   └── widgets/                       # ResponsiveScaffold, HoldToStopButton, StatusBadge
└── features/
    ├── permissions/                   # Permission Guard (2-step Location) & OEM Battery Guide UI
    ├── profile/                       # Driver & Vehicle Selector (Riverpod Notifier)
    ├── trip_logger/                   # Pre-Trip, Recording HUD, End-Trip, Crash Recovery
    └── trip_history/                  # History List, Trip Detail/Edit, ZIP Share
```

### 7.2 แผนพัฒนาและเกณฑ์ผ่าน 5 เฟส (รวม \~7–10 วัน)

| เฟส | ระยะเวลา | งานที่ต้องทำ | เกณฑ์ผ่าน (Acceptance Criteria) |
| :--- | :--- | :--- | :--- |
| **Phase 0: Project Setup** | วันที่ 1 | สร้างโปรเจค `com.evsense.app`, แนบฟอนต์ใน `assets/fonts/`, ตั้งค่า `AndroidManifest.xml`, `pubspec.yaml`, Light Theme, `go_router` และ SQLite Schema (`onConfigure` + `rawQuery` WAL) + Seed ข้อมูล `OMODA C5 EV 2026 MAX+` | Build Debug APK ลงเครื่อง Android จริงได้โดยไม่ Error และสร้างฐานข้อมูล `evsense.db` สำเร็จโดยไม่ต่อเน็ต |
| **Phase 1: Core Telemetry Engine** | วันที่ 2–3 | เขียน Foreground Service, GPS + `UserAccelerometer` (`1 Hz` พร้อม Gyro-Safe Fallback), SQLite Batch Insert (ทุก 5 วินาที), Idle Alert และ Crash Recovery | ทดสอบขับจริง 30 นาทีแบบ **ล็อกหน้าจอ + เปิด Google Maps ซ้อน**: พิกัดไม่ขาดช่วง, ทดสอบ Force Kill แล้วเปิดแอปใหม่ต้องกู้ทริปเดิมได้ |
| **Phase 2: Light UI, Responsive & Forms** | วันที่ 4–5 | สร้างหน้า Permission Guard (2-Step Location + คู่มือยี่ห้อ Android), Pre-Trip, Recording HUD, End-Trip (1-Tap Chips `1\|2\|3\|4\|5+` + Optional Camera + Validation & Auto `quality_flag`) | ทดสอบบนจอเล็ก (`360dp`), แนวนอน และเปิดฟอนต์ใหญ่ ไม่มี Overflow; กดเริ่ม–จบทริปจริงใช้เวลาไม่เกิน 30 วินาที |
| **Phase 3: History, ZIP Export & Python QC** | วันที่ 6–7 | สร้างหน้า History, แก้ไขค่าหน้าปัดย้อนหลัง, แพ็ก ZIP (`trip_meta.json` มี `start_photo_file`/`end_photo_file`) + Share Sheet และเขียนสคริปต์ Python QC (ตรวจ CSV + ดึง Open-Meteo Forecast/Archive & Elevation) | แชร์ไฟล์ `.zip` เข้า LINE ได้สมบูรณ์ และสคริปต์ Python อ่าน `trip_meta.json` + `telemetry.csv` พร้อมเติมอุณหภูมิและความชันได้อัตโนมัติทั้งทริปใหม่และทริปเก่า |
| **Phase 4: Owner Beta & Helper Rollout** | วันที่ 8–10+ | เจ้าของโปรเจคทดลองเก็บเอง 5 ทริปแรกเพื่อจับบั๊ก จากนั้น Build Release APK แจกผู้ช่วยพร้อมคู่มือ 1 หน้า และตรวจคุณภาพข้อมูลทุก 2–3 วัน | เก็บสะสมครบ 60–100 ทริปคุณภาพ (`VALID`) พร้อมเข้าสู่ขั้นตอนเทรนโมเดล ML และต่อยอดสู่ EVSense Full App |

---