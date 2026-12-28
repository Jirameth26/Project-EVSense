#!/usr/bin/env python3
"""EVSense QC & Enrichment Pipeline (Chapter 2 / Phase 3).

Reads raw export ZIP archives from ``data/raw/``, performs distance-based QC
(avoiding target-based selection bias), enriches each trip with:
  1. Open-Meteo Historical Forecast API (single source for weather, no hvac_delta_t)
  2. Open-Meteo Elevation API with Unified 250m Resampling (chunked <= 100 pts)
  3. OSRM Driving Route API (with furthest-point via-point for loop trips)

Caches external API responses per ``trip_id`` in ``data/cache/<trip_id>.json``
for fast, idempotent re-runs, and writes:
  - ``data/processed/qc_report.csv``   (all deduplicated trips)
  - ``data/processed/ml_dataset.csv``  (trainable trips for Model A & Model B)
"""

from __future__ import annotations

import argparse
import io
import json
import logging
import math
import time
import zipfile
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

import numpy as np
import pandas as pd
import requests

# ---------------------------------------------------------------------------
# Constants (Locked Spec — EVSense_Bible.md v3.0)
# ---------------------------------------------------------------------------
DEFAULT_BATTERY_KWH = 50.6
DEFAULT_TZ_OFFSET_MIN = 420  # Asia/Bangkok (+07:00)

SOC_MIN_ODO_KM = 20.0
DASH_MIN_ODO_KM = 10.0
MIN_POINT_COUNT = 60
CLEAN_ACCURACY_MAX_M = 20.0
IDLE_SPEED_THRESHOLD_MS = 0.278  # ~1.0 km/h
OSRM_MISMATCH_PCT_THRESHOLD = 20.0
LOOP_TRIP_HAVERSINE_KM = 1.0

ELEV_RESAMPLE_STEP_M = 250.0
ELEV_CHUNK_MAX_PTS = 100
ELEV_SMOOTH_THRESHOLD_M = 2.0

ROUTE_CLUSTER_RADIUS_KM = 1.0
DRIVER_ROLLING_WINDOW = 14

OPEN_METEO_WEATHER_URL = "https://historical-forecast-api.open-meteo.com/v1/forecast"
OPEN_METEO_ELEVATION_URL = "https://api.open-meteo.com/v1/elevation"
OSRM_ROUTE_URL = "https://router.project-osrm.org/route/v1/driving"

HTTP_TIMEOUT_SEC = 15
HTTP_MAX_RETRIES = 2
HTTP_RETRY_BACKOFF_SEC = 1.5

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    datefmt="%H:%M:%S",
)
logger = logging.getLogger("evsense_qc")


# ---------------------------------------------------------------------------
# Geospatial & Unified Elevation Resampling (Shared Logic with Backend)
# ---------------------------------------------------------------------------
def haversine_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    """Great-circle distance between two WGS84 points in meters."""
    r = 6_371_000.0
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    dphi = math.radians(lat2 - lat1)
    dlambda = math.radians(lon2 - lon1)
    a = (
        math.sin(dphi / 2.0) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(dlambda / 2.0) ** 2
    )
    return 2.0 * r * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))


def haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    return haversine_m(lat1, lon1, lat2, lon2) / 1000.0


def resample_points_by_distance(
    points: list[tuple[float, float]],
    step_m: float = ELEV_RESAMPLE_STEP_M,
) -> list[tuple[float, float]]:
    """Unified distance-based resampling every ``step_m`` meters along a path.

    Always includes the first and last point. Intended to be identical between
    ``scripts/evsense_qc.py`` and the FastAPI backend to prevent Train-Serve Skew.
    """
    if len(points) <= 1:
        return list(points)

    resampled: list[tuple[float, float]] = [points[0]]
    dist_since_last = 0.0

    for idx in range(len(points) - 1):
        lat1, lon1 = points[idx]
        lat2, lon2 = points[idx + 1]
        seg_len = haversine_m(lat1, lon1, lat2, lon2)
        if seg_len <= 0.0:
            continue

        remaining_in_seg = seg_len
        cur_lat, cur_lon = lat1, lon1

        while dist_since_last + remaining_in_seg >= step_m:
            needed = step_m - dist_since_last
            frac = needed / remaining_in_seg
            next_lat = cur_lat + frac * (lat2 - cur_lat)
            next_lon = cur_lon + frac * (lon2 - cur_lon)
            resampled.append((round(next_lat, 6), round(next_lon, 6)))
            cur_lat, cur_lon = next_lat, next_lon
            remaining_in_seg -= needed
            dist_since_last = 0.0

        dist_since_last += remaining_in_seg

    last_pt = (round(points[-1][0], 6), round(points[-1][1], 6))
    if haversine_m(resampled[-1][0], resampled[-1][1], last_pt[0], last_pt[1]) > 1.0:
        resampled.append(last_pt)

    return resampled


def compute_smoothed_elevation_gain_loss(
    elevations: list[float],
    threshold_m: float = ELEV_SMOOTH_THRESHOLD_M,
) -> tuple[float, float]:
    """Compute cumulative elevation gain & loss ignoring jitter < ``threshold_m``."""
    if len(elevations) < 2:
        return 0.0, 0.0

    gain = 0.0
    loss = 0.0
    anchor = elevations[0]

    for elev in elevations[1:]:
        diff = elev - anchor
        if diff >= threshold_m:
            gain += diff
            anchor = elev
        elif diff <= -threshold_m:
            loss += -diff
            anchor = elev

    return round(gain, 2), round(loss, 2)


# ---------------------------------------------------------------------------
# HTTP Helper & External API Fetchers
# ---------------------------------------------------------------------------
def _http_get_json(
    session: requests.Session,
    url: str,
    params: dict[str, Any] | None = None,
) -> dict[str, Any]:
    last_exc: Exception | None = None
    for attempt in range(HTTP_MAX_RETRIES + 1):
        try:
            resp = session.get(url, params=params, timeout=HTTP_TIMEOUT_SEC)
            resp.raise_for_status()
            return resp.json()
        except Exception as exc:  # noqa: BLE001
            last_exc = exc
            if attempt < HTTP_MAX_RETRIES:
                time.sleep(HTTP_RETRY_BACKOFF_SEC * (attempt + 1))
    assert last_exc is not None
    raise last_exc


