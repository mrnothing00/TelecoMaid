"""AI Service — Gemini 2.5 Flash with Pricing Knowledge Base integration.

Responsibilities:
  • Network topology extraction from diagram images
  • Telecom Philosophy, BOM, and summary report generation
  • KB-backed price injection and post-generation price enforcement
  • Mermaid diagram sanitisation
  • Fallback data when AI is unavailable
"""

import asyncio
import base64
import io
import json
import os
import re
from typing import Any, Dict, List, Optional, Tuple

# [CHANGED] New SDK Import
from google import genai
from google.genai import types
from PIL import Image

from config import settings
from services.pricing_service import PricingKnowledgeBase


# ============================================================================
# Utility helpers
# ============================================================================

def _clean_ai_json(text: str) -> Optional[dict]:
    """Strip Markdown fences and extract the first JSON object from AI output."""
    if not text:
        return None
    text = re.sub(r"```(?:json)?\s*", "", text).strip()
    start = text.find("{")
    end = text.rfind("}") + 1
    if start == -1 or end == 0:
        return None
    try:
        return json.loads(text[start:end])
    except json.JSONDecodeError:
        return None


def _safe_id(nid: str) -> str:
    """Return a Mermaid-safe node ID (alphanumeric + underscore only)."""
    return re.sub(r"[^A-Za-z0-9_]", "_", str(nid))


def _safe_label(text: str) -> str:
    """Strip characters that break Mermaid edge labels."""
    text = re.sub(r"[(){}\[\]\"\'`]", "", text)
    return re.sub(r"\s+", " ", text).strip()


def _generate_mermaid_from_topology(nodes: list, edges: list) -> str:
    """Build a valid Mermaid diagram from raw node/edge lists."""
    type_colors = {
        "Control Room": ("#00D9FF", "#000"),
        "Tower": ("#FF6B35", "#fff"),
        "Security": ("#C62828", "#fff"),
        "Automation Room": ("#4CAF50", "#000"),
        "Radio Equipment": ("#9C27B0", "#fff"),
        "Antenna": ("#FF9800", "#000"),
    }
    lines = ["graph TD"]
    for edge in edges or []:
        src = _safe_id(edge.get("from", "UNK"))
        dst = _safe_id(edge.get("to", "UNK"))
        conn = _safe_label(edge.get("type", ""))
        src_name = next((n["name"] for n in (nodes or []) if n["id"] == edge.get("from")), src)
        dst_name = next((n["name"] for n in (nodes or []) if n["id"] == edge.get("to")), dst)
        lines.append(f"    {src}[{src_name}] -->|{conn}| {dst}[{dst_name}]")
    for node in nodes or []:
        colors = type_colors.get(node.get("type", ""))
        if colors:
            fill, fg = colors
            lines.append(f"    style {_safe_id(node['id'])} fill:{fill},color:{fg}")
    return "\n".join(lines)


def sanitize_mermaid(mermaid_str: str, nodes: list, edges: list) -> str:
    """Clean AI-generated Mermaid syntax to prevent parse errors in the renderer."""
    if not mermaid_str or not isinstance(mermaid_str, str):
        return _generate_mermaid_from_topology(nodes, edges)

    cleaned = mermaid_str.strip()

    # Strip code fences
    cleaned = re.sub(r"^```(?:mermaid)?\s*\n?", "", cleaned, flags=re.MULTILINE)
    cleaned = re.sub(r"\n?```\s*$", "", cleaned, flags=re.MULTILINE)
    cleaned = cleaned.strip()

    # Strip wrapping quotes
    if (cleaned.startswith('"') and cleaned.endswith('"')) or \
       (cleaned.startswith("'") and cleaned.endswith("'")):
        cleaned = cleaned[1:-1]

    # Literal \n → real newlines
    cleaned = cleaned.replace("\\n", "\n")

    # Sanitise edge label contents: strip (){}"'` from inside |label|
    def _clean_edge_label(m: re.Match) -> str:
        label = re.sub(r"[(){}\[\]\"\'`]", "", m.group(1))
        return f"|{re.sub(r'\\s+', ' ', label).strip()}|"

    cleaned = re.sub(r"\|([^|\n]+)\|", _clean_edge_label, cleaned)

    # Sanitise bare node IDs (before [ or -->)
    def _clean_ids(line: str) -> str:
        return re.sub(
            r'(?<!["\[\(])([A-Za-z][A-Za-z0-9_\-\.]+)'
            r'(?=\s*(?:\[|-->|---|~~>|==>|-.->|\s*$))',
            lambda m: re.sub(r"[^A-Za-z0-9_]", "_", m.group(1)),
            line,
        )

    cleaned = "\n".join(_clean_ids(ln) for ln in cleaned.splitlines())

    # Must start with a graph directive
    if not re.match(r"^\s*(graph|flowchart)\s+(TD|TB|BT|RL|LR)", cleaned):
        if re.search(r"(graph|flowchart)\s+(TD|TB|BT|RL|LR)", cleaned):
            cleaned = re.sub(
                r"^.*?((?:graph|flowchart)\s+(?:TD|TB|BT|RL|LR))",
                r"\1", cleaned, count=1, flags=re.DOTALL,
            )
        else:
            return _generate_mermaid_from_topology(nodes, edges)

    return cleaned


