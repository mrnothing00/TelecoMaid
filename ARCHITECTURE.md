# TelcoMaid Web Edition — System Architecture

## Component Map

```
┌─────────────────────────── BROWSER ────────────────────────────┐
│                                                                 │
│   ┌─────────────┐    ┌──────────────────┐    ┌─────────────┐  │
│   │ AuthService │    │ NewProjectScreen  │    │ResultScreen │  │
│   │ (Provider / │    │  • Mapbox map     │    │  • 5 tabs   │  │
│   │  Firebase)  │    │  • Sketch upload  │    │  • PDF/BOM  │  │
│   └──────┬──────┘    │  • Draft autosave │    └──────┬──────┘  │
│          │           └────────┬─────────┘           │         │
│          │                    │                      │         │
│   ┌──────▼──────────────────────────────────────┐   │         │
│   │               ApiService (HTTP)              │◄──┘         │
│   │  analyzeNetwork() · analyzeSketch()          │             │
│   │  checkLineOfSight() · getTerrainDistance()   │             │
│   └──────────────────────┬───────────────────────┘             │
│                           │                                     │
│   ┌───────────────────────▼───────────────────────┐            │
│   │             DraftService (Firestore)           │            │
│   │  saveDraft() · saveCompletedProject()          │            │
│   │  loadProject()                                 │            │
│   └───────────────────────────────────────────────┘            │
└───────────────────────────┼─────────────────────────────────── ┘
                            │ HTTP  (Bearer token)
                            ▼
┌──────────────────── FASTAPI BACKEND ──────────────────────────┐
│                                                               │
│  POST /analyze-image  ◄── CORE PIPELINE                       │
│  POST /analyze-sketch                                         │
│  POST /check-los                                              │
│  POST /terrain-distance                                       │
│  POST /calculate-link-budget                                  │
│  POST /calculate-fresnel                                      │
│                                                               │
│  ┌────────────────┐  ┌─────────────────┐  ┌───────────────┐  │
│  │  AIService     │  │ TelecomMath     │  │ MLService     │  │
│  │  Gemini 2.5    │  │ Service         │  │ TF Clutter    │  │
│  │  Flash         │  │ • FSPL / Friis  │  │ Classifier    │  │
│  │                │  │ • Fresnel zone  │  │ (.h5 model)   │  │
│  │ extract_       │  │ • Antenna select│  └───────┬───────┘  │
│  │ topology()     │  │ • LoS check     │          │          │
│  │ generate_      │  │ • Haversine     │          │penalty_m │
│  │ report()       │  └────────┬────────┘          │          │
│  │ fallback_bom() │           │                   │          │
│  └───────┬────────┘           │                   │          │
│          │                    ▼                   ▼          │
│  ┌───────▼──────┐    ┌────────────────┐                      │
│  │  Pricing     │    │ ElevationSvc   │                      │
│  │  Knowledge   │    │ GEE SRTM       │                      │
│  │  Base        │    │ 200-pt profile │                      │
│  │              │    └────────────────┘                      │
│  │ get_antenna_ │                                            │
│  │ price()      │                                            │
│  │ to_prompt_   │                                            │
│  │ block()      │                                            │
│  └──────────────┘                                            │
└───────────────────────────────────────────────────────────────┘
```

---

## Main Components

### 1. Frontend (Flutter Web)

| Component | Role |
|---|---|
| `AuthService` | Firebase Auth wrapper — `ChangeNotifier`, ID token provider, sign-in/sign-up/sign-out |
| `ApiService` | HTTP client — all `POST` calls to backend, attaches Bearer token |
| `DraftService` | Firestore CRUD — auto-saves drafts every ~10 s, saves/loads completed projects |
| `NewProjectScreen` | Two-station Mapbox map, sketch upload, image upload, distance validation (30 km max) |
| `ResultScreen` | 5-tab report viewer: Overview · Telecom Philosophy · Link Budget · Map · BOM + PDF export |
| `project_model.dart` | Typed models: `Project`, `LinkBudget`, `LosResult`, `TelecomPhilosophy`, `BOMItem` |

---

### 2. Backend (FastAPI)