def fetch_weather_historical_forecast(
    session: requests.Session,
    lat: float,
    lon: float,
    start_dt_utc: datetime,
    end_dt_utc: datetime,
) -> dict[str, Any]:
    """Fetch hourly weather from Open-Meteo Historical Forecast API (single source)."""
    start_date = start_dt_utc.strftime("%Y-%m-%d")
    end_date = end_dt_utc.strftime("%Y-%m-%d")
    params = {
        "latitude": round(lat, 5),
        "longitude": round(lon, 5),
        "start_date": start_date,
        "end_date": end_date,
        "hourly": "temperature_2m,relative_humidity_2m,rain,wind_speed_10m",
        "wind_speed_unit": "kmh",
        "timezone": "UTC",
    }
    try:
        data = _http_get_json(session, OPEN_METEO_WEATHER_URL, params=params)
        hourly = data.get("hourly") or {}
        times = hourly.get("time") or []
        temps = hourly.get("temperature_2m") or []
        hums = hourly.get("relative_humidity_2m") or []
        rains = hourly.get("rain") or []
        winds = hourly.get("wind_speed_10m") or []

        if not times:
            raise ValueError("Empty hourly weather response")

        start_floor = start_dt_utc.replace(minute=0, second=0, microsecond=0)
        end_ceil = end_dt_utc.replace(minute=0, second=0, microsecond=0)
        if end_dt_utc > end_ceil:
            end_ceil += timedelta(hours=1)

        matched_indices: list[int] = []
        for idx, t_str in enumerate(times):
            dt = datetime.fromisoformat(t_str).replace(tzinfo=timezone.utc)
            if start_floor <= dt <= end_ceil:
                matched_indices.append(idx)

        if not matched_indices:
            # Fallback to nearest hour if trip falls slightly outside
            mid_dt = start_dt_utc + (end_dt_utc - start_dt_utc) / 2
            best_idx = min(
                range(len(times)),
                key=lambda i: abs(
                    (
                        datetime.fromisoformat(times[i]).replace(tzinfo=timezone.utc)
                        - mid_dt
                    ).total_seconds()
                ),
            )
            matched_indices = [best_idx]

        def _mean_at(arr: list[Any]) -> float | None:
            vals = [float(arr[i]) for i in matched_indices if i < len(arr) and arr[i] is not None]
            return round(float(np.mean(vals)), 3) if vals else None

        temp_c = _mean_at(temps)
        humidity_pct = _mean_at(hums)
        rain_mm = _mean_at(rains)
        wind_speed_kmh = _mean_at(winds)

        if temp_c is None:
            raise ValueError("temperature_2m missing in matched hours")

        return {
            "status": "OK",
            "temp_c": temp_c,
            "humidity_pct": humidity_pct,
            "rain_mm": rain_mm if rain_mm is not None else 0.0,
            "wind_speed_kmh": wind_speed_kmh,
            "source": "open-meteo-historical-forecast",
            "error": None,
        }
    except Exception as exc:  # noqa: BLE001
        logger.warning("Weather API fallback: %s", exc)
        return {
            "status": "FALLBACK",
            "temp_c": None,
            "humidity_pct": None,
            "rain_mm": None,
            "wind_speed_kmh": None,
            "source": "open-meteo-historical-forecast",
            "error": str(exc),
        }


def fetch_elevation_unified(
    session: requests.Session,
    points: list[tuple[float, float]],
    step_m: float = ELEV_RESAMPLE_STEP_M,
) -> dict[str, Any]:
    """Resample points every 250m, query Open-Meteo Elevation in chunks <= 100 pts."""
    if len(points) < 2:
        return {
            "status": "FALLBACK",
            "elev_gain_m": None,
            "elev_loss_m": None,
            "resampled_points": len(points),
            "error": "Insufficient GPS points for elevation",
        }

    resampled = resample_points_by_distance(points, step_m=step_m)
    elevations: list[float] = []

    try:
        for start in range(0, len(resampled), ELEV_CHUNK_MAX_PTS):
            chunk = resampled[start : start + ELEV_CHUNK_MAX_PTS]
            lats = ",".join(f"{pt[0]:.6f}" for pt in chunk)
            lons = ",".join(f"{pt[1]:.6f}" for pt in chunk)
            data = _http_get_json(
                session,
                OPEN_METEO_ELEVATION_URL,
                params={"latitude": lats, "longitude": lons},
            )
            chunk_elevs = data.get("elevation")
            if not isinstance(chunk_elevs, list) or len(chunk_elevs) != len(chunk):
                raise ValueError("Unexpected elevation payload length")
            elevations.extend(float(v) for v in chunk_elevs)

        gain_m, loss_m = compute_smoothed_elevation_gain_loss(elevations)
        return {
            "status": "OK",
            "elev_gain_m": gain_m,
            "elev_loss_m": loss_m,
            "resampled_points": len(resampled),
            "error": None,
        }
    except Exception as exc:  # noqa: BLE001
        logger.warning("Elevation API fallback: %s", exc)
        return {
            "status": "FALLBACK",
            "elev_gain_m": None,
            "elev_loss_m": None,
            "resampled_points": len(resampled),
            "error": str(exc),
        }