# ============================================================================
# Fallback topology data (used when AI is unavailable or image is empty)
# ============================================================================

FALLBACK_NODES: List[Dict] = [
    {"id": "CTRL", "name": "Existing Control Room",   "type": "Control Room",    "location": "Compressor Station"},
    {"id": "FAR",  "name": "Field Auxiliary Room",    "type": "Automation Room", "location": "Compressor Station"},
    {"id": "GH",   "name": "Guard House",             "type": "Security",        "location": "Compressor Station"},
    {"id": "LER",  "name": "Local Equipment Room",    "type": "Automation Room", "location": "Compressor Station"},
    {"id": "TWR_C","name": "Telecom Tower",           "type": "Tower",           "location": "Compressor Station"},
    {"id": "TWR_P","name": "Telecom Tower Remote",    "type": "Tower",           "location": "Main Plant"},
    {"id": "UHF_VHF","name": "UHF VHF FM Base Station","type": "Radio Equipment", "location": "Compressor Station"},
]

FALLBACK_EDGES: List[Dict] = [
    {"from": "FAR",   "to": "CTRL",    "type": "Fiber Optic"},
    {"from": "GH",    "to": "CTRL",    "type": "Fiber Optic"},
    {"from": "CTRL",  "to": "LER",     "type": "Fiber Optic"},
    {"from": "LER",   "to": "TWR_C",   "type": "Coaxial"},
    {"from": "TWR_C", "to": "TWR_P",   "type": "DMR Microwave"},
    {"from": "CTRL",  "to": "UHF_VHF", "type": "UTP LAN"},
]

FALLBACK_MERMAID = """graph TD
    CTRL[Existing Control Room]
    FAR[Field Auxiliary Room]
    GH[Guard House]
    LER[Local Equipment Room]
    TWR_C[Telecom Tower]
    TWR_P[Remote Tower - Main Plant]
    UHF_VHF[UHF VHF Base Station]
    FAR -->|Fiber Optic| CTRL
    GH -->|Fiber Optic| CTRL
    CTRL -->|Fiber Optic| LER
    LER -->|Coaxial LMR400| TWR_C
    TWR_C -->|DMR Microwave Link| TWR_P
    CTRL -->|UTP LAN| UHF_VHF
    style CTRL fill:#00D9FF,color:#000
    style LER fill:#4CAF50,color:#000
    style FAR fill:#4CAF50,color:#000
    style GH fill:#C62828,color:#fff
    style TWR_C fill:#FF6B35,color:#fff
    style TWR_P fill:#FF6B35,color:#fff"""


# ============================================================================
# AIService
# ============================================================================

