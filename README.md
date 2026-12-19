# EVSense (EVSense TH)

> **Application for Electric Vehicle Energy Tracking and Consumption Prediction**  
> Status: `In Progress` — Senior Project (Computer Science, RMUTT)

## Overview

**EVSense** is an Android mobile application (built with **Flutter**) paired with a **FastAPI** backend and **Machine Learning** pipeline designed to track and predict electric vehicle (EV) energy consumption in Thailand **without relying on OEM APIs or OBD-II hardware**.

- **Case Study Vehicle:** OMODA C5 EV (2026) — 100% BEV Compact SUV
- **Core Approach:** Offline-first smartphone sensor logging (GPS, speed, acceleration) combined with external weather/elevation context and **Transfer Learning / Domain Adaptation** to calibrate consumption predictions ($\text{kWh/100km}$ and Virtual $\text{SoC}$).

## System Architecture

1. **Mobile App (Flutter + SQLite — Offline-First):**
   - Vehicle spec setup (model, battery capacity in kWh, factory range)
   - Per-second GPS & smartphone sensor logging with noise filtering
   - Virtual Battery State ($\text{SoC}$) tracking with manual **Quick Sync** calibration
   - Trip summaries and daily/monthly/yearly energy dashboards
2. **Backend & Context Enrichment (FastAPI):**
   - External weather & temperature data via **Open-Meteo API**
   - Road grade / elevation data via **Open-Elevation API**
   - ML inference endpoint & feature importance analysis (**SHAP**)
3. **Machine Learning (Transfer Learning & Domain Adaptation):**
   - **Source Domain:** Public real-driving EV dataset ([IEEE DataPort — Battery and Heating Data in Real Driving Cycles](https://ieee-dataport.org/open-access/battery-and-heating-data-real-driving-cycles))
   - **Target Domain:** Real-world driving data from OMODA C5 EV (2026) in Thailand with trip-level dashboard ground truth
   - **Evaluation Metrics:** MAE, RMSE, MAPE, and $R^2$ compared against factory NEDC figures

## Tech Stack

- **Mobile:** Flutter, Dart, SQLite
- **Backend:** Python, FastAPI
- **Machine Learning:** XGBoost / LightGBM, Scikit-learn, SHAP
- **External APIs:** Open-Meteo API, Open-Elevation API

## Project Structure

```text
Project-EVSense/
├── GEMINI.md       # Project handoff context and technical notes
├── Proposal/       # Senior project proposal documents
├── mobile/         # (Planned) Flutter Android application
├── backend/        # (Planned) FastAPI server & ML inference API
└── ml/             # (Planned) Data preprocessing & Transfer Learning notebooks
```

## Authors

- **Jirameth Juikumjorn** — Computer Science, RMUTT
- **Siwakorn Iamthongkham** — Computer Science, RMUTT