def fetch_osrm_route(
    session: requests.Session,
    start_pt: tuple[float, float],
    end_pt: tuple[float, float],
    is_loop_trip: bool,
    furthest_pt: tuple[float, float] | None = None,
) -> dict[str, Any]:
    """Query OSRM driving route distance & duration (lon,lat order)."""
    coords_list = [start_pt]
    used_via = False
    if is_loop_trip and furthest_pt is not None:
        coords_list.append(furthest_pt)
        used_via = True
    coords_list.append(end_pt)

    coord_str = ";".join(f"{lon:.6f},{lat:.6f}" for lat, lon in coords_list)
    url = f"{OSRM_ROUTE_URL}/{coord_str}"
    try:
        data = _http_get_json(session, url, params={"overview": "false"})
        routes = data.get("routes") or []
        if data.get("code") != "Ok" or not routes:
            raise ValueError(f"OSRM error code={data.get('code')}")

        route = routes[0]
        dist_km = round(float(route["distance"]) / 1000.0, 3)
        dur_min = round(float(route["duration"]) / 60.0, 2)
        exp_speed = round(dist_km / (dur_min / 60.0), 2) if dur_min > 0 else None

        return {
            "status": "OK",
            "route_distance_km": dist_km,
            "osrm_duration_min": dur_min,
            "route_expected_speed_kmh": exp_speed,
            "used_loop_via_point": used_via,
            "error": None,
        }
    except Exception as exc:  # noqa: BLE001
        logger.warning("OSRM API fallback: %s", exc)
        return {
            "status": "FALLBACK",
            "route_distance_km": None,
            "osrm_duration_min": None,
            "route_expected_speed_kmh": None,
            "used_loop_via_point": used_via,
            "error": str(exc),
        }


# ---------------------------------------------------------------------------
# Parsing, Clustering & QC Helpers
# ---------------------------------------------------------------------------
def _to_float(val: Any) -> float | None:
    if val is None or (isinstance(val, float) and math.isnan(val)):
        return None
    if pd.isna(val):
        return None
    try:
        f = float(val)
        return f if math.isfinite(f) else None
    except (TypeError, ValueError):
        return None


def _to_int(val: Any) -> int | None:
    f = _to_float(val)
    return int(round(f)) if f is not None else None


def _parse_utc_iso(ts: Any) -> datetime | None:
    if ts is None or pd.isna(ts):
        return None
    s = str(ts).strip()
    if not s:
        return None
    if s.endswith("Z"):
        s = s[:-1] + "+00:00"
    try:
        dt = datetime.fromisoformat(s)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.astimezone(timezone.utc)
    except ValueError:
        return None


def _zip_export_sort_key(zpath: Path) -> tuple[float, str]:
    """Return chronological sort key using ``trips_summary.csv`` ZIP timestamp (fallback: file mtime)."""
    try:
        with zipfile.ZipFile(zpath, "r") as zf:
            if "trips_summary.csv" in zf.namelist():
                dt_tuple = zf.getinfo("trips_summary.csv").date_time
                ts = datetime(*dt_tuple, tzinfo=timezone.utc).timestamp()
                return (ts, zpath.name)
    except Exception:  # noqa: BLE001
        pass
    return (zpath.stat().st_mtime, zpath.name)


def load_and_deduplicate_zips(
    raw_dir: Path,
) -> tuple[list[dict[str, Any]], dict[str, pd.DataFrame]]:
    """Scan all ``*.zip`` in ``raw_dir`` sorted chronologically by internal ZIP timestamp and deduplicate by ``trip_id``."""
    zip_files = sorted(raw_dir.glob("*.zip"), key=_zip_export_sort_key)
    if not zip_files:
        return [], {}

    trips_by_id: dict[str, dict[str, Any]] = {}
    telemetry_by_id: dict[str, pd.DataFrame] = {}

    for zpath in zip_files:
        logger.info("Reading ZIP: %s", zpath.name)
        with zipfile.ZipFile(zpath, "r") as zf:
            names = set(zf.namelist())
            if "trips_summary.csv" not in names:
                logger.warning("Skipping %s: missing trips_summary.csv", zpath.name)
                continue

            with zf.open("trips_summary.csv") as f:
                summary_df = pd.read_csv(
                    io.TextIOWrapper(f, encoding="utf-8-sig"),
                    dtype={"trip_id": str, "driver_id": str, "vehicle_id": str},
                )

            for _, row in summary_df.iterrows():
                trip_id = str(row.get("trip_id", "")).strip()
                if not trip_id or trip_id.lower() == "nan":
                    continue

                record = row.to_dict()
                record["source_zip"] = zpath.name

                if trip_id in trips_by_id:
                    prev = trips_by_id[trip_id]
                    prev_dev = str(prev.get("device_model", "")).strip()
                    new_dev = str(record.get("device_model", "")).strip()
                    prev_drv = str(prev.get("driver_id", "")).strip()
                    new_drv = str(record.get("driver_id", "")).strip()
                    if prev_dev != new_dev or prev_drv != new_drv:
                        logger.warning(
                            "Duplicate trip_id=%s with differing metadata! "
                            "prev=(device=%s, driver=%s, zip=%s) vs new=(device=%s, driver=%s, zip=%s)",
                            trip_id,
                            prev_dev,
                            prev_drv,
                            prev.get("source_zip"),
                            new_dev,
                            new_drv,
                            zpath.name,
                        )

                trips_by_id[trip_id] = record

                tel_member = f"telemetry/trip_{trip_id}.csv"
                if tel_member in names:
                    with zf.open(tel_member) as tf:
                        tel_df = pd.read_csv(io.TextIOWrapper(tf, encoding="utf-8-sig"))
                    telemetry_by_id[trip_id] = tel_df
                elif trip_id not in telemetry_by_id:
                    telemetry_by_id[trip_id] = pd.DataFrame()

    return list(trips_by_id.values()), telemetry_by_id