class AIService:
    """Gemini 2.5 Flash wrapper with integrated Pricing Knowledge Base."""

    def __init__(self) -> None:
        # [CHANGED] Renamed to _client to reflect new SDK structure
        self._client: Optional[genai.Client] = None
        
        # [NOTE] Ensure this model ID is correct. Usually 'gemini-2.0-flash' or 'gemini-1.5-flash'
        self._model_id = "gemini-2.5-flash" 

        # Resolve KB path relative to backend root (one level up from services/)
        kb_path = os.path.join(
            os.path.dirname(__file__), "..", settings.pricing_knowledge_base_path
        )
        self._kb = PricingKnowledgeBase(kb_path)
        self._init_gemini()

    # ------------------------------------------------------------------
    # Initialisation
    # ------------------------------------------------------------------

    def _init_gemini(self) -> None:
        if not settings.google_api_key:
            print("[WARN] GOOGLE_API_KEY not set -- AI features disabled")
            return
        try:
            # [CHANGED] Initialize Client instead of configure()
            self._client = genai.Client(api_key=settings.google_api_key)
            print(f"[OK] Gemini ({self._model_id}) Client initialised (AIService)")
        except Exception as exc:
            print(f"[WARN] Gemini init failed: {exc}")

    @property
    def is_ready(self) -> bool:
        return self._client is not None

    @property
    def client(self) -> Optional[genai.Client]:
        """Expose the raw Gemini client."""
        return self._client

    @property
    def pricing_kb(self) -> PricingKnowledgeBase:
        return self._kb

    # ------------------------------------------------------------------
    # Topology extraction
    # ------------------------------------------------------------------

    async def extract_topology(self, image_base64: str) -> Optional[dict]:
        """Extract network topology (nodes, edges, mermaid) from a diagram image."""
        if not self.is_ready or not image_base64:
            return None

        img_b64 = image_base64.split(",")[1] if "," in image_base64 else image_base64
        # PIL Image is still supported and recommended
        image = Image.open(io.BytesIO(base64.b64decode(img_b64)))

        prompt = (
            "You are an expert telecommunications network engineer. "
            "Analyze this network diagram for a DMR link between a Compressor Station "
            "and a Main Terminal. Identify ALL equipment nodes and connections.\n\n"
            "Return ONLY a strict JSON object:\n"
            "{\n"
            '  "nodes": [{"id": "SHORT_ID", "name": "Full Name", "type": "Equipment Type", "location": "Site"}],\n'
            '  "edges": [{"from": "id1", "to": "id2", "type": "Connection Type"}],\n'
            '  "mermaid": "graph TD\\n    ..."\n'
            "}\n\n"
            "MERMAID RULES:\n"
            "- Start with: graph TD\n"
            "- Node IDs: SHORT UPPERCASE, underscores only (e.g. CCR, TWR_C)\n"
            "- Labels in square brackets: CCR[Central Control Room]\n"
            "- Edge labels in pipes: -->|Fiber Optic|\n"
            "- NO parentheses/brackets/quotes inside edge labels\n"
            "- Equipment types: Control Room, Automation Room, Security, Tower, Radio Equipment, Antenna\n"
            "- Connection types: Fiber Optic, Coaxial, DMR Microwave, UHF VHF FM, UTP LAN\n"
            "- If image is unclear, use a standard oil and gas compressor station layout\n\n"
            "Return ONLY the JSON. No markdown, no extra text."
        )

        # [CHANGED] Use client.models.generate_content
        # Note: We wrap the sync call in to_thread to keep it async-compatible
        try:
            response = await asyncio.to_thread(
                self._client.models.generate_content,
                model=self._model_id,
                contents=[prompt, image]
            )
            return _clean_ai_json(response.text)
        except Exception as e:
            print(f"[ERROR] Topology extraction failed: {e}")
            return None

    # ------------------------------------------------------------------
    # Report generation
    # ------------------------------------------------------------------

    async def generate_report(
        self,
        project_name: str,
        topology: dict,
        distance_km: float,
        terrain_distance_km: float,
        los_result: dict,
        link_budget: dict,
        selected_antenna: dict,
        fresnel: dict,
        station_1: dict,
        station_2: dict,
    ) -> Optional[dict]:
        """Generate Telecom Philosophy, BOM, and summary via Gemini."""
        if not self.is_ready:
            return None

        size_m = selected_antenna["size_m"]
        gain_dbi = selected_antenna["gain_dbi"]
        antenna_entry = self._kb.get_antenna_price(size_m)

        # Build a human-readable antenna price annotation for the prompt
        if antenna_entry:
            antenna_price_note = (
                f"RM {antenna_entry['price_rm']:,} per unit (from Pricing KB)"
            )
        else:
            antenna_price_note = f"RM [Estimated] per unit — size {size_m}m not in Pricing KB"

        los_status     = "PASS" if los_result.get("los_pass") else "FAIL"
        fresnel_status = "PASS" if los_result.get("fresnel_pass") else "FAIL"
        avail_status   = "PASS" if link_budget["link_availability_percent"] >= 99.997 else "FAIL"

        engineering_context = f"""PROJECT: {project_name}

ENGINEERING CALCULATIONS (verified — reference these EXACT numbers):
- Geodesic Distance        : {distance_km} km
- Terrain Distance         : {terrain_distance_km} km
- Operating Frequency      : {settings.dmr_frequency_mhz} MHz (UHF DMR)
- Selected Antenna         : {size_m}m dish, {gain_dbi} dBi gain
- Antenna Unit Price       : {antenna_price_note}
- Free Space Path Loss     : {link_budget['fspl_db']} dB
- Transmit Power           : {link_budget['tx_power_dbm']} dBm
- Receiver Sensitivity     : {link_budget['rx_sensitivity_dbm']} dBm
- Fade Margin              : {link_budget['fade_margin_db']} dB
- Link Availability        : {link_budget['link_availability_percent']}% ({avail_status}) — Target: 99.997%
- Link Status              : {link_budget['status']}
- Line of Sight            : {los_status}
- Fresnel Zone Clear       : {fresnel_status}
- Fresnel Radius           : {fresnel['fresnel_radius_m']} m, Clearance Required: {fresnel['clearance_required_m']} m
- Station 1 (Compressor)   : {station_1['latitude']}°N, {station_1['longitude']}°E
- Station 2 (Main Terminal): {station_2['latitude']}°N, {station_2['longitude']}°E

NETWORK TOPOLOGY (from diagram analysis):
Nodes: {json.dumps(topology.get('nodes', []), indent=2)}
Edges: {json.dumps(topology.get('edges', []), indent=2)}"""

        pricing_block = self._kb.to_prompt_block()

        # Antenna price for inline reference in BOM rules
        kb_antenna_price = antenna_entry["price_rm"] if antenna_entry else "Estimated"

        prompt = f"""{engineering_context}

{pricing_block}

You are an expert telecom planning consultant in Malaysia.
Using the verified engineering data and the Pricing Knowledge Base above, generate:

1. telecom_philosophy — structured communication design document
2. bom — Bill of Materials with EXACT prices from the Pricing KB
3. summary — multi-paragraph Telecommunication Philosophy Report citing RM figures

Return this EXACT JSON structure (no markdown, no extra text):
{{
  "telecom_philosophy": {{
    "external_comms": {{
      "type": "External communication system type",
      "frequency_band": "Frequency band used",
      "purpose": "Design rationale citing {size_m}m antenna ({gain_dbi} dBi) at {antenna_price_note} for cost-optimisation",
      "selected_antenna_m": {size_m},
      "antenna_gain_dbi": {gain_dbi}
    }},
    "internal_comms": {{
      "type": "Internal comms system type",
      "frequency_band": "Frequency band for internal comms",
      "purpose": "Internal site communication design description"
    }},
    "cable_routing": {{
      "internal_foc": {{
        "from": "Source buildings",
        "to": "Destination building",
        "type": "Cable type and specification"
      }},
      "coax": {{
        "from": "CCR",
        "to": "Antenna Mast",
        "type": "LDF4-50A coaxial at RM 55/m (from Pricing KB)"
      }}
    }}
  }},
  "bom": {{
    "items": [
      {{
        "category": "Radio Equipment|Antenna|Cabling|Infrastructure|Installation",
        "item_name": "Equipment name — append (Estimated) if NOT in Pricing KB",
        "unit_price_rm": 12500.00,
        "supplier": "Manufacturer / supplier name",
        "notes": "Specifications and quantity context"
      }}
    ]
  }},
  "summary": "Multi-paragraph report covering: Facility Architecture, External Communication (cite antenna cost in RM), Internal Communication, Cabling Model (cite RM/m rates), and Estimated Total Cost in RM. Reference ALL exact engineering figures above."
}}

BOM MANDATORY RULES:
- Use EXACT prices from the Pricing KB for every matching item.
- Items NOT in the KB: append '(Estimated)' to item_name; use best market estimate.
- Include BOTH ends (Compressor Station + Main Terminal) for radio units and antennas.
- MUST include: ODU ×2, IDU ×2, {size_m}m dish ×2 @ RM {kb_antenna_price} each,
  UHF/VHF base station, fibre optic cable, coaxial LDF4-50A, tower, lightning
  protection kit, grounding system.
- Installation & Commissioning: 20% of equipment subtotal — mark as (Estimated).
- unit_price_rm MUST be a number (not a string).
- Currency: RM only. Never use USD, EUR, SGD, or any other symbol."""

        # [CHANGED] Use client.models.generate_content
        try:
            response = await asyncio.to_thread(
                self._client.models.generate_content,
                model=self._model_id,
                contents=prompt
            )
            result = _clean_ai_json(response.text)
            if result:
                result = self._enforce_kb_prices(result, size_m)
            return result
        except Exception as e:
            print(f"[ERROR] Report generation failed: {e}")
            return None

    # ------------------------------------------------------------------
    # Post-generation KB price enforcement
    # ------------------------------------------------------------------

    def _enforce_kb_prices(self, ai_report: dict, antenna_size_m: float) -> dict:
        """Correct any BOM prices that deviate from the KB after AI generation."""
        if not self._kb.is_loaded:
            return ai_report

        items: List[dict] = ai_report.get("bom", {}).get("items", [])
        raw = self._kb.raw

        antenna_entry  = self._kb.get_antenna_price(antenna_size_m)
        ru             = raw.get("radio_units", {})
        odu_price      = ru.get("outdoor_unit_odu", {}).get("price_rm")
        idu_price      = ru.get("indoor_unit_idu",  {}).get("price_rm")
        infra          = raw.get("infrastructure", {})
        tower_price    = infra.get("tower_section_10m",      {}).get("price_rm")
        lightning_price= infra.get("lightning_protection_kit",{}).get("price_rm")
        grounding_price= infra.get("grounding_system",       {}).get("price_rm")

        for item in items:
            name  = item.get("item_name", "").lower()
            notes = item.get("notes", "")
            # Skip items the AI already flagged as estimated
            if "estimated" in name:
                continue

            def _fix(price: Optional[float]) -> None:
                if price is not None:
                    item["unit_price_rm"] = price
                    item["notes"] = (notes + " [Pricing KB]").strip()

            if antenna_entry and f"{antenna_size_m}m" in name and "dish" in name:
                _fix(antenna_entry["price_rm"])
            elif odu_price and ("odu" in name or "outdoor unit" in name):
                _fix(odu_price)
            elif idu_price and ("idu" in name or "indoor unit" in name):
                _fix(idu_price)
            elif tower_price and "tower" in name and "latticed" in name:
                _fix(tower_price)
            elif lightning_price and "lightning" in name:
                _fix(lightning_price)
            elif grounding_price and "grounding" in name:
                _fix(grounding_price)

        return ai_report

    # ------------------------------------------------------------------
    # Fallback BOM (used when Gemini is unavailable)
    # ------------------------------------------------------------------

    def fallback_bom(self, selected_antenna: dict) -> List[dict]:
        """Return a hardcoded BOM drawing prices from the KB wherever possible."""
        kb   = self._kb
        raw  = kb.raw if kb.is_loaded else {}
        size_m   = selected_antenna["size_m"]
        gain_dbi = selected_antenna["gain_dbi"]
        tag = "[Pricing KB]" if kb.is_loaded else "[Fallback estimate]"

        # Antenna
        ae = kb.get_antenna_price(size_m)
        ant_price = ae["price_rm"]  if ae else 3200.0
        ant_desc  = ae["description"] if ae else f"{size_m}m parabolic dish"

        # Radio units
        ru        = raw.get("radio_units", {})
        odu_price = ru.get("outdoor_unit_odu", {}).get("price_rm", 12500.0)
        idu_price = ru.get("indoor_unit_idu",  {}).get("price_rm", 8000.0)

        # Infrastructure
        infra         = raw.get("infrastructure", {})
        tower_price   = infra.get("tower_section_10m",       {}).get("price_rm", 25000.0)
        lightning_price = infra.get("lightning_protection_kit", {}).get("price_rm", 3500.0)
        grounding_price = infra.get("grounding_system",        {}).get("price_rm", 1800.0)

        # Cabling — estimate a 50 m coax run
        cabling      = raw.get("cabling", {})
        coax_per_m   = cabling.get("coaxial_ldf4_50a", {}).get("price_per_m", 55)
        coax_total   = round(coax_per_m * 50, 2)

        return [
            # Radio units — both ends
            {"category": "Radio Equipment",
             "item_name": f"DMR Outdoor Unit ODU 400 MHz — Compressor Station",
             "unit_price_rm": odu_price, "supplier": "Motorola / Hytera",
             "notes": f"Outdoor baseband + RF unit, 400 MHz-2 GHz, paired with {size_m}m antenna. {tag}"},
            {"category": "Radio Equipment",
             "item_name": f"DMR Outdoor Unit ODU 400 MHz — Main Terminal",
             "unit_price_rm": odu_price, "supplier": "Motorola / Hytera",
             "notes": f"Matching ODU for remote end, paired with {size_m}m antenna. {tag}"},
            {"category": "Radio Equipment",
             "item_name": "DMR Indoor Unit IDU — Compressor Station",
             "unit_price_rm": idu_price, "supplier": "Motorola / Hytera",
             "notes": f"Baseband processing unit. {tag}"},
            {"category": "Radio Equipment",
             "item_name": "DMR Indoor Unit IDU — Main Terminal",
             "unit_price_rm": idu_price, "supplier": "Motorola / Hytera",
             "notes": f"Matching IDU for remote end. {tag}"},
            # Antennas — both ends
            {"category": "Antenna",
             "item_name": f"Parabolic Dish Antenna {size_m}m ({gain_dbi} dBi) — Compressor Station",
             "unit_price_rm": ant_price, "supplier": "Andrew / CommScope",
             "notes": f"{ant_desc} {tag}"},
            {"category": "Antenna",
             "item_name": f"Parabolic Dish Antenna {size_m}m ({gain_dbi} dBi) — Main Terminal",
             "unit_price_rm": ant_price, "supplier": "Andrew / CommScope",
             "notes": f"Matching antenna, remote end. {tag}"},
            # Internal comms (not in KB — marked Estimated)
            {"category": "Radio Equipment",
             "item_name": "UHF/VHF FM Base Station (Estimated)",
             "unit_price_rm": 4500.0, "supplier": "Motorola / Kenwood",
             "notes": "Internal site portable radio communication. (Estimated)"},
            {"category": "Antenna",
             "item_name": "UHF/VHF Omnidirectional Antenna (Estimated)",
             "unit_price_rm": 800.0, "supplier": "Kathrein / Procom",
             "notes": "Internal comms omnidirectional antenna. (Estimated)"},
            # Cabling
            {"category": "Cabling",
             "item_name": f"Coaxial Cable LDF4-50A — CCR to Tower (~50 m run)",
             "unit_price_rm": coax_total, "supplier": "Andrew / CommScope",
             "notes": f"RM {coax_per_m}/m × 50 m estimate. {tag}"},
            {"category": "Cabling",
             "item_name": "Fibre Optic Cable SM Armoured — Internal Buildings (Estimated)",
             "unit_price_rm": 2500.0, "supplier": "Corning / Prysmian",
             "notes": "Single-mode armoured FOC interconnection. (Estimated)"},
            # Infrastructure
            {"category": "Infrastructure",
             "item_name": "Telecom Tower — Galvanized Steel Latticed (10 m section)",
             "unit_price_rm": tower_price, "supplier": "Local Contractor",
             "notes": f"Standard 40 m self-supporting lattice tower. {tag}"},
            {"category": "Infrastructure",
             "item_name": "Lightning Protection Kit",
             "unit_price_rm": lightning_price, "supplier": "Local Supplier",
             "notes": f"Per-tower lightning arrestor system. {tag}"},
            {"category": "Infrastructure",
             "item_name": "Grounding System",
             "unit_price_rm": grounding_price, "supplier": "Local Supplier",
             "notes": f"Earth bonding conductors and ground rods. {tag}"},
        ]


# Module-level singleton — imported by main.py
ai_service = AIService()