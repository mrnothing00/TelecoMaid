"""TelcoMaid FastAPI Backend - Web Edition"""
import os
import logging  # <--- Make sure to import this

# --- START OF LOG SUPPRESSION ---
# Filter out TensorFlow INFO and WARNING logs (only show ERRORs)
os.environ['TF_CPP_MIN_LOG_LEVEL'] = '2'
os.environ['TF_ENABLE_ONEDNN_OPTS'] = '0'

# Filter Python logging for TensorFlow
logging.getLogger('tensorflow').setLevel(logging.ERROR)

# Existing configuration (Keep this!)
os.environ.setdefault("TF_USE_LEGACY_KERAS", "1")
# --- END OF LOG SUPPRESSION ---

from contextlib import asynccontextmanager
from fastapi import FastAPI, HTTPException
# ... (rest of your imports follow here)
"""TelcoMaid FastAPI Backend - Web Edition"""
import os
os.environ.setdefault("TF_USE_LEGACY_KERAS", "1")  # Must be set before any TF import

from contextlib import asynccontextmanager
from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
import uuid
import json
import re
import base64
from datetime import datetime
from typing import Optional
from config import settings
from services.elevation_service import ElevationService
from services.math_service import TelecomMathService
from services.ml_service import get_ai_clutter_penalty
import services.ml_service as _ml_service
from services.ai_service import (
    ai_service,
    sanitize_mermaid,
    FALLBACK_NODES,
    FALLBACK_EDGES,
    FALLBACK_MERMAID,
)

# Initialize GEE elevation service (required)
_elevation_service = ElevationService(
    service_account_key=settings.gee_service_account_key,
    project_id=settings.gee_project_id,
)

# Initialize math service with elevation service
math_service = TelecomMathService(elevation_service=_elevation_service)

# Gemini AI is initialised inside ai_service (services/ai_service.py).
# Use ai_service.model to access the raw GenerativeModel where needed.


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Load heavy ML models once at startup; release on shutdown."""
    # Load TF clutter classifier.
    # tf_keras (Keras 2 compat layer) is required because clutter_classifier.h5
    # was saved with Keras 2 — Keras 3 (TF 2.16+) has breaking API changes.
    # TF_USE_LEGACY_KERAS is set at module top before any TF import.
    try:
        import tf_keras as _tf_keras
        model_path = os.path.join(os.path.dirname(__file__), "clutter_classifier.h5")
        _ml_service.ml_models["clutter"] = _tf_keras.models.load_model(model_path)
        print("ML clutter classifier loaded", flush=True)
    except Exception as e:
        print(f"ML clutter model not available (will use 0.0 fallback): {e}")
    yield
    # Cleanup on shutdown
    _ml_service.ml_models.clear()


app = FastAPI(title=settings.api_title, version=settings.api_version, lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# ---- Request Models ----

class StationCoord(BaseModel):
    latitude: float
    longitude: float

class AnalyzeImageRequest(BaseModel):
    project_name: str
    station_1: StationCoord
    station_2: StationCoord
    image_base64: str = ""  # Optional - may be empty

class LinkBudgetRequest(BaseModel):
    frequency_mhz: float
    distance_km: float
    tx_power_dbm: float = 40.0
    rx_sensitivity_dbm: float = -110.0

class LosCheckRequest(BaseModel):
    station_1: StationCoord
    station_2: StationCoord
    frequency_mhz: float = 400.0

class SketchAnalyzeRequest(BaseModel):
    image_base64: str

# ---- Endpoints ----

@app.get("/")
async def root():
    return {
        "service": "TelcoMaid API",
        "version": settings.api_version,
        "status": "online",
        "timestamp": datetime.utcnow().isoformat()
    }

@app.get("/health")
async def health():
    return {"status": "healthy", "gemini_configured": bool(settings.google_api_key)}

@app.post("/analyze-sketch")
async def analyze_sketch(request: SketchAnalyzeRequest):
    """Use Gemini Vision AI to extract coordinates and building layout from a hand-drawn site sketch."""
    if not ai_service.is_ready:
        raise HTTPException(status_code=503, detail="Gemini AI not configured. Set GOOGLE_API_KEY in .env")

    try:
        # Clean base64 prefix if present
        img_b64 = request.image_base64
        if "," in img_b64:
            img_b64 = img_b64.split(",")[1]

        image_data = base64.b64decode(img_b64)

        from PIL import Image
        import io
        image = Image.open(io.BytesIO(image_data))

        prompt = """You are an expert telecommunications AI assistant and GIS spatial analyst. Your job is to analyze the provided image of a Compressor Station layout and extract the precise coordinates and bounding boxes for every building.