def assign_route_clusters(
    records: list[dict[str, Any]],
    radius_km: float = ROUTE_CLUSTER_RADIUS_KM,
) -> None:
    """Assign ``route_cluster_id`` (``R01``, ``R02``, ...) by clustering endpoints within ``radius_km``.

    Uses canonical unordered endpoint pairs so A->B and B->A share the same corridor
    cluster (preventing route leakage across GroupKFold/LOGO splits).
    """
    endpoint_centroids: list[tuple[float, float]] = []

    def _get_endpoint_id(lat: float | None, lon: float | None) -> int | None:
        if lat is None or lon is None:
            return None
        for idx, (clat, clon) in enumerate(endpoint_centroids):
            if haversine_km(lat, lon, clat, clon) <= radius_km:
                return idx
        endpoint_centroids.append((lat, lon))
        return len(endpoint_centroids) - 1

    pair_to_cluster: dict[tuple[int, int], str] = {}

    for rec in records:
        s_id = _get_endpoint_id(rec.get("_start_lat"), rec.get("_start_lon"))
        e_id = _get_endpoint_id(rec.get("_end_lat"), rec.get("_end_lon"))
        if s_id is None or e_id is None:
            rec["route_cluster_id"] = "R_UNKNOWN"
            continue

        if rec.get("is_loop_trip"):
            f_id = _get_endpoint_id(rec.get("_furthest_lat"), rec.get("_furthest_lon"))
            key = (min(s_id, f_id if f_id is not None else s_id), max(s_id, f_id if f_id is not None else s_id))
        else:
            key = (min(s_id, e_id), max(s_id, e_id))

        if key not in pair_to_cluster:
            pair_to_cluster[key] = f"R{len(pair_to_cluster) + 1:02d}"
        rec["route_cluster_id"] = pair_to_cluster[key]


def analyze_telemetry(tel_df: pd.DataFrame) -> dict[str, Any]:
    """Compute raw telemetry QC stats and cleaned Post-trip features."""
    if tel_df is None or tel_df.empty:
        return {
            "point_count_actual": 0,
            "clean_point_count": 0,
            "max_gap_sec": None,
            "gap_over_3s_count": 0,
            "low_acc_ratio": None,
            "accel_valid_ratio": None,
            "avg_speed_kmh": None,
            "max_speed_kmh": None,
            "idle_ratio": None,
            "accel_mag_rms_mean": None,
            "clean_points": [],
            "start_pt": None,
            "end_pt": None,
            "furthest_pt": None,
            "telemetry_duration_min": None,
        }

    df = tel_df.copy()
    for col in ("timestamp_utc_ms", "lat", "lon", "speed_ms", "accuracy_m", "accel_mag_rms"):
        if col in df.columns:
            df[col] = pd.to_numeric(df[col], errors="coerce")

    if "timestamp_utc_ms" in df.columns:
        df = df.sort_values("timestamp_utc_ms", kind="mergesort").reset_index(drop=True)

    n_actual = len(df)

    # Time gap metrics
    max_gap_sec = 0.0
    gap_over_3s_count = 0
    telemetry_duration_min: float | None = None
    if "timestamp_utc_ms" in df.columns and df["timestamp_utc_ms"].notna().sum() >= 2:
        ts = df["timestamp_utc_ms"].dropna()
        diffs = ts.diff().dropna() / 1000.0
        if not diffs.empty:
            max_gap_sec = round(float(diffs.max()), 2)
            gap_over_3s_count = int((diffs > 3.0).sum())
        telemetry_duration_min = round(float((ts.iloc[-1] - ts.iloc[0]) / 60_000.0), 2)

    # Accuracy & accel validity ratios
    status_series = (
        df["gps_provider_status"].astype(str).str.upper()
        if "gps_provider_status" in df.columns
        else pd.Series(["OK"] * n_actual)
    )
    has_coords = df["lat"].notna() & df["lon"].notna() if {"lat", "lon"}.issubset(df.columns) else pd.Series([False] * n_actual)
    acc_ok = (
        df["accuracy_m"].notna() & (df["accuracy_m"] <= CLEAN_ACCURACY_MAX_M)
        if "accuracy_m" in df.columns
        else pd.Series([True] * n_actual)
    )
    is_no_fix = status_series == "NO_FIX"
    is_low_acc = (~has_coords) | (~acc_ok) | (status_series == "LOW_ACCURACY") | is_no_fix

    low_acc_ratio = round(float(is_low_acc.mean()), 4) if n_actual > 0 else None
    accel_valid_ratio = (
        round(float(df["accel_mag_rms"].notna().mean()), 4)
        if "accel_mag_rms" in df.columns and n_actual > 0
        else 0.0
    )

    # Clean subset: accuracy_m <= 20.0 & valid lat/lon & not NO_FIX
    clean_mask = has_coords & acc_ok & (~is_no_fix)
    clean_df = df[clean_mask]
    clean_points = list(zip(clean_df["lat"].astype(float), clean_df["lon"].astype(float)))

    # Fallback coordinates for start/end if all points had accuracy > 20m
    coord_df = clean_df if not clean_df.empty else df[has_coords]
    start_pt: tuple[float, float] | None = None
    end_pt: tuple[float, float] | None = None
    furthest_pt: tuple[float, float] | None = None

    if not coord_df.empty:
        start_pt = (float(coord_df["lat"].iloc[0]), float(coord_df["lon"].iloc[0]))
        end_pt = (float(coord_df["lat"].iloc[-1]), float(coord_df["lon"].iloc[-1]))
        all_pts = list(zip(coord_df["lat"].astype(float), coord_df["lon"].astype(float)))
        furthest_pt = max(all_pts, key=lambda pt: haversine_m(start_pt[0], start_pt[1], pt[0], pt[1]))

    # Speed & idle metrics from clean points
    avg_speed_kmh: float | None = None
    max_speed_kmh: float | None = None
    idle_ratio: float | None = None
    if not clean_df.empty and "speed_ms" in clean_df.columns:
        valid_spd = clean_df["speed_ms"].dropna()
        valid_spd = valid_spd[valid_spd >= 0]
        if not valid_spd.empty:
            avg_speed_kmh = round(float(valid_spd.mean() * 3.6), 2)
            max_speed_kmh = round(float(valid_spd.max() * 3.6), 2)
            idle_ratio = round(float((valid_spd < IDLE_SPEED_THRESHOLD_MS).mean()), 4)

    accel_mag_rms_mean: float | None = None
    if "accel_mag_rms" in clean_df.columns and clean_df["accel_mag_rms"].notna().any():
        accel_mag_rms_mean = round(float(clean_df["accel_mag_rms"].dropna().mean()), 4)
    elif "accel_mag_rms" in df.columns and df["accel_mag_rms"].notna().any():
        accel_mag_rms_mean = round(float(df["accel_mag_rms"].dropna().mean()), 4)

    return {
        "point_count_actual": n_actual,
        "clean_point_count": len(clean_df),
        "max_gap_sec": max_gap_sec,
        "gap_over_3s_count": gap_over_3s_count,
        "low_acc_ratio": low_acc_ratio,
        "accel_valid_ratio": accel_valid_ratio,
        "avg_speed_kmh": avg_speed_kmh,
        "max_speed_kmh": max_speed_kmh,
        "idle_ratio": idle_ratio,
        "accel_mag_rms_mean": accel_mag_rms_mean,
        "clean_points": clean_points,
        "start_pt": start_pt,
        "end_pt": end_pt,
        "furthest_pt": furthest_pt,
        "telemetry_duration_min": telemetry_duration_min,
    }


