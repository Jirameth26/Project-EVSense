# EVSense ⚡

**EVSense** คือระบบติดตามการใช้พลังงานและทำนายระยะทาง/พลังงานของรถยนต์ไฟฟ้า (EV) ด้วย Machine Learning โดยอ้างอิงจากพฤติกรรมการขับขี่จริง สภาพอากาศ และความชันของเส้นทาง  
*(EVSense is an ML-powered electric vehicle energy tracking and consumption prediction system built around real-world driving data, weather, and route elevation.)*

---

## 📊 ความคืบหน้า & บอร์ดติดตามงาน (Status & Project Board)
สามารถดูสถานะงานล่าสุด **GitHub Projects**:
* 👉 **[เปิดบอร์ด EVSense Project Board](https://github.com/users/Jirameth26/projects/1)**

*(Track live progress on our GitHub Projects board above.)*

---

## ภาพรวมโปรเจกต์

### เป้าหมายของโปรเจกต์
สร้างแอปพลิเคชันสำหรับคนใช้รถ EV ที่เน้นการใช้งานแบบ **อัตโนมัติ (Zero-Effort)** เพื่อ:
1. **ติดตามและสรุปการใช้พลังงานประจำวัน** (ค่าไฟประมาณการ, ระยะทาง, `kWh`, และแนวโน้มการกินไฟ)
2. **ช่วยวางแผนก่อนออกเดินทาง** ทำนาย `% แบตปลายทาง`, `พลังงานที่ใช้ (kWh)`, และ `ค่าไฟประมาณการ (฿)` จากสภาพอากาศและความชันของเส้นทางจริง

### ขอบเขตและแนวทางเบื้องต้น (Tentative Concept)
* **แอปเก็บข้อมูล (`EVSense_Logger`):** ใช้เก็บข้อมูลทริปจริง (Ground Truth) เพื่อนำไปเทรนโมเดล ML (เป้าหมาย 100 ทริป) มีระบบตรวจเช็กความผิดปกติ Odometer vs. GPS, แท็ก `CHARGED_MID_TRIP`, และ Export เป็น Excel
* **แอปหลัก (`EVSense`):** แนวทางเบื้องต้นวางโครงไว้ 2 แท็บหลัก คือ **หน้าภาพรวม** (สรุปพลังงานและทริปอัตโนมัติแบบ Apple Health) และ **หน้าวางแผน** (เลือกปลายทาง + ทำนายพลังงานก่อนออกรถ) *(หน้าตา UI สุดท้ายและการแบ่งหน้าที่ในทีมอยู่ที่ไอแก่เลือก)*

### Tech Stack ที่วางแผนไว้
* **Mobile App (Client & Logger):** Flutter / Dart (Android)
* **Backend API:** Python (FastAPI)
* **Machine Learning:** XGBoost / LightGBM / Random Forest (ประเมินด้วย MAE / RMSE + Physics-informed fallback)
* **External APIs:** Open-Meteo (สภาพอากาศ/ความชัน), OSRM (เส้นทางและระยะทาง)
* **Project Management:** GitHub Projects (Kanban Board)

---

## Project Overview

### Objective
To build a **zero-effort** application for electric vehicle (EV) owners that:
1. **Tracks and summarizes daily energy consumption** (estimated electricity cost, distance, `kWh` used, and efficiency trends).
2. **Assists with pre-trip planning** by predicting remaining battery percentage (`% SoC`), energy required (`kWh`), and estimated cost (`฿`) based on real-world weather and route elevation.

### Scope & Tentative Concept
* **Data Collection App (`EVSense_Logger`):** Built to gather real-world ground-truth trip data toward a 100-trip training dataset. Includes odometer-vs.-GPS anomaly detection, `CHARGED_MID_TRIP` tagging, and Excel export.
* **Main Application (`EVSense`):** Tentatively structured around two primary tabs—an **Overview** tab (Apple Health-style automatic daily energy and trip summary) and a **Plan** tab (destination selection with pre-trip energy prediction). *(Final UI/UX design and two-member role allocation are currently being finalized on GitHub Projects.)*

### Planned Tech Stack
* **Mobile App (Client & Logger):** Flutter / Dart (Android)
* **Backend API:** Python (FastAPI)
* **Machine Learning:** XGBoost / LightGBM / Random Forest (evaluated via MAE / RMSE with physics-informed fallback bounds)
* **External APIs:** Open-Meteo (weather & elevation), OSRM (routing & distance)
* **Project Management:** GitHub Projects (Kanban Board)