Instructions:

1. Identify the Base Coordinate: Read the typed text at the bottom of the image to find the primary decimal coordinates (e.g., 30.276944, 47.759444). If in DMS format (e.g., 30°16'37.0"N, 47°45'34.0"E), convert to decimal degrees. This base coordinate belongs to the 'tower' (or the visual center of the layout).

2. Calculate Micro-Offsets: Look at the red annotated boxes ('CCR', 'FAR', 'Security', 'tower'). Analyze their exact visual distance and direction relative to each other in the image.

3. Generate Exact Coordinates: Translate those visual positions into exact map coordinates. Apply micro-degree offsets (e.g., +/- 0.0003 to 0.0015 degrees, which equals roughly 30-150 meters) to the base latitude and longitude so that if plotted on a map, the layout perfectly mirrors the image. Remember: Latitude changes North/South (up/down in image), Longitude changes East/West (left/right in image). Buildings that appear higher in the image get HIGHER latitude. Buildings to the right get HIGHER longitude.

4. Estimate Bounding Boxes: For each building, estimate the geographic bounding box of its red annotated rectangle in the image. Each bbox should be 0.0001 to 0.0005 degrees per side (roughly 10-50 meters). The centroid (lat/lng) MUST be inside the bbox. If no red box is visible for a building, use a 0.0003-degree half-extent around its centroid.

5. Strict JSON Output:
You must respond ONLY with a valid JSON object. Do not include markdown formatting, backticks, or conversational text. Use this exact schema:
{
  "buildings": {
    "CCR": {
      "lat": 30.277500, "lng": 47.759200,
      "bbox": {"north": 30.277620, "south": 30.277380, "east": 47.759320, "west": 47.759080}
    },
    "FAR": {
      "lat": 30.277200, "lng": 47.760000,
      "bbox": {"north": 30.277350, "south": 30.277050, "east": 47.760150, "west": 47.759850}
    },
    "Security": {
      "lat": 30.276500, "lng": 47.759800,
      "bbox": {"north": 30.276620, "south": 30.276380, "east": 47.759920, "west": 47.759680}
    },
    "tower": {
      "lat": 30.276944, "lng": 47.759444,
      "bbox": {"north": 30.277050, "south": 30.276838, "east": 47.759588, "west": 47.759300}
    }
  },
  "site_description": "Brief description of the site layout",
  "status": "success",
  "confidence": "high"
}

IMPORTANT RULES:
- You MUST find the base coordinates from the text in the image. Look at ALL text — titles, labels, footers, annotations, coordinate grids.
- Each building MUST have DIFFERENT coordinates. Do NOT give them the same lat/lng.
- The spatial separation between buildings should be 0.0003 to 0.0015 degrees (30-150 meters apart).
- The tower coordinate should be closest to the base coordinate you found in the image text.
- If a building label is not visible, still include it with a reasonable offset from the tower.
- Each building MUST include a bbox object with north, south, east, west fields.
- The bbox must fully contain the building's lat/lng centroid."""

        # [CHANGED] Use the new Client syntax
        import asyncio
        response = await asyncio.to_thread(
            ai_service.client.models.generate_content,
            model="gemini-2.5-flash",
            contents=[prompt, image]
        )
        
        text = response.text
        print(f"Gemini raw response: {text[:500]}")

        # Clean markdown code blocks (```json ... ``` or ``` ... ```)
        text = re.sub(r'```(?:json)?\s*', '', text)
        text = text.strip()

        # Extract the JSON object from any surrounding text
        start = text.find('{')
        end = text.rfind('}') + 1
        if start == -1 or end == 0:
            raise ValueError("No JSON found in AI response")

        result = json.loads(text[start:end])

        # Normalize buildings: ensure each has lat/lng as floats + bbox
        buildings = result.get("buildings", {})
        normalized_buildings = {}
        for name, coord in buildings.items():
            lat = coord.get("lat") or coord.get("latitude")
            lng = coord.get("lng") or coord.get("longitude")
            if lat is not None and lng is not None:
                lat, lng = float(lat), float(lng)
                bbox = coord.get("bbox")
                if not bbox or not isinstance(bbox, dict):
                    bbox = {
                        "north": lat + 0.0003, "south": lat - 0.0003,
                        "east": lng + 0.0003, "west": lng - 0.0003,
                    }
                else:
                    bbox = {k: float(v) for k, v in bbox.items()
                            if k in ("north", "south", "east", "west")}
                    if len(bbox) != 4:
                        bbox = {
                            "north": lat + 0.0003, "south": lat - 0.0003,
                            "east": lng + 0.0003, "west": lng - 0.0003,
                        }
                normalized_buildings[name] = {
                    "lat": lat, "lng": lng, "bbox": bbox,
                }

        # Fallback: if AI returned old format with compressor_coordinates
        if not normalized_buildings:
            coords = result.get("compressor_coordinates", {})
            base_lat = float(coords.get("lat") or coords.get("latitude") or 0)
            base_lng = float(coords.get("lng") or coords.get("longitude") or 0)
            if base_lat != 0 and base_lng != 0:
                def _make_bbox(lt, ln):
                    return {"north": lt+0.0003, "south": lt-0.0003,
                            "east": ln+0.0003, "west": ln-0.0003}
                normalized_buildings = {
                    "tower":    {"lat": base_lat, "lng": base_lng, "bbox": _make_bbox(base_lat, base_lng)},
                    "CCR":      {"lat": base_lat + 0.0008, "lng": base_lng - 0.0005, "bbox": _make_bbox(base_lat + 0.0008, base_lng - 0.0005)},
                    "FAR":      {"lat": base_lat + 0.0005, "lng": base_lng + 0.0007, "bbox": _make_bbox(base_lat + 0.0005, base_lng + 0.0007)},
                    "Security": {"lat": base_lat - 0.0006, "lng": base_lng + 0.0004, "bbox": _make_bbox(base_lat - 0.0006, base_lng + 0.0004)},
                }

        return {
            "success": bool(normalized_buildings),
            "buildings": normalized_buildings,
            "site_description": result.get("site_description", ""),
            "confidence": result.get("confidence", "medium"),
        }

    except json.JSONDecodeError as e:
        raise HTTPException(status_code=422, detail=f"AI returned invalid JSON: {e}")
    except Exception as e:
        print(f"Sketch analysis error: {e}")
        raise HTTPException(status_code=500, detail=str(e))

@app.post("/check-los")
async def check_los(request: LosCheckRequest):
    """Check line-of-sight feasibility between two points"""
    try:
        result = await math_service.check_line_of_sight(
            lat1=request.station_1.latitude,
            lon1=request.station_1.longitude,
            lat2=request.station_2.latitude,
            lon2=request.station_2.longitude,
            frequency_mhz=request.frequency_mhz
        )
        return result
    except Exception as e:
        raise HTTPException(status_code=400, detail=str(e))

@app.post("/terrain-distance")
async def terrain_distance(request: LosCheckRequest):
    """Get terrain-aware distance using GEE SRTM data"""
    try:
        result = _elevation_service.get_terrain_distance(
            request.station_1.latitude, request.station_1.longitude,
            request.station_2.latitude, request.station_2.longitude,
        )
        return result
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"GEE elevation error: {str(e)}")

