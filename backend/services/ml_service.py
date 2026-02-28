"""ML Service - TensorFlow MobileNetV2 terrain clutter classification"""
import numpy as np
from io import BytesIO
from typing import Tuple

# Global model registry. Populated at app startup via FastAPI lifespan in main.py.
ml_models: dict = {}

_CLUTTER_CLASSES = ['dense_forest', 'open_clearance', 'urban_building']

# Engineering height penalties (metres) added to terrain elevation before Fresnel check
_CLUTTER_PENALTIES = {
    'dense_forest': 15.0,
    'open_clearance': 0.0,
    'urban_building': 30.0,
}


def get_ai_clutter_penalty(lat: float, lon: float, mapbox_token: str) -> Tuple[float, str]:
    """Classify terrain at (lat, lon) and return a clutter height penalty.

    Fetches a 224×224 Mapbox satellite tile, runs the loaded MobileNetV2
    classifier, and maps the predicted class to an engineering penalty.

    Returns:
        (penalty_m, class_label) — e.g. (15.0, 'dense_forest')
        Falls back to (0.0, 'unknown_fallback') on any error so the main
        pipeline never crashes.
    """
    try:
        import requests
        import tensorflow as tf
        from PIL import Image

        # --- 1. Fetch satellite image from Mapbox Static API ---
        url = (
            f"https://api.mapbox.com/styles/v1/mapbox/satellite-v9/static/"
            f"{lon},{lat},16,0,0/224x224?access_token={mapbox_token}"
        )
        response = requests.get(url, timeout=10)
        response.raise_for_status()

        # --- 2. Load image with Pillow ---
        img = Image.open(BytesIO(response.content)).convert("RGB")

        # --- 3. Convert to TF tensor and create a batch of 1 ---
        # Use tf_keras (Keras 2 compat) so preprocessing matches the saved model.
        import tf_keras as _tf_keras
        img_array = _tf_keras.preprocessing.image.img_to_array(img)
        img_array = tf.expand_dims(img_array, axis=0)

        # --- 4. Run inference ---
        predictions = ml_models["clutter"].predict(img_array, verbose=0)
        class_idx = int(np.argmax(predictions[0]))
        detected_class = _CLUTTER_CLASSES[class_idx]

        # --- 5. Map to engineering penalty ---
        penalty = _CLUTTER_PENALTIES[detected_class]
        print(f"AI clutter classification: {detected_class} -> penalty {penalty} m")
        return penalty, detected_class

    except Exception as e:
        print(f"AI clutter penalty failed (using 0.0 fallback): {e}")
        return 0.0, "unknown_fallback"
