# Telecomaid 🗼
**AI-Powered Industrial Telecommunication Planning**
*KitaHack 2026 Malaysia Submission*

An AI-powered telecom network planning tool for designing DMR links between a Compressor Station and Main Terminal. Transforming a 3-day manual RF link planning workflow into a 15-second automated AI pipeline.

## 🌍 Problem Statement & SDG Alignment
**SDG 9: Industry, Innovation and Infrastructure**
Industrial telecom link planning historically requires senior RF engineers 3+ days per project to manually calculate line-of-sight, link budgets, and equipment needs. Telecomaid automates this complex process to build resilient and scalable industrial infrastructure. 

Our core innovation is a **Decoupled Architecture**. LLMs are prone to hallucinating critical engineering numbers. By restricting Gemini to visual extraction and text formatting, and routing all deterministic RF math (free-space loss, fade margins, Fresnel zones) through our FastAPI backend, we ensure 100% accuracy. Furthermore, we inject a structured Ringgit Malaysia (RM) pricing knowledge base directly into the Gemini prompt context, ensuring the output Bill of Materials (BOM) is procurement-ready with zero hallucinations.

## 🛠️ Google Technologies Used
* **Google Gemini 2.5 Flash:** Cognitive engine powering multimodal data extraction from hand-drawn site sketches and generating structured Telecom Philosophy reports and BOMs.
* **Google Earth Engine (GEE):** High-precision terrain elevation (SRTM 200-point elevation profile) and geospatial data source for accurate RF propagation modeling.
* **Firebase:** Secure user authentication and Firestore real-time database management for project/draft persistence.
* **Flutter Web:** Fast, cross-platform frontend interface for a seamless user experience.

## 🚀 Quick Start & Setup

### Backend

```bash
cd backend
.venv\Scripts\Activate
pip install -r requirements.txt
python main.py
```

Backend: http://localhost:8001
Docs: http://localhost:8001/docs

### Frontend

```bash
cd frontend
flutter pub get
flutter run -d chrome
```

## Configuration

Create `backend/.env` with the following keys:

```env
GOOGLE_API_KEY=...          # Gemini API key (https://aistudio.google.com)
GEE_SERVICE_ACCOUNT_KEY=... # Path to GEE service account JSON key file
GEE_PROJECT_ID=...          # Google Earth Engine project ID
MAPBOX_TOKEN=...            # Mapbox access token (map tiles + ML clutter fetch)
```

Then run `flutterfire configure` in `frontend/` to connect Firebase.

## Features

- AI diagram analysis (Gemini 2.5 Flash) — topology extraction, Telecom Philosophy report, BOM
- Pricing Knowledge Base — KB-enforced RM pricing via `pricing_reference.json`
- ML terrain clutter classification (MobileNetV2) — auto penalty for forest/urban terrain
- Line-of-sight validation — GEE SRTM 200-point elevation profile + per-point Fresnel check
- Link budget (Friis equation) — FSPL, fade margin, availability %
- Fresnel zone calculation — 60% clearance standard
- Antenna auto-selection — smallest dish (0.6/1.2/2.4/3.0m) meeting 30 dB fade margin
- Terrain-following distance — GEE SRTM geodesic vs terrain distance
- Site sketch analysis — Gemini Vision extracts building coordinates from hand-drawn sketches
- Mermaid network diagrams
- Firebase auth + Firestore project/draft persistence
- Mapbox satellite map (flutter_map)

## 🚧 Challenges Faced & Solutions

**Challenge 1: Mixing Generative AI with Exact Math**
* **The Issue:** LLMs naturally hallucinate critical engineering numbers. Metrics like free-space path loss, fade margins, and Fresnel radii must be exact to the decimal. A single miscalculation can render an entire RF link plan completely invalid.
* **The Solution:** We engineered a strictly decoupled architecture that separates responsibilities across the stack. FastAPI handles all deterministic RF math using verified formulas, while Gemini is strictly restricted to visual topology extraction and text formatting. AI never computes; it only formats verified backend data.

