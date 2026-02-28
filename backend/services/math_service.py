"""Telecom Math Service - Friis Transmission Equation + LoS Validation + Fresnel Physics"""
import math
from typing import Dict, List, Optional, Tuple

from services.elevation_service import ElevationService


class TelecomMathService:
    def __init__(self, elevation_service: Optional[ElevationService] = None):
        self.speed_of_light = 299792458
        self.elevation_service = elevation_service

    # Antenna options: (diameter_m, gain_dbi)
    ANTENNA_OPTIONS = [
        {"size_m": 0.6, "gain_dbi": 18.0},
        {"size_m": 1.2, "gain_dbi": 24.0},
        {"size_m": 2.4, "gain_dbi": 30.0},
        {"size_m": 3.0, "gain_dbi": 33.0},
    ]

    def calculate_fspl(self, frequency_mhz: float, distance_km: float) -> float:
        """Free Space Path Loss: FSPL(dB) = 20*log10(d) + 20*log10(f) + 32.45"""
        return round(20 * math.log10(distance_km) + 20 * math.log10(frequency_mhz) + 32.45, 2)

    def calculate_link_budget(
        self, frequency_mhz: float, distance_km: float,
        tx_power_dbm: float = 40.0, rx_sensitivity_dbm: float = -110.0,
        tx_antenna_gain_dbi: float = 10.0, rx_antenna_gain_dbi: float = 10.0,
        cable_loss_db: float = 3.0, misc_losses_db: float = 2.0
    ) -> Dict:
        """Calculate link budget using Friis equation"""
        fspl_db = self.calculate_fspl(frequency_mhz, distance_km)
        eirp_dbm = tx_power_dbm + tx_antenna_gain_dbi - cable_loss_db
        rx_power_dbm = eirp_dbm - fspl_db - misc_losses_db + rx_antenna_gain_dbi - cable_loss_db
        fade_margin_db = rx_power_dbm - rx_sensitivity_dbm
        status = "PASS" if fade_margin_db >= 30.0 else "FAIL"
        availability = 99.997 if fade_margin_db >= 30.0 else 99.0 + (fade_margin_db / 30.0) * 0.997

        return {
            "frequency_mhz": frequency_mhz,
            "distance_km": distance_km,
            "fspl_db": round(fspl_db, 2),
            "tx_power_dbm": tx_power_dbm,
            "rx_sensitivity_dbm": rx_sensitivity_dbm,
            "fade_margin_db": round(fade_margin_db, 2),
            "link_availability_percent": round(availability, 3),
            "status": status
        }

    def calculate_fresnel_zone(self, frequency_mhz: float, distance_km: float) -> Dict:
        """Calculate Fresnel zone clearance (max radius at midpoint)"""
        wavelength_m = self.speed_of_light / (frequency_mhz * 1e6)
        distance_m = distance_km * 1000
        # Max Fresnel radius at midpoint: R1 = sqrt(lambda * D / 4)
        fresnel_radius_m = math.sqrt((wavelength_m * distance_m) / 4)
        clearance_m = fresnel_radius_m * 0.6  # 60% clearance standard

        return {
            "frequency_mhz": frequency_mhz,
            "distance_km": distance_km,
            "fresnel_radius_m": round(fresnel_radius_m, 2),
            "clearance_required_m": round(clearance_m, 2)
        }

    def _fresnel_radius_at_point(self, d1_km: float, d2_km: float, total_km: float, frequency_mhz: float) -> float:
        """Per-point 1st Fresnel zone radius: R = 17.32 * sqrt(d1*d2 / (f_ghz * D))"""
        if d1_km <= 0 or d2_km <= 0 or total_km <= 0:
            return 0.0
        f_ghz = frequency_mhz / 1000.0
        return 17.32 * math.sqrt((d1_km * d2_km) / (f_ghz * total_km))

    def select_antenna(self, frequency_mhz: float, distance_km: float, target_fade_margin: float = 30.0) -> Tuple[Dict, Dict]:
        """Select the smallest antenna that achieves the target fade margin"""
        budget = None
        for option in self.ANTENNA_OPTIONS:
            budget = self.calculate_link_budget(
                frequency_mhz, distance_km,
                tx_antenna_gain_dbi=option['gain_dbi'],
                rx_antenna_gain_dbi=option['gain_dbi']
            )
            if budget['fade_margin_db'] >= target_fade_margin:
                return option, budget
        return self.ANTENNA_OPTIONS[-1], budget

    @staticmethod
    def _geodesic_distance_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
        """Haversine formula for geodesic distance"""
        R = 6371.0
        dlat = math.radians(lat2 - lat1)
        dlon = math.radians(lon2 - lon1)
        a = math.sin(dlat / 2) ** 2 + math.cos(math.radians(lat1)) * math.cos(math.radians(lat2)) * math.sin(dlon / 2) ** 2
        return R * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))

    async def _fetch_elevation_profile(self, lat1: float, lon1: float, lat2: float, lon2: float, num_samples: int = 200) -> List[float]:
        """Sample elevation along geodesic path using GEE SRTM."""
        if not self.elevation_service:
            raise RuntimeError("Elevation service (GEE) is not configured. Cannot fetch elevation data.")
        return self.elevation_service.get_elevation_profile(lat1, lon1, lat2, lon2, num_samples)

    async def check_line_of_sight(
        self, lat1: float, lon1: float, lat2: float, lon2: float,
        frequency_mhz: float = 400.0, tower_height_m: float = 40.0,
        clutter_penalty_m: float = 0.0
    ) -> Dict:
        """Full LoS check with per-point Fresnel zone analysis.

        Returns elevation_profile (200 samples), per-point fresnel radii,
        LoS heights, and pass/fail with detailed failure info.
        """
        distance_km = self._geodesic_distance_km(lat1, lon1, lat2, lon2)

        if distance_km > 30.0:
            return {
                "los_pass": False,
                "fresnel_pass": False,
                "distance_km": round(distance_km, 3),
                "elevation_profile": [],
                "los_heights": [],
                "fresnel_radii": [],
                "max_fresnel_radius_m": 0,
                "tower_height_m": tower_height_m,
                "failure_reason": f"Distance {distance_km:.1f} km exceeds 30 km maximum"
            }

        # High-resolution elevation profile
        num_samples = 200
        elevations = await self._fetch_elevation_profile(lat1, lon1, lat2, lon2, num_samples)

        # Apply AI clutter penalty uniformly to terrain before Fresnel check
        if clutter_penalty_m > 0.0:
            elevations = [e + clutter_penalty_m for e in elevations]

        # Tower-top altitudes (ground elevation + antenna height)
        h1 = elevations[0] + tower_height_m
        h2 = elevations[-1] + tower_height_m
        n = len(elevations)

        # LoS line: straight line from tower A top to tower B top
        los_heights = [round(h1 + (h2 - h1) * i / (n - 1), 2) for i in range(n)]

        # Per-point Fresnel radius (varies along path — max at midpoint)
        fresnel_radii = []
        for i in range(n):
            d1_km = distance_km * i / (n - 1)
            d2_km = distance_km - d1_km
            r = self._fresnel_radius_at_point(d1_km, d2_km, distance_km, frequency_mhz)
            fresnel_radii.append(round(r, 2))

        max_fresnel_r = max(fresnel_radii) if fresnel_radii else 0.0

        # Per-point clearance check
        los_pass = True
        fresnel_pass = True
        worst_clearance_m = float('inf')
        worst_point_idx = -1

        for i in range(1, n - 1):  # Skip tower endpoints
            terrain_h = elevations[i]
            los_h = los_heights[i]
            clearance = los_h - terrain_h
            fresnel_r = fresnel_radii[i]

            if terrain_h > los_h:
                los_pass = False
                fresnel_pass = False
                if clearance < worst_clearance_m:
                    worst_clearance_m = clearance
                    worst_point_idx = i
            elif clearance < fresnel_r * 0.6:
                # 60% Fresnel clearance not met
                fresnel_pass = False
                if clearance < worst_clearance_m:
                    worst_clearance_m = clearance
                    worst_point_idx = i

        failure_reason = None
        if not los_pass:
            dist_at_fail = round(distance_km * worst_point_idx / (n - 1), 2) if worst_point_idx >= 0 else 0
            failure_reason = (
                f"Terrain obstructs line of sight at {dist_at_fail} km from Station 1 "
                f"(ground: {elevations[worst_point_idx]:.0f}m, LoS: {los_heights[worst_point_idx]:.0f}m)"
            )
        elif not fresnel_pass:
            dist_at_fail = round(distance_km * worst_point_idx / (n - 1), 2) if worst_point_idx >= 0 else 0
            failure_reason = (
                f"Insufficient Fresnel zone clearance at {dist_at_fail} km from Station 1 "
                f"(clearance: {worst_clearance_m:.1f}m, required: {fresnel_radii[worst_point_idx] * 0.6:.1f}m)"
            )

        # Compute terrain-following distance
        if not self.elevation_service:
            raise RuntimeError("Elevation service (GEE) is not configured. Cannot compute terrain distance.")
        terrain_info = self.elevation_service.get_terrain_distance(lat1, lon1, lat2, lon2)
        terrain_distance_km = terrain_info["terrain_distance_km"]

        return {
            "los_pass": los_pass,
            "fresnel_pass": fresnel_pass,
            "distance_km": round(distance_km, 3),
            "terrain_distance_km": round(terrain_distance_km, 3),
            "elevation_profile": elevations,
            "los_heights": los_heights,
            "fresnel_radii": fresnel_radii,
            "max_fresnel_radius_m": round(max_fresnel_r, 2),
            "tower_height_m": tower_height_m,
            "failure_reason": failure_reason,
        }
