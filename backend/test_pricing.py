# -*- coding: utf-8 -*-
"""Pricing validation test for TelcoMaid backend.

Verifies that POST /analyze-image returns BOM items whose prices match
the values declared in pricing_reference.json rather than placeholder guesses.

Usage:
    python test_pricing.py                        # default http://127.0.0.1:8000
    python test_pricing.py --url http://localhost:8001
"""

import argparse
import io
import json
import os
import sys

# Force UTF-8 stdout so Unicode chars from Gemini responses print cleanly on Windows
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")
sys.stderr = io.TextIOWrapper(sys.stderr.buffer, encoding="utf-8", errors="replace")

try:
    import requests
except ImportError:
    print("ERROR: 'requests' not installed. Run: pip install requests")
    sys.exit(1)

# ---------------------------------------------------------------------------
# Expected prices — must stay in sync with pricing_reference.json
# ---------------------------------------------------------------------------
PRICING_REF_PATH = os.path.join(os.path.dirname(__file__), "pricing_reference.json")

def _load_expected() -> dict:
    """Load expected prices directly from pricing_reference.json."""
    if not os.path.exists(PRICING_REF_PATH):
        print(f"WARNING: {PRICING_REF_PATH} not found — using hardcoded defaults")
        return {
            "antenna": {0.6: 4500, 1.2: 8200, 2.4: 15500, 3.0: 22000},
            "odu": 12500,
            "idu": 8000,
            "tower": 25000,
            "lightning": 3500,
            "grounding": 1800,
            "coax_per_m": 55,
        }
    with open(PRICING_REF_PATH, "rb") as fh:
        data = json.loads(fh.read().decode("utf-8-sig"))

    antenna_map = {
        d["size_m"]: d["price_rm"]
        for d in data.get("antennas", {}).get("parabolic_dish", [])
    }
    ru    = data.get("radio_units", {})
    infra = data.get("infrastructure", {})
    cab   = data.get("cabling", {})

    return {
        "antenna": antenna_map,
        "odu":      ru.get("outdoor_unit_odu", {}).get("price_rm"),
        "idu":      ru.get("indoor_unit_idu",  {}).get("price_rm"),
        "tower":    infra.get("tower_section_10m",       {}).get("price_rm"),
        "lightning":infra.get("lightning_protection_kit",{}).get("price_rm"),
        "grounding":infra.get("grounding_system",        {}).get("price_rm"),
        "coax_per_m": cab.get("coaxial_ldf4_50a", {}).get("price_per_m"),
    }


# ---------------------------------------------------------------------------
# API helpers
# ---------------------------------------------------------------------------

def check_health(base_url: str) -> None:
    r = requests.get(f"{base_url}/health", timeout=10)
    r.raise_for_status()
    body = r.json()
    print(f"[HEALTH] status={body.get('status')}  gemini={body.get('gemini_configured')}")


def run_analyze(base_url: str) -> dict:
    """Send a minimal /analyze-image request (empty image triggers fallback topology)."""
    payload = {
        "project_name": "PricingValidation-AutoTest",
        "station_1": {"latitude": 3.1390, "longitude": 101.6869},
        "station_2": {"latitude": 3.1950, "longitude": 101.7420},
        "image_base64": "",   # empty -> fallback topology, but AI report still runs
    }
    print(f"\n[REQUEST] POST {base_url}/analyze-image  (this may take ~30 s) ...")
    r = requests.post(f"{base_url}/analyze-image", json=payload, timeout=180)
    r.raise_for_status()
    return r.json()


# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------

def validate_bom(report: dict, expected: dict) -> bool:
    bom   = report.get("bill_of_materials", {})
    items = bom.get("items", [])

    if not items:
        print("[FAIL] No BOM items in response")
        return False

    antenna_size = report.get("link_budget", {}).get("antenna_size_m", 0.6)
    expected_ant = expected["antenna"].get(antenna_size)

    col_w = 50
    print(f"\n{'─'*75}")
    print(f"{'ITEM':<{col_w}} {'PRICE (RM)':>12}  SOURCE")
    print(f"{'─'*75}")

    failures = []

    for item in items:
        name  = item.get("item_name", "")
        price = item.get("unit_price_rm", 0)
        notes = item.get("notes", "")

        if "[Pricing KB]" in notes:
            src = "[Pricing KB]"
        elif "(Estimated)" in name:
            src = "(Estimated)"
        else:
            src = "?"

        print(f"{name[:col_w]:<{col_w}} {price:>12,.2f}  {src}")
        name_lower = name.lower()

        # Antenna check
        if (
            expected_ant
            and f"{antenna_size}m" in name_lower
            and "dish" in name_lower
            and "(estimated)" not in name_lower
        ):
            if price != expected_ant:
                failures.append(
                    f"Antenna {antenna_size}m: expected RM {expected_ant:,}, got RM {price:,}"
                )

        # ODU check
        if expected["odu"] and ("odu" in name_lower or "outdoor unit" in name_lower) \
                and "(estimated)" not in name_lower:
            if price != expected["odu"]:
                failures.append(f"ODU: expected RM {expected['odu']:,}, got RM {price:,}")

        # IDU check
        if expected["idu"] and ("idu" in name_lower or "indoor unit" in name_lower) \
                and "(estimated)" not in name_lower:
            if price != expected["idu"]:
                failures.append(f"IDU: expected RM {expected['idu']:,}, got RM {price:,}")

        # Tower check
        if expected["tower"] and "tower" in name_lower and "latticed" in name_lower \
                and "(estimated)" not in name_lower:
            if price != expected["tower"]:
                failures.append(f"Tower: expected RM {expected['tower']:,}, got RM {price:,}")

        # Lightning check
        if expected["lightning"] and "lightning" in name_lower \
                and "(estimated)" not in name_lower:
            if price != expected["lightning"]:
                failures.append(
                    f"Lightning Kit: expected RM {expected['lightning']:,}, got RM {price:,}"
                )

        # Grounding check
        if expected["grounding"] and "grounding" in name_lower \
                and "(estimated)" not in name_lower:
            if price != expected["grounding"]:
                failures.append(
                    f"Grounding: expected RM {expected['grounding']:,}, got RM {price:,}"
                )

    total = bom.get("total_cost_rm", 0)
    print(f"{'─'*75}")
    print(f"{'TOTAL COST':<{col_w}} {total:>12,.2f}")
    print(f"{'─'*75}\n")

    if failures:
        print("[FAIL] Price mismatches detected:")
        for f in failures:
            print(f"  • {f}")
        return False

    print("[PASS] All Pricing KB items match pricing_reference.json exactly.")
    return True


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

def main() -> None:
    parser = argparse.ArgumentParser(description="TelcoMaid pricing validation")
    parser.add_argument("--url", default="http://127.0.0.1:8000", help="Backend base URL")
    args = parser.parse_args()

    expected = _load_expected()
    print(f"Loaded expected prices from pricing_reference.json:")
    for k, v in expected.items():
        print(f"  {k}: {v}")

    try:
        check_health(args.url)
        report = run_analyze(args.url)
        ok = validate_bom(report, expected)
        sys.exit(0 if ok else 1)
    except requests.ConnectionError:
        print(f"\n[ERROR] Cannot connect to {args.url}. Is the backend running?")
        print("  Start it with: cd backend && python main.py")
        sys.exit(1)
    except requests.HTTPError as exc:
        print(f"\n[ERROR] HTTP {exc.response.status_code}: {exc.response.text[:300]}")
        sys.exit(1)
    except Exception as exc:
        print(f"\n[ERROR] {exc}")
        sys.exit(1)


if __name__ == "__main__":
    main()