# ---- AI helpers and fallback data are in services/ai_service.py ----
# Use: ai_service.extract_topology(), ai_service.generate_report(), ai_service.fallback_bom()


@app.post("/analyze-image")
async def analyze_image(request: AnalyzeImageRequest):
    """Analyze network diagram with AI and perform engineering calculations"""
    try:
        project_id = str(uuid.uuid4())
        print(f"Analyzing: {request.project_name}")

        # ============================================================
        # 1. ENGINEERING CALCULATIONS (physics — never AI-generated)
        # ============================================================
        distance_km = math_service._geodesic_distance_km(
            request.station_1.latitude, request.station_1.longitude,
            request.station_2.latitude, request.station_2.longitude
        )
        distance_km = round(distance_km, 3)

        if distance_km > 30.0:
            raise HTTPException(
                status_code=400,
                detail=f"Distance {distance_km} km exceeds the 30 km maximum for DMR links"
            )

        # ============================================================
        # 1b. AI TERRAIN CLUTTER CLASSIFICATION (midpoint)
        # ============================================================
        mid_lat = (request.station_1.latitude + request.station_2.latitude) / 2.0
        mid_lon = (request.station_1.longitude + request.station_2.longitude) / 2.0
        print("Running AI terrain clutter classification...")
        ai_clutter_penalty_m, ai_clutter_detected = get_ai_clutter_penalty(
            lat=mid_lat,
            lon=mid_lon,
            mapbox_token=settings.mapbox_token,
        )

        print("Checking line of sight...")
        los_result = await math_service.check_line_of_sight(
            lat1=request.station_1.latitude,
            lon1=request.station_1.longitude,
            lat2=request.station_2.latitude,
            lon2=request.station_2.longitude,
            frequency_mhz=settings.dmr_frequency_mhz,
            clutter_penalty_m=ai_clutter_penalty_m,
        )

        print("Selecting antenna and calculating link budget...")
        selected_antenna, link_budget = math_service.select_antenna(
            frequency_mhz=settings.dmr_frequency_mhz,
            distance_km=distance_km
        )
        link_budget['antenna_size_m'] = selected_antenna['size_m']

        print("Calculating Fresnel zone...")
        fresnel = math_service.calculate_fresnel_zone(
            frequency_mhz=settings.dmr_frequency_mhz,
            distance_km=distance_km
        )

        terrain_distance_km = los_result.get('terrain_distance_km', distance_km)

        # ============================================================
        # 2. AI TOPOLOGY EXTRACTION (from uploaded diagram)
        # ============================================================
        nodes, edges, mermaid = None, None, None
        ai_topology = None

        if request.image_base64:
            print("Extracting network topology with AI...")
            try:
                ai_topology = await ai_service.extract_topology(request.image_base64)
                if ai_topology:
                    nodes = ai_topology.get('nodes')
                    edges = ai_topology.get('edges')
                    mermaid = ai_topology.get('mermaid')
                    print(f"AI topology: {len(nodes or [])} nodes, {len(edges or [])} edges")
            except Exception as e:
                print(f"AI topology extraction failed: {e}")

        # Fallback if AI failed or no image
        if not nodes:
            nodes = FALLBACK_NODES
            edges = FALLBACK_EDGES
            mermaid = FALLBACK_MERMAID
            ai_topology = {"nodes": nodes, "edges": edges, "mermaid": mermaid}
            print("Using fallback topology")
        else:
            mermaid = sanitize_mermaid(mermaid, nodes, edges)

        # ============================================================
        # 3. AI REPORT GENERATION (philosophy, BOM, summary)
        # Gemini is instructed to use exact prices from pricing_reference.json.
        # _enforce_kb_prices() inside ai_service corrects any deviations.
        # ============================================================
        cost_items = None
        telecom_philosophy_ai = None
        summary = None

        print("Generating AI report (philosophy, BOM, summary) with Pricing KB...")
        try:
            ai_report = await ai_service.generate_report(
                project_name=request.project_name,
                topology=ai_topology,
                distance_km=distance_km,
                terrain_distance_km=terrain_distance_km,
                los_result=los_result,
                link_budget=link_budget,
                selected_antenna=selected_antenna,
                fresnel=fresnel,
                station_1={"latitude": request.station_1.latitude, "longitude": request.station_1.longitude},
                station_2={"latitude": request.station_2.latitude, "longitude": request.station_2.longitude},
            )
            if ai_report:
                cost_items = ai_report.get('bom', {}).get('items')
                telecom_philosophy_ai = ai_report.get('telecom_philosophy')
                summary = ai_report.get('summary')
                print(f"AI report generated: {len(cost_items or [])} BOM items")
        except Exception as e:
            print(f"AI report generation failed: {e}")

        # Fallback for each section independently
        if not cost_items:
            cost_items = ai_service.fallback_bom(selected_antenna)
            print("Using fallback BOM (KB-backed)")

        if not telecom_philosophy_ai:
            telecom_philosophy_ai = {
                "external_comms": {
                    "type": "DMR Digital Radio",
                    "frequency_band": "UHF 400 MHz",
                    "purpose": "External communication between Compressor Station and Main Terminal",
                    "selected_antenna_m": selected_antenna['size_m'],
                    "antenna_gain_dbi": selected_antenna['gain_dbi'],
                },
                "internal_comms": {
                    "type": "VHF FM Radio",
                    "frequency_band": "VHF 136-174 MHz",
                    "purpose": "Internal site communication",
                },
                "cable_routing": {
                    "internal_foc": {
                        "from": "Security Room & FAR",
                        "to": "Central Communications Room (CCR)",
                        "type": "Fiber Optic Cable",
                    },
                    "coax": {
                        "from": "CCR",
                        "to": "Antenna Mast",
                        "type": "Coaxial Cable (LMR-400 or equivalent)",
                    },
                },
            }
            print("Using fallback telecom philosophy")

        # ============================================================
        # 4. ASSEMBLE FINAL REPORT
        # ============================================================

        # Recalculate BOM totals server-side (never trust AI totals)
        total_equipment = sum(item.get('unit_price_rm', 0) for item in cost_items)
        has_installation = any('installation' in item.get('category', '').lower() for item in cost_items)
        if has_installation:
            installation_cost = sum(
                item.get('unit_price_rm', 0) for item in cost_items
                if 'installation' in item.get('category', '').lower()
            )
            total_cost = total_equipment
        else:
            installation_cost = total_equipment * 0.20
            total_cost = total_equipment + installation_cost
            cost_items.append({
                "category": "Installation",
                "item_name": "Professional Installation & Commissioning",
                "unit_price_rm": round(installation_cost, 2),
                "supplier": "Local Integrator",
                "notes": "Site survey, installation, testing"
            })

        # Merge AI philosophy with calculated engineering results
        telecom_philosophy = {
            **telecom_philosophy_ai,
            "link_budget_detail": {
                **link_budget,
                "link_availability_pass": link_budget['link_availability_percent'] >= settings.target_availability,
                "fade_margin_pass": link_budget['fade_margin_db'] >= 30.0,
            },
            "fresnel_result": {
                **fresnel,
                "pass": los_result.get('fresnel_pass', False),
            },
        }

        # Fallback summary if AI didn't generate one
        if not summary:
            availability_status = "PASS" if link_budget['link_availability_percent'] >= 99.997 else "FAIL"
            fresnel_status = "PASS" if los_result.get('fresnel_pass', False) else "FAIL"
            los_status = "PASS" if los_result.get('los_pass', False) else "FAIL"
            summary = f"""Telecommunication Philosophy Report: {request.project_name}

EXTERNAL COMMUNICATION:
- Primary System: DMR Digital Microwave Radio at {settings.dmr_frequency_mhz} MHz
- Link Distance (Geodesic): {distance_km} km | Terrain: {terrain_distance_km} km
- Selected Antenna: {selected_antenna['size_m']}m dish ({selected_antenna['gain_dbi']} dBi gain)
- Link Status: {link_budget['status']} | Fade Margin: {link_budget['fade_margin_db']} dB
- Availability: {link_budget['link_availability_percent']}% ({availability_status}) — Target: 99.997%
- Line of Sight: {los_status} | Fresnel Zone: {fresnel_status}

ESTIMATED COST: RM {total_cost:,.2f}"""

        report = {
            "project_id": project_id,
            "project_name": request.project_name,
            "created_at": datetime.utcnow().isoformat(),
            "site_coordinates": {
                "station_1": {"latitude": request.station_1.latitude, "longitude": request.station_1.longitude},
                "station_2": {"latitude": request.station_2.latitude, "longitude": request.station_2.longitude},
            },
            "network_topology": {"nodes": nodes, "edges": edges, "mermaid_diagram": mermaid},
            "link_budget": link_budget,
            "fresnel_zone": fresnel,
            "los_result": los_result,
            "telecom_philosophy": telecom_philosophy,
            "bill_of_materials": {
                "items": cost_items,
                "total_equipment_rm": round(total_equipment, 2),
                "installation_rm": round(installation_cost, 2),
                "total_cost_rm": round(total_cost, 2)
            },
            "summary": summary,
            "ai_clutter_detected": ai_clutter_detected,
            "ai_clutter_penalty_m": ai_clutter_penalty_m,
        }

        print(f"Complete: {project_id}")
        return report

    except HTTPException:
        raise
    except Exception as e:
        print(f"Error: {e}")
        raise HTTPException(status_code=500, detail=str(e))

@app.post("/calculate-link-budget")
async def calculate_link_budget(request: LinkBudgetRequest):
    """Calculate radio link budget using Friis Transmission Equation"""
    try:
        return math_service.calculate_link_budget(
            frequency_mhz=request.frequency_mhz,
            distance_km=request.distance_km,
            tx_power_dbm=request.tx_power_dbm,
            rx_sensitivity_dbm=request.rx_sensitivity_dbm
        )
    except Exception as e:
        raise HTTPException(status_code=400, detail=str(e))

@app.post("/calculate-fresnel")
async def calculate_fresnel(frequency_mhz: float, distance_km: float):
    """Calculate Fresnel zone clearance"""
    try:
        return math_service.calculate_fresnel_zone(frequency_mhz, distance_km)
    except Exception as e:
        raise HTTPException(status_code=400, detail=str(e))

if __name__ == "__main__":
    import uvicorn
    print("Starting TelcoMaid API...")
    print("Docs: http://localhost:8001/docs")
    uvicorn.run("main:app", host="0.0.0.0", port=8001, reload=True)
