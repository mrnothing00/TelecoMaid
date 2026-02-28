"""Google Earth Engine Elevation Service — SRTM 30m DEM for elevation profiles and terrain distance"""
import math
from typing import Dict, List


class ElevationService:
    """Provides elevation profiles and terrain-aware distance using GEE SRTM data."""

    def __init__(self, service_account_key: str = "", project_id: str = ""):
        self._gee_available = False
        self._srtm = None

        if not service_account_key or not project_id:
            raise RuntimeError(
                "GEE configuration missing. Set GEE_SERVICE_ACCOUNT_KEY and GEE_PROJECT_ID in .env"
            )

        import ee
        credentials = ee.ServiceAccountCredentials("", key_file=service_account_key)
        ee.Initialize(credentials, project=project_id)
        self._srtm = ee.Image("USGS/SRTMGL1_003")
        self._gee_available = True
        print("GEE SRTM elevation service initialized")

    @property
    def gee_available(self) -> bool:
        return self._gee_available

    def get_elevation_profile(
        self, lat1: float, lon1: float, lat2: float, lon2: float, num_samples: int = 200
    ) -> List[float]:
        """Sample elevation along a path using GEE SRTM."""
        return self._gee_elevation_profile(lat1, lon1, lat2, lon2, num_samples)

    def _gee_elevation_profile(
        self, lat1: float, lon1: float, lat2: float, lon2: float, num_samples: int
    ) -> List[float]:
        """Fetch elevation profile from GEE SRTM 30m DEM."""
        import ee

        # Build sample points along the path
        coords = []
        for i in range(num_samples):
            t = i / (num_samples - 1)
            lat = lat1 + t * (lat2 - lat1)
            lon = lon1 + t * (lon2 - lon1)
            coords.append([lon, lat])

        # Create FeatureCollection of points for batch sampling
        features = [ee.Feature(ee.Geometry.Point(c)) for c in coords]
        fc = ee.FeatureCollection(features)

        # Sample SRTM at all points in a single request
        sampled = self._srtm.sampleRegions(
            collection=fc,
            scale=30,
            geometries=False,
        )
        results = sampled.getInfo()["features"]

        # Extract elevations, preserving order
        elevations = []
        for f in results:
            elev = f["properties"].get("elevation", 0)
            elevations.append(float(elev) if elev is not None else 0.0)

        # GEE may return fewer results if points fall in ocean/void
        if len(elevations) < num_samples:
            elevations.extend([0.0] * (num_samples - len(elevations)))

        return elevations

    @staticmethod
    def _geodesic_distance_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
        """Haversine formula for geodesic (straight-line) distance."""
        R = 6371.0
        dlat = math.radians(lat2 - lat1)
        dlon = math.radians(lon2 - lon1)
        a = (
            math.sin(dlat / 2) ** 2
            + math.cos(math.radians(lat1))
            * math.cos(math.radians(lat2))
            * math.sin(dlon / 2) ** 2
        )
        return R * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))

    def get_terrain_distance(
        self, lat1: float, lon1: float, lat2: float, lon2: float, num_samples: int = 200
    ) -> Dict:
        """Compute both geodesic and terrain-following distance.

        Terrain distance sums sqrt(deltaH^2 + deltaD^2) for each segment,
        accounting for elevation changes along the path.
        """
        geodesic_km = self._geodesic_distance_km(lat1, lon1, lat2, lon2)
        elevations = self.get_elevation_profile(lat1, lon1, lat2, lon2, num_samples)

        # Compute terrain-following distance
        geodesic_m = geodesic_km * 1000.0
        segment_horiz_m = geodesic_m / (num_samples - 1)

        terrain_total_m = 0.0
        elevation_gain_m = 0.0
        elevation_loss_m = 0.0

        for i in range(1, len(elevations)):
            delta_h = elevations[i] - elevations[i - 1]
            segment_length = math.sqrt(segment_horiz_m ** 2 + delta_h ** 2)
            terrain_total_m += segment_length

            if delta_h > 0:
                elevation_gain_m += delta_h
            else:
                elevation_loss_m += abs(delta_h)

        terrain_km = terrain_total_m / 1000.0

        return {
            "geodesic_distance_km": round(geodesic_km, 3),
            "terrain_distance_km": round(terrain_km, 3),
            "elevation_gain_m": round(elevation_gain_m, 1),
            "elevation_loss_m": round(elevation_loss_m, 1),
            "elevation_profile": elevations,
            "min_elevation_m": round(min(elevations), 1) if elevations else 0.0,
            "max_elevation_m": round(max(elevations), 1) if elevations else 0.0,
            "source": "GEE_SRTM",
        }
