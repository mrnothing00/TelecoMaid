import 'package:flutter_dotenv/flutter_dotenv.dart';

class MapConfig {
  // 1. We removed 'const' and added 'get' and the dotenv lookup
  static String get mapboxAccessToken => dotenv.env['MAPBOX_ACCESS_TOKEN'] ?? '';

  // 2. This one stays const because it's just a normal string
  static const String mapboxStyleId = 'satellite-streets-v12';

  // 3. Keep your tileUrl method exactly as it was!
  static String tileUrl() {
    return 'https://api.mapbox.com/styles/v1/mapbox/$mapboxStyleId/tiles/{z}/{x}/{y}@2x?access_token=$mapboxAccessToken';
  }
}