**Challenge 2: Pipeline Latency Optimization**
* **The Issue:** Our initial approach of chaining Earth Engine, MobileNetV2, and Gemini sequentially caused total pipeline latency to hit ~45 seconds, well above our 15-second target. Each sequential API call introduced blocking wait times that compounded.
* **The Solution:** We restructured the FastAPI backend to execute geospatial data fetching and ML terrain classification asynchronously in parallel. By assembling the final payload only when all concurrent tasks complete, we achieved a 3x speed gain, bringing the total execution time down to under 15 seconds.

## API Endpoints

- `POST /analyze-image` — full pipeline: clutter classification + LoS + link budget + AI report
- `POST /analyze-sketch` — Gemini Vision extracts building coordinates from site sketch image
- `POST /check-los` — line-of-sight check between two coordinates
- `POST /terrain-distance` — GEE SRTM terrain-following distance
- `POST /calculate-link-budget` — Friis link budget
- `POST /calculate-fresnel` — Fresnel zone radius and clearance
- `GET /health` — health check

## Tech Stack

- **Frontend:** Flutter Web, flutter_map, Provider, Firebase Auth, Firestore
- **Backend:** FastAPI, Python
- **AI:** Google Gemini 2.5 Flash
- **ML:** TensorFlow / MobileNetV2 (`clutter_classifier.h5`, loaded via tf_keras)
- **Terrain:** Google Earth Engine SRTM (USGS SRTMGL1_003, 30m resolution)
- **Maps:** Mapbox (raster tiles + Static API for clutter tile fetch)
- **Auth/DB:** Firebase Auth + Firestore

## Project Structure

```
telcomaid/
├── backend/
│   ├── main.py                    # FastAPI app, routes, lifespan (ML model load)
│   ├── config.py                  # Pydantic settings from .env
│   ├── clutter_classifier.h5      # MobileNetV2 Keras 2 model (terrain clutter)
│   ├── pricing_reference.json     # Equipment pricing KB (RM)
│   ├── test_pricing.py            # Pricing KB smoke test
│   ├── services/
│   │   ├── ai_service.py          # Gemini integration + fallback topology/BOM
│   │   ├── pricing_service.py     # PricingKnowledgeBase — KB lookup + prompt injection
│   │   ├── math_service.py        # FSPL, Friis, Fresnel, antenna selection, LoS
│   │   ├── elevation_service.py   # GEE SRTM elevation profile + terrain distance
│   │   └── ml_service.py          # MobileNetV2 clutter classifier
│   └── requirements.txt
│
└── frontend/
    ├── lib/
    │   ├── main.dart
    │   ├── config/map_config.dart  # Mapbox token
    │   ├── services/               # ApiService, AuthService, DraftService
    │   ├── models/project_model.dart
    │   └── screens/                # login, home, new_project, result
    ├── web/index.html
    └── pubspec.yaml
```

## Important Notes

1. **GEE required** — `GEE_SERVICE_ACCOUNT_KEY` and `GEE_PROJECT_ID` must be set; backend raises `RuntimeError` on startup if missing (no fallback)
2. **ML model** — `clutter_classifier.h5` must exist in `backend/`; missing model degrades gracefully to 0 m clutter penalty
3. **tf_keras** — `TF_USE_LEGACY_KERAS=1` is set automatically in `main.py` before TF import (model was saved with Keras 2)
4. **Maps** — uses `flutter_map` with Mapbox raster tiles; no Google Maps dependency
5. **CORS** — configured in backend for web
6. **Token verification** — backend accepts Bearer token but does not verify it server-side
7. **`latlong2` conflict** — always `hide Path` when importing `latlong2` alongside `dart:ui`

## Troubleshooting

**Backend not starting?**
- Check all four env vars in `backend/.env` (`GOOGLE_API_KEY`, `GEE_SERVICE_ACCOUNT_KEY`, `GEE_PROJECT_ID`, `MAPBOX_TOKEN`)
- GEE init failure will crash startup — verify service account key path and project ID

**ML model missing?**
- Place `clutter_classifier.h5` in `backend/` — pipeline continues with 0 m clutter penalty if absent

**Flutter errors?**
- Run `flutter pub get`
- Run `flutterfire configure` to set up Firebase

**CORS errors?**
- Verify backend is running on port 8001
- CORS is enabled for all origins in backend

## License

MIT