def enrich_trip_with_cache(
    session: requests.Session,
    trip_id: str,
    cache_dir: Path,
    start_dt_utc: datetime | None,
    end_dt_utc: datetime | None,
    start_pt: tuple[float, float] | None,
    end_pt: tuple[float, float] | None,
    furthest_pt: tuple[float, float] | None,
    is_loop_trip: bool,
    clean_points: list[tuple[float, float]],
    no_api: bool = False,
    refresh_cache: bool = False,
    retry_fallback: bool = False,
) -> tuple[dict[str, Any], bool]:
    """Load enrichment data from ``data/cache/<trip_id>.json`` or fetch from external APIs.

    Returns ``(cache_payload, cache_hit)``.
    """
    cache_path = cache_dir / f"{trip_id}.json"
    cached: dict[str, Any] = {}
    if cache_path.exists() and not refresh_cache:
        try:
            cached = json.loads(cache_path.read_text(encoding="utf-8"))
        except Exception as exc:  # noqa: BLE001
            logger.warning("Corrupted cache for %s (%s); refetching.", trip_id, exc)
            cached = {}

    def _needs_fetch(section: str) -> bool:
        if refresh_cache or section not in cached:
            return True
        if retry_fallback and cached[section].get("status") != "OK":
            return True
        return False

    need_weather = _needs_fetch("weather")
    need_elev = _needs_fetch("elevation")
    need_osrm = _needs_fetch("osrm")

    if not (need_weather or need_elev or need_osrm):
        return cached, True

    result = dict(cached)

    # 1. Weather (Open-Meteo Historical Forecast API)
    if need_weather:
        if no_api or start_pt is None or end_pt is None or start_dt_utc is None or end_dt_utc is None:
            result["weather"] = {
                "status": "FALLBACK",
                "temp_c": None,
                "humidity_pct": None,
                "rain_mm": None,
                "wind_speed_kmh": None,
                "source": "open-meteo-historical-forecast",
                "error": "Skipped (--no-api)" if no_api else "Missing coordinates or timestamps",
            }
        else:
            mid_lat = (start_pt[0] + end_pt[0]) / 2.0
            mid_lon = (start_pt[1] + end_pt[1]) / 2.0
            result["weather"] = fetch_weather_historical_forecast(
                session, mid_lat, mid_lon, start_dt_utc, end_dt_utc
            )

    # 2. Elevation (Open-Meteo Elevation API — Unified 250m Resampling)
    if need_elev:
        if no_api or len(clean_points) < 2:
            result["elevation"] = {
                "status": "FALLBACK",
                "elev_gain_m": None,
                "elev_loss_m": None,
                "resampled_points": len(resample_points_by_distance(clean_points)),
                "error": "Skipped (--no-api)" if no_api else "Insufficient clean GPS points",
            }
        else:
            result["elevation"] = fetch_elevation_unified(session, clean_points)

    # 3. OSRM Driving Route
    if need_osrm:
        if no_api or start_pt is None or end_pt is None:
            result["osrm"] = {
                "status": "FALLBACK",
                "route_distance_km": None,
                "osrm_duration_min": None,
                "route_expected_speed_kmh": None,
                "used_loop_via_point": is_loop_trip and furthest_pt is not None,
                "error": "Skipped (--no-api)" if no_api else "Missing start/end coordinates",
            }
        else:
            result["osrm"] = fetch_osrm_route(
                session, start_pt, end_pt, is_loop_trip, furthest_pt
            )

    result["cached_at_utc"] = datetime.now(timezone.utc).isoformat()
    cache_path.write_text(json.dumps(result, indent=2, ensure_ascii=False), encoding="utf-8")
    return result, False


def compute_rolling_driver_accel(df: pd.DataFrame) -> pd.Series:
    """Compute past-only rolling mean ``accel_mag_rms_mean`` per ``driver_id`` with ``.shift(1)``.

    First trip per driver is imputed with the dataset median of actual ``accel_mag_rms_mean``.
    """
    if df.empty or "accel_mag_rms_mean" not in df.columns:
        return pd.Series(dtype=float)

    work = df[["trip_id", "driver_id", "start_time_utc", "accel_mag_rms_mean"]].copy()
    work["_sort_ts"] = pd.to_datetime(work["start_time_utc"], utc=True, errors="coerce")
    work = work.sort_values(["_sort_ts", "trip_id"], kind="mergesort")

    rolling_vals = (
        work.groupby("driver_id", dropna=False)["accel_mag_rms_mean"]
        .transform(lambda s: s.shift(1).rolling(window=DRIVER_ROLLING_WINDOW, min_periods=1).mean())
    )

    valid_accels = work["accel_mag_rms_mean"].dropna()
    global_median = float(valid_accels.median()) if not valid_accels.empty else np.nan
    rolling_vals = rolling_vals.fillna(global_median).round(4)

    return rolling_vals.reindex(df.index)