| Component | Role |
|---|---|
| `main.py` | App entry point — CORS, lifespan (ML model load), routes, `/analyze-image` pipeline orchestrator |
| `TelecomMathService` | Pure physics — FSPL, Friis link budget, Fresnel zone, antenna auto-selection, LoS with 200-point elevation profile |
| `AIService` | Gemini 2.5 Flash — topology extraction from diagram image, full report generation (philosophy + BOM + summary), price enforcement |
| `PricingKnowledgeBase` | Loads `pricing_reference.json` — `get_antenna_price()` lookup, `to_prompt_block()` injected into every Gemini BOM prompt |
| `ElevationService` | Google Earth Engine SRTM — fetches 200-point terrain profile along geodesic path |
| `MLService` | TensorFlow MobileNetV2 clutter classifier (`clutter_classifier.h5`) — scores midpoint terrain image, returns additive clutter penalty (metres); requires `TF_USE_LEGACY_KERAS=1` env var set before any TF import (model was saved with Keras 2) |

---

### 3. External Services

| Service | Used For |
|---|---|
| **Google Gemini 2.5 Flash** | Diagram topology extraction, Telecom Philosophy narrative, BOM with KB-enforced RM pricing |
| **Google Earth Engine (SRTM)** | 200-sample elevation profile for LoS and Fresnel clearance checks |
| **Firebase Auth** | User authentication (email/password), ID token for all API calls |
| **Firestore** | Project and draft persistence, user-scoped `projects` collection |
| **Mapbox** | Satellite raster map tiles in flutter\_map; Static API also used by `MLService` to fetch 224×224 satellite tile at link midpoint for clutter classification |

---

### 4. Core Analysis Pipeline (`POST /analyze-image`)

```
Request (project_name, station_1, station_2, image_base64)
        │
        ▼
[1] Geodesic distance — Haversine → reject if > 30 km
        │
        ▼
[2] ML Clutter penalty — TF classifier at midpoint → penalty metres
        │
        ▼
[3] LoS Check — GEE 200-pt elevation + per-point Fresnel (60% clearance)
        │
        ▼
[4] Antenna selection — test 0.6 → 1.2 → 2.4 → 3.0 m, pick smallest >= 30 dB margin
        │
        ▼
[5] Link Budget — FSPL + Friis → fade margin, availability %
        │
        ▼
[6] Fresnel zone — radius at midpoint, clearance required
        │
        ├── image provided?
        │       │ YES → [7a] Gemini Vision → nodes / edges / Mermaid
        │       │ NO  → [7b] FALLBACK_NODES / EDGES / MERMAID
        │
        ▼
[8] Gemini report — Pricing KB injected → telecom_philosophy + BOM (RM) + summary
        │           _enforce_kb_prices() corrects any deviations
        │
        ▼
[9] BOM assembly — recalculate totals server-side, append 20% installation if absent
        │
        ▼
Response (topology, link_budget, fresnel, los_result, telecom_philosophy, bom, summary)
```

---

### 5. Pricing Enforcement Flow

```
pricing_reference.json
        │
        ▼
PricingKnowledgeBase
  ├── get_antenna_price(size_m)      ← used by: AIService, fallback_bom()
  └── to_prompt_block()              ← injected verbatim into Gemini BOM prompt
              │
              ▼
    Gemini receives hard rules:
      "Use EXACT prices. Append (Estimated) if not in KB. RM only."
              │
              ▼
    _enforce_kb_prices()             ← safety net: corrects any deviations post-generation
              │
              ▼
    BOM items tagged [Pricing KB] or (Estimated)
```

---

### 6. Data Flow (End-to-End)

```
User Login          Firebase Auth → ID Token → stored in AuthService
      │
Place Markers       NewProjectScreen → validate 30 km → DraftService.saveDraft()
      │
Upload Diagram      base64 encoded → ApiService.analyzeNetwork()
      │
Backend Pipeline    /analyze-image (steps 1–9 above)
      │
Results             ResultScreen renders 5 tabs from Project model
      │
Save               DraftService.saveCompletedProject() → Firestore
      │
History            HomeScreen → Firestore query → tap to resume
```
