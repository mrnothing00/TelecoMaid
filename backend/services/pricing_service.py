"""Pricing Knowledge Base — loads pricing_reference.json and provides
structured lookups and a formatted prompt block for Gemini injection."""

import json
import os
from typing import Any, Dict, Optional


class PricingKnowledgeBase:
    """Loads equipment pricing from a JSON file and exposes lookup/formatting helpers."""

    def __init__(self, json_path: str) -> None:
        self._data: Dict[str, Any] = {}
        self._loaded = False
        self._path = os.path.abspath(json_path)
        self._load()

    # ------------------------------------------------------------------
    # Internal loader
    # ------------------------------------------------------------------

    def _load(self) -> None:
        if not os.path.exists(self._path):
            print(f"[WARN] Pricing KB not found at '{self._path}' -- AI will estimate prices")
            return
        try:
            with open(self._path, "rb") as fh:
                # utf-8-sig handles optional BOM written by Windows editors
                self._data = json.loads(fh.read().decode("utf-8-sig"))
            self._loaded = True
            meta = self._data.get("metadata", {})
            print(
                f"[OK] Pricing KB loaded -- {meta.get('region', '?')} | "
                f"{meta.get('currency', '?')} | updated {meta.get('last_updated', '?')}"
            )
        except Exception as exc:
            print(f"[WARN] Pricing KB load error: {exc} -- AI will estimate prices")

    # ------------------------------------------------------------------
    # Public API
    # ------------------------------------------------------------------

    @property
    def is_loaded(self) -> bool:
        return self._loaded

    @property
    def raw(self) -> Dict[str, Any]:
        """Direct access to the raw JSON dict (read-only by convention)."""
        return self._data

    def get_antenna_price(self, size_m: float) -> Optional[Dict[str, Any]]:
        """Return ``{price_rm, description}`` for a parabolic dish by size.

        Uses a ±0.01 m tolerance so floating-point comparisons are safe.
        Returns None if the size is not found in the KB.
        """
        for dish in self._data.get("antennas", {}).get("parabolic_dish", []):
            if abs(dish.get("size_m", -1) - size_m) < 0.01:
                return {"price_rm": dish["price_rm"], "description": dish["description"]}
        return None

    def to_prompt_block(self) -> str:
        """Return a formatted pricing block for injection into Gemini system prompts.

        When the KB is not loaded, returns a graceful fallback instruction so
        Gemini knows to estimate and flag items appropriately.
        """
        if not self._loaded:
            return (
                "NOTE: No Pricing Knowledge Base is available. "
                "Use your best knowledge of Malaysian telecom market prices (2025–2026). "
                "Mark all BOM prices as (Estimated) by appending '(Estimated)' to item_name."
            )

        meta = self._data.get("metadata", {})
        sep = "═" * 67
        lines = [
            sep,
            "  OFFICIAL PRICING KNOWLEDGE BASE — USE THESE EXACT PRICES",
            f"  Region : {meta.get('region', 'Malaysia')}  |  "
            f"Currency : {meta.get('currency', 'MYR')}  |  "
            f"Updated : {meta.get('last_updated', 'N/A')}",
            "  MANDATORY RULES:",
            "    1. Use ONLY the prices listed here for every matching equipment item.",
            "    2. If an item is NOT listed, append '(Estimated)' to its item_name.",
            "    3. ALL currency values MUST remain in Malaysian Ringgit (RM).",
            "    4. Never use USD, EUR, SGD, or any other currency symbol.",
            sep,
        ]

        # Parabolic antennas
        dishes = self._data.get("antennas", {}).get("parabolic_dish", [])
        if dishes:
            lines.append("\nPARABOLIC DISH ANTENNAS:")
            for d in dishes:
                lines.append(
                    f"  • {d['size_m']}m dish ({d['gain_dbi']} dBi)  →  "
                    f"RM {d['price_rm']:,}   — {d['description']}"
                )

        # Radio units
        ru = self._data.get("radio_units", {})
        if ru:
            lines.append("\nRADIO UNITS:")
            odu = ru.get("outdoor_unit_odu", {})
            idu = ru.get("indoor_unit_idu", {})
            if odu:
                lines.append(
                    f"  • Outdoor Unit (ODU), {odu.get('frequency_range', '')}  →  "
                    f"RM {odu['price_rm']:,}"
                )
            if idu:
                lines.append(
                    f"  • Indoor Unit (IDU), {idu.get('capacity', '')}  →  "
                    f"RM {idu['price_rm']:,}"
                )

        # Infrastructure
        infra = self._data.get("infrastructure", {})
        if infra:
            lines.append("\nINFRASTRUCTURE:")
            _labels = {
                "tower_section_10m": "Galvanized Steel Latticed Tower (10m section)",
                "lightning_protection_kit": "Lightning Protection Kit",
                "grounding_system": "Grounding System",
            }
            for key, val in infra.items():
                label = _labels.get(key, key.replace("_", " ").title())
                price = val.get("price_rm") or val.get("price_per_m", 0)
                unit = f"/{val['unit']}" if "unit" in val else ""
                lines.append(f"  • {label}  →  RM {price:,}{unit}")

        # Cabling
        cabling = self._data.get("cabling", {})
        if cabling:
            lines.append("\nCABLING (per-metre rates):")
            _cable_labels = {
                "coaxial_ldf4_50a": "Coaxial Cable LDF4-50A",
                "power_cable_dc": "DC Power Cable",
            }
            for key, val in cabling.items():
                label = _cable_labels.get(key, key.replace("_", " ").upper())
                price = val.get("price_per_m") or val.get("price_rm", 0)
                lines.append(f"  • {label}  →  RM {price}/{val.get('unit', 'metre')}")

        lines.append(sep)
        return "\n".join(lines)