# ---------------------------------------------------------------------------
# Main Pipeline
# ---------------------------------------------------------------------------
def run_pipeline(
    raw_dir: Path,
    cache_dir: Path,
    processed_dir: Path,
    no_api: bool = False,
    refresh_cache: bool = False,
    retry_fallback: bool = False,
) -> tuple[pd.DataFrame, pd.DataFrame]:
    raw_dir.mkdir(parents=True, exist_ok=True)
    cache_dir.mkdir(parents=True, exist_ok=True)
    processed_dir.mkdir(parents=True, exist_ok=True)

    trips, telemetry_map = load_and_deduplicate_zips(raw_dir)
    if not trips:
        logger.warning("No *.zip export files found in %s", raw_dir)
        return pd.DataFrame(), pd.DataFrame()

    logger.info("Found %d unique trip(s) after deduplication.", len(trips))

    session = requests.Session()
    session.headers.update({"User-Agent": "EVSense-QC/3.0 (RMUTT Senior Project)"})

    rows: list[dict[str, Any]] = []
    cache_hits = 0

    for trip in trips:
        trip_id = str(trip["trip_id"]).strip()
        tel_df = telemetry_map.get(trip_id, pd.DataFrame())
        tel_stats = analyze_telemetry(tel_df)

        start_dt_utc = _parse_utc_iso(trip.get("start_time_utc"))
        end_dt_utc = _parse_utc_iso(trip.get("end_time_utc"))
        tz_offset_min = _to_int(trip.get("timezone_offset_min"))
        if tz_offset_min is None:
            tz_offset_min = DEFAULT_TZ_OFFSET_MIN

        hour_of_day: int | None = None
        if start_dt_utc is not None:
            local_dt = start_dt_utc + timedelta(minutes=tz_offset_min)
            hour_of_day = local_dt.hour

        battery_kwh = _to_float(trip.get("battery_kwh")) or DEFAULT_BATTERY_KWH
        start_soc = _to_float(trip.get("start_soc"))
        end_soc = _to_float(trip.get("end_soc"))
        odo_km = _to_float(trip.get("odo_distance_km"))
        gps_km = _to_float(trip.get("gps_distance_km"))
        dash_kwh_100km = _to_float(trip.get("dash_kwh_100km"))
        if dash_kwh_100km is not None and dash_kwh_100km <= 0:
            dash_kwh_100km = None

        duration_sec = _to_float(trip.get("duration_sec"))
        if duration_sec is not None and duration_sec > 0:
            duration_min = round(duration_sec / 60.0, 2)
        else:
            duration_min = tel_stats["telemetry_duration_min"]

        avg_speed_kmh = tel_stats["avg_speed_kmh"]
        if avg_speed_kmh is None and gps_km and duration_min and duration_min > 0:
            avg_speed_kmh = round(gps_km / (duration_min / 60.0), 2)

        start_pt = tel_stats["start_pt"]
        end_pt = tel_stats["end_pt"]
        furthest_pt = tel_stats["furthest_pt"]

        is_loop_trip = False
        if start_pt is not None and end_pt is not None:
            is_loop_trip = haversine_km(start_pt[0], start_pt[1], end_pt[0], end_pt[1]) < LOOP_TRIP_HAVERSINE_KM

        enriched, was_hit = enrich_trip_with_cache(
            session=session,
            trip_id=trip_id,
            cache_dir=cache_dir,
            start_dt_utc=start_dt_utc,
            end_dt_utc=end_dt_utc,
            start_pt=start_pt,
            end_pt=end_pt,
            furthest_pt=furthest_pt,
            is_loop_trip=is_loop_trip,
            clean_points=tel_stats["clean_points"],
            no_api=no_api,
            refresh_cache=refresh_cache,
            retry_fallback=retry_fallback,
        )
        if was_hit:
            cache_hits += 1

        w = enriched.get("weather", {})
        e = enriched.get("elevation", {})
        o = enriched.get("osrm", {})

        weather_status = w.get("status", "FALLBACK")
        elevation_status = e.get("status", "FALLBACK")
        osrm_status = o.get("status", "FALLBACK")

        route_distance_km = _to_float(o.get("route_distance_km"))
        osrm_duration_min = _to_float(o.get("osrm_duration_min"))
        route_expected_speed_kmh = _to_float(o.get("route_expected_speed_kmh"))

        # Elevation normalized per 100 km
        elev_gain_m = _to_float(e.get("elev_gain_m"))
        elev_loss_m = _to_float(e.get("elev_loss_m"))
        elev_denom_km = odo_km if (odo_km and odo_km > 0) else (gps_km if (gps_km and gps_km > 0) else None)
        elev_gain_per_100km = (
            round((elev_gain_m / elev_denom_km) * 100.0, 2)
            if elev_gain_m is not None and elev_denom_km is not None
            else None
        )
        elev_loss_per_100km = (
            round((elev_loss_m / elev_denom_km) * 100.0, 2)
            if elev_loss_m is not None and elev_denom_km is not None
            else None
        )

        # Distance & OSRM QC ratios
        odo_gps_diff_km = (
            round(odo_km - gps_km, 3) if odo_km is not None and gps_km is not None else None
        )
        osrm_odo_ratio = (
            round(route_distance_km / odo_km, 4)
            if route_distance_km is not None and odo_km is not None and odo_km > 0
            else None
        )
        odo_osrm_diff_pct = (
            round(((route_distance_km - odo_km) / odo_km) * 100.0, 2)
            if route_distance_km is not None and odo_km is not None and odo_km > 0
            else None
        )
        osrm_route_mismatch = (
            abs(odo_osrm_diff_pct) > OSRM_MISMATCH_PCT_THRESHOLD
            if odo_osrm_diff_pct is not None
            else False
        )

        # Targets (Normalized kWh/100km)
        delta_soc = (
            round(start_soc - end_soc, 2)
            if start_soc is not None and end_soc is not None
            else None
        )
        soc_derived_kwh = (
            round((delta_soc / 100.0) * battery_kwh, 4)
            if delta_soc is not None and delta_soc > 0
            else None
        )
        soc_derived_kwh_100km = (
            round((soc_derived_kwh / odo_km) * 100.0, 3)
            if soc_derived_kwh is not None and odo_km is not None and odo_km > 0
            else None
        )
        soc_derived_kwh_100km_gps = (
            round((soc_derived_kwh / gps_km) * 100.0, 3)
            if soc_derived_kwh is not None and gps_km is not None and gps_km > 0
            else None
        )
        dash_vs_soc_diff = (
            round(dash_kwh_100km - soc_derived_kwh_100km, 3)
            if dash_kwh_100km is not None and soc_derived_kwh_100km is not None
            else None
        )

        # Quality Flags & Distance-Based Trainability (NO delta_soc >= 3!)
        raw_status = str(trip.get("status", "")).strip().upper()
        is_completed = raw_status == "COMPLETED"
        raw_qflag = str(trip.get("quality_flag", "")).strip()
        flag_tokens = {tok.strip().upper() for tok in raw_qflag.split(",") if tok.strip()}
        is_valid_flag = flag_tokens == {"VALID"}
        # Flutter flags < 15 km as SHORT_TRIP; allow 10-14.9 km for dash_kwh_100km if no other defect
        is_valid_or_short_only = bool(flag_tokens) and flag_tokens.issubset({"VALID", "SHORT_TRIP"})

        pt_actual = tel_stats["point_count_actual"]

        is_trainable_soc = bool(
            is_completed
            and is_valid_flag
            and odo_km is not None
            and odo_km >= SOC_MIN_ODO_KM
            and delta_soc is not None
            and delta_soc > 0
            and pt_actual >= MIN_POINT_COUNT
        )

        is_trainable_dash = bool(
            is_completed
            and is_valid_or_short_only
            and odo_km is not None
            and odo_km >= DASH_MIN_ODO_KM
            and dash_kwh_100km is not None
            and dash_kwh_100km > 0
            and (delta_soc is None or delta_soc >= 0)
            and pt_actual >= MIN_POINT_COUNT
        )

        is_trainable_pre_trip = bool(
            (is_trainable_soc or is_trainable_dash)
            and not osrm_route_mismatch
            and not is_loop_trip
            and osrm_status == "OK"
        )

        is_trainable_post_trip = bool(
            (is_trainable_soc or is_trainable_dash)
            and gps_km is not None
            and gps_km > 0
        )

        rows.append(
            {
                "trip_id": trip_id,
                "source_zip": trip.get("source_zip"),
                "driver_id": str(trip.get("driver_id", "D01")).strip(),
                "vehicle_id": str(trip.get("vehicle_id", "")).strip(),
                "device_model": str(trip.get("device_model", "")).strip(),
                "app_version": str(trip.get("app_version", "")).strip(),
                "start_time_utc": trip.get("start_time_utc"),
                "end_time_utc": trip.get("end_time_utc"),
                "hour_of_day": hour_of_day,
                "drive_mode": str(trip.get("drive_mode", "")).strip().upper(),
                "ac_setting": trip.get("ac_setting"),
                "passengers": _to_int(trip.get("passengers")),
                "is_raining": _to_int(trip.get("is_raining")),
                "is_heavy_traffic": _to_int(trip.get("is_heavy_traffic")),
                "is_hilly": _to_int(trip.get("is_hilly")),
                "has_aux_load": _to_int(trip.get("has_aux_load")),
                "quality_flag": raw_qflag,
                "point_count_summary": _to_int(trip.get("point_count")),
                "point_count_actual": pt_actual,
                "clean_point_count": tel_stats["clean_point_count"],
                "max_gap_sec": tel_stats["max_gap_sec"],
                "gap_over_3s_count": tel_stats["gap_over_3s_count"],
                "low_acc_ratio": tel_stats["low_acc_ratio"],
                "accel_valid_ratio": tel_stats["accel_valid_ratio"],
                "start_soc": start_soc,
                "end_soc": end_soc,
                "delta_soc": delta_soc,
                "odo_distance_km": odo_km,
                "gps_distance_km": gps_km,
                "odo_gps_diff_km": odo_gps_diff_km,
                "route_distance_km": route_distance_km,
                "osrm_duration_min": osrm_duration_min,
                "route_expected_speed_kmh": route_expected_speed_kmh,
                "osrm_odo_ratio": osrm_odo_ratio,
                "odo_osrm_diff_pct": odo_osrm_diff_pct,
                "osrm_route_mismatch": osrm_route_mismatch,
                "is_loop_trip": is_loop_trip,
                "duration_min": duration_min,
                "avg_speed_kmh": avg_speed_kmh,
                "max_speed_kmh": tel_stats["max_speed_kmh"],
                "idle_ratio": tel_stats["idle_ratio"],
                "accel_mag_rms_mean": tel_stats["accel_mag_rms_mean"],
                "elev_gain_m": elev_gain_m,
                "elev_loss_m": elev_loss_m,
                "elev_gain_m_per_100km": elev_gain_per_100km,
                "elev_loss_m_per_100km": elev_loss_per_100km,
                "temp_c": _to_float(w.get("temp_c")),
                "humidity_pct": _to_float(w.get("humidity_pct")),
                "rain_mm": _to_float(w.get("rain_mm")),
                "wind_speed_kmh": _to_float(w.get("wind_speed_kmh")),
                "weather_status": weather_status,
                "elevation_status": elevation_status,
                "osrm_status": osrm_status,
                "soc_derived_kwh": soc_derived_kwh,
                "soc_derived_kwh_100km": soc_derived_kwh_100km,
                "soc_derived_kwh_100km_gps": soc_derived_kwh_100km_gps,
                "dash_kwh_100km": dash_kwh_100km,
                "dash_vs_soc_diff_kwh100": dash_vs_soc_diff,
                "is_trainable_soc": is_trainable_soc,
                "is_trainable_dash": is_trainable_dash,
                "is_trainable_pre_trip": is_trainable_pre_trip,
                "is_trainable_post_trip": is_trainable_post_trip,
                # Private coordinates used only in-memory for route clustering (never exported)
                "_start_lat": start_pt[0] if start_pt else None,
                "_start_lon": start_pt[1] if start_pt else None,
                "_end_lat": end_pt[0] if end_pt else None,
                "_end_lon": end_pt[1] if end_pt else None,
                "_furthest_lat": furthest_pt[0] if furthest_pt else None,
                "_furthest_lon": furthest_pt[1] if furthest_pt else None,
            }
        )

    assign_route_clusters(rows)

    full_df = pd.DataFrame(rows)
    full_df["_sort_ts"] = pd.to_datetime(full_df["start_time_utc"], utc=True, errors="coerce")
    full_df = full_df.sort_values(["_sort_ts", "trip_id"], kind="mergesort").reset_index(drop=True)
    full_df["user_avg_accel_rms"] = compute_rolling_driver_accel(full_df)

    # Drop private in-memory helper/coordinate columns before saving (PDPA / Privacy Guardrail)
    private_cols = [c for c in full_df.columns if c.startswith("_")]
    full_df = full_df.drop(columns=private_cols)

    qc_columns = [
        "trip_id",
        "source_zip",
        "driver_id",
        "vehicle_id",
        "device_model",
        "app_version",
        "start_time_utc",
        "end_time_utc",
        "quality_flag",
        "point_count_summary",
        "point_count_actual",
        "clean_point_count",
        "max_gap_sec",
        "gap_over_3s_count",
        "low_acc_ratio",
        "accel_valid_ratio",
        "start_soc",
        "end_soc",
        "delta_soc",
        "odo_distance_km",
        "gps_distance_km",
        "odo_gps_diff_km",
        "route_distance_km",
        "osrm_odo_ratio",
        "odo_osrm_diff_pct",
        "osrm_route_mismatch",
        "is_loop_trip",
        "soc_derived_kwh",
        "soc_derived_kwh_100km",
        "soc_derived_kwh_100km_gps",
        "dash_kwh_100km",
        "dash_vs_soc_diff_kwh100",
        "weather_status",
        "elevation_status",
        "osrm_status",
        "route_cluster_id",
        "is_trainable_soc",
        "is_trainable_dash",
        "is_trainable_pre_trip",
        "is_trainable_post_trip",
    ]
    qc_df = full_df[qc_columns]

    ml_columns = [
        "trip_id",
        "driver_id",
        "vehicle_id",
        "device_model",
        "start_time_utc",
        "route_cluster_id",
        "is_trainable_soc",
        "is_trainable_dash",
        "is_trainable_pre_trip",
        "is_trainable_post_trip",
        "hour_of_day",
        "drive_mode",
        "ac_setting",
        "passengers",
        "is_raining",
        "is_heavy_traffic",
        "is_hilly",
        "has_aux_load",
        "odo_distance_km",
        "gps_distance_km",
        "route_distance_km",
        "osrm_duration_min",
        "route_expected_speed_kmh",
        "user_avg_accel_rms",
        "duration_min",
        "avg_speed_kmh",
        "max_speed_kmh",
        "idle_ratio",
        "accel_mag_rms_mean",
        "elev_gain_m",
        "elev_loss_m",
        "elev_gain_m_per_100km",
        "elev_loss_m_per_100km",
        "temp_c",
        "humidity_pct",
        "rain_mm",
        "wind_speed_kmh",
        "weather_status",
        "elevation_status",
        "osrm_status",
        "is_loop_trip",
        "osrm_route_mismatch",
        "delta_soc",
        "soc_derived_kwh",
        "soc_derived_kwh_100km",
        "soc_derived_kwh_100km_gps",
        "dash_kwh_100km",
    ]
    trainable_mask = full_df["is_trainable_soc"] | full_df["is_trainable_dash"]
    ml_df = full_df.loc[trainable_mask, ml_columns].reset_index(drop=True)

    qc_out = processed_dir / "qc_report.csv"
    ml_out = processed_dir / "ml_dataset.csv"
    qc_df.to_csv(qc_out, index=False, encoding="utf-8-sig")
    ml_df.to_csv(ml_out, index=False, encoding="utf-8-sig")

    logger.info(
        "Done! Total trips=%d | Cache hits=%d/%d | Trainable(SoC)=%d | Trainable(Dash)=%d | Pre-trip=%d | Post-trip=%d",
        len(qc_df),
        cache_hits,
        len(qc_df),
        int(qc_df["is_trainable_soc"].sum()),
        int(qc_df["is_trainable_dash"].sum()),
        int(qc_df["is_trainable_pre_trip"].sum()),
        int(qc_df["is_trainable_post_trip"].sum()),
    )
    logger.info("Saved QC report : %s", qc_out)
    logger.info("Saved ML dataset: %s", ml_out)
    return qc_df, ml_df


def parse_args() -> argparse.Namespace:
    repo_root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(
        description="EVSense Phase 3 QC & Enrichment Pipeline (evsense_qc.py)"
    )
    parser.add_argument(
        "--raw-dir",
        type=Path,
        default=repo_root / "data" / "raw",
        help="Directory containing evsense_export_*.zip files (default: data/raw)",
    )
    parser.add_argument(
        "--cache-dir",
        type=Path,
        default=repo_root / "data" / "cache",
        help="Directory for per-trip API cache JSON files (default: data/cache)",
    )
    parser.add_argument(
        "--processed-dir",
        type=Path,
        default=repo_root / "data" / "processed",
        help="Output directory for qc_report.csv and ml_dataset.csv (default: data/processed)",
    )
    parser.add_argument(
        "--no-api",
        action="store_true",
        help="Skip external HTTP API calls (uses existing cache or FALLBACK status).",
    )
    parser.add_argument(
        "--refresh-cache",
        action="store_true",
        help="Ignore existing cache files and re-fetch all external APIs.",
    )
    parser.add_argument(
        "--retry-fallback",
        action="store_true",
        help="Re-fetch only cached sections whose previous status was FALLBACK.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    run_pipeline(
        raw_dir=args.raw_dir,
        cache_dir=args.cache_dir,
        processed_dir=args.processed_dir,
        no_api=args.no_api,
        refresh_cache=args.refresh_cache,
        retry_fallback=args.retry_fallback,
    )


if __name__ == "__main__":
    main()
