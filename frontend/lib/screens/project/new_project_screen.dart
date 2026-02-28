import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
// ignore: undefined_prefixed_name
import 'dart:ui_web' as ui_web;
import '../../config/map_config.dart';
import '../../services/auth_service.dart';
import '../../services/api_service.dart';
import '../../services/draft_service.dart';
import '../../models/project_model.dart';
import 'result_screen.dart';

class NewProjectScreen extends StatefulWidget {
  final String? draftId;
  final String? initialName;
  final Map<String, double>? initialStation1;
  final Map<String, double>? initialStation2;

  const NewProjectScreen({
    super.key,
    this.draftId,
    this.initialName,
    this.initialStation1,
    this.initialStation2,
  });

  @override
  State<NewProjectScreen> createState() => _NewProjectScreenState();
}

class _NewProjectScreenState extends State<NewProjectScreen> {
  final _formKey = GlobalKey<FormState>();
  final _projectNameController = TextEditingController();

  // Coordinate controllers for tower (station 1) and terminal (station 2)
  final _lat1Controller = TextEditingController();
  final _lng1Controller = TextEditingController();
  final _lat2Controller = TextEditingController();
  final _lng2Controller = TextEditingController();

  // CCR coordinate controllers (for manual coordinate editing)
  final _ccrLatController = TextEditingController();
  final _ccrLngController = TextEditingController();

  static const LatLng _initialCenter = LatLng(30.270278, 47.720000);

  // Stations
  LatLng? _station1;
  LatLng? _station2;
  double? _distanceKm;
  double? _distanceMeters;
  String? _distanceError;
  double? _terrainDistanceKm;
  bool _fetchingTerrainDistance = false;

  XFile? _selectedImage;
  final _picker = ImagePicker();
  bool _isAnalyzing = false;
  String _analysisStatus = '';
  double _analysisProgress = 0.0;

  // AI Sketch analysis state
  bool _isAnalyzingSketch = false;
  String? _sketchAnalysisResult;
  String? _aiSiteDescription;
  Map<String, LatLng>? _aiBuildingCoords;
  Map<String, Map<String, double>>? _aiBuildingBboxes;

  // 4-Step wizard state
  int _currentStep = 0;
  bool _isEditingLocations = false;
  Map<String, LatLng>? _originalBuildingCoords;
  String? _buildingOverlapError;

  // Suppress coord-change → map sync during programmatic updates
  bool _suppressCoordSync = false;

  // Mapbox GL JS iframe bridge
  String _mapInputViewId = '';
  html.IFrameElement? _mapInputIframe;
  bool _mapReady = false;
  bool _mapInitSent = false;
  StreamSubscription<html.MessageEvent>? _messageSubscription;

  // Draft management
  final DraftService _draftService = DraftService();
  String? _currentDraftId;
  bool _isSavingDraft = false;
  Timer? _autoSaveTimer;

  // Step completion getters
  bool get _step1Complete =>
      _aiBuildingCoords != null && _aiBuildingCoords!.isNotEmpty;
  bool get _step2Complete =>
      _station1 != null &&
      _station2 != null &&
      _distanceError == null &&
      !_fetchingTerrainDistance &&
      _terrainDistanceKm != null;
  bool get _step3Complete => _projectNameController.text.trim().isNotEmpty;
  bool get _canAnalyze =>
      _station1 != null &&
      _station2 != null &&
      _distanceError == null &&
      _projectNameController.text.trim().isNotEmpty;

  bool _isStepComplete(int step) {
    switch (step) {
      case 0:
        return _step1Complete;
      case 1:
        return _step2Complete;
      case 2:
        return _step3Complete;
      default:
        return false;
    }
  }

  @override
  void initState() {
    super.initState();
    _currentDraftId = widget.draftId;

    if (widget.initialName != null) {
      _projectNameController.text = widget.initialName!;
    }
    if (widget.initialStation1 != null) {
      _station1 = LatLng(
        widget.initialStation1!['latitude']!,
        widget.initialStation1!['longitude']!,
      );
      _lat1Controller.text = _station1!.latitude.toStringAsFixed(6);
      _lng1Controller.text = _station1!.longitude.toStringAsFixed(6);
    }
    if (widget.initialStation2 != null) {
      _station2 = LatLng(
        widget.initialStation2!['latitude']!,
        widget.initialStation2!['longitude']!,
      );
      _lat2Controller.text = _station2!.latitude.toStringAsFixed(6);
      _lng2Controller.text = _station2!.longitude.toStringAsFixed(6);
    }

    if (_station1 != null && _station2 != null) {
      _calculateDistance();
    }

    // Compute starting step based on draft data
    if (_step3Complete && _step2Complete) {
      _currentStep = 3;
    } else if (_station1 != null && _station2 != null) {
      _currentStep = 2;
    } else if (_station1 != null) {
      _currentStep = 1;
    }

    _lat1Controller.addListener(() => _onCoordChanged(1));
    _lng1Controller.addListener(() => _onCoordChanged(1));
    _lat2Controller.addListener(() => _onCoordChanged(2));
    _lng2Controller.addListener(() => _onCoordChanged(2));
    _ccrLatController.addListener(_onCcrCoordChanged);
    _ccrLngController.addListener(_onCcrCoordChanged);
    _projectNameController.addListener(_tryAutoSave);

    // Register Mapbox GL JS iframe
    _registerMapInputView();
    _messageSubscription = html.window.onMessage.listen(_handleMapMessage);
  }

  @override
  void dispose() {
    _messageSubscription?.cancel();
    _autoSaveTimer?.cancel();
    _projectNameController.dispose();
    _lat1Controller.dispose();
    _lng1Controller.dispose();
    _lat2Controller.dispose();
    _lng2Controller.dispose();
    _ccrLatController.dispose();
    _ccrLngController.dispose();
    super.dispose();
  }

  // ================================================================
  // MAPBOX GL JS IFRAME BRIDGE
  // ================================================================

  void _registerMapInputView() {
    _mapInputViewId = 'map-input-${DateTime.now().millisecondsSinceEpoch}';
    // ignore: undefined_prefixed_name
    ui_web.platformViewRegistry.registerViewFactory(
      _mapInputViewId,
      (int viewId) {
        final iframe = html.IFrameElement()
          ..src = 'map_input.html'
          ..style.border = 'none'
          ..style.width = '100%'
          ..style.height = '100%'
          ..setAttribute('allow', 'webgl; autoplay');
        _mapInputIframe = iframe;
        return iframe;
      },
    );
  }

  void _handleMapMessage(html.MessageEvent event) {
    final data = event.data;
    if (data is! Map) return;

    final type = data['type'] as String?;
    if (type == null) return;

    switch (type) {
      case 'ready':
        _sendInitToMap();
        break;
      case 'map_loaded':
        if (mounted) setState(() => _mapReady = true);
        break;
      case 'terminal_placed':
        final payload = data['payload'] as Map;
        _onTerminalPlaced(
          (payload['lat'] as num).toDouble(),
          (payload['lng'] as num).toDouble(),
        );
        break;
      case 'placement_rejected':
        final payload = data['payload'] as Map;
        final reason = payload['reason'] as String? ?? 'Cannot place here';
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.block, color: Colors.white, size: 18),
                  const SizedBox(width: 10),
                  Expanded(child: Text(reason)),
                ],
              ),
              backgroundColor: Colors.redAccent.withOpacity(0.9),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 3),
            ),
          );
        }
        break;
      case 'marker_dragging':
        final payload = data['payload'] as Map;
        _onBuildingMarkerDragging(
          payload['key'] as String,
          (payload['lat'] as num).toDouble(),
          (payload['lng'] as num).toDouble(),
        );
        break;
      case 'marker_dragged':
        final payload = data['payload'] as Map;
        _onBuildingMarkerDragged(
          payload['key'] as String,
          (payload['lat'] as num).toDouble(),
          (payload['lng'] as num).toDouble(),
        );
        break;
    }
  }

  void _sendToMap(String type, Map<String, dynamic> payload) {
    _mapInputIframe?.contentWindow?.postMessage(
      {'type': type, 'payload': payload},
      '*',
    );
  }

  Future<void> _sendInitToMap() async {
    if (_mapInitSent) return;
    _mapInitSent = true;

    // Build sketch image as data URL
    String? sketchDataUrl;
    if (_selectedImage != null) {
      try {
        final bytes = await _selectedImage!.readAsBytes();
        sketchDataUrl = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      } catch (_) {}
    }

    // Build buildings payload with centroids + bboxes
    final buildingsPayload = <String, dynamic>{};
    if (_aiBuildingCoords != null) {
      for (final key in _aiBuildingCoords!.keys) {
        final coord = _aiBuildingCoords![key]!;
        final bbox = _aiBuildingBboxes?[key] ??
            _defaultBbox(coord.latitude, coord.longitude);
        buildingsPayload[key] = {
          'lat': coord.latitude,
          'lng': coord.longitude,
          'bbox': bbox,
        };
      }
    }

    // Compute center
    final center = _station1 ?? _initialCenter;

    // Compute sketch bounds from all building coords + padding
    List<double>? sketchBounds;
    if (_aiBuildingCoords != null && _aiBuildingCoords!.isNotEmpty) {
      final lats = _aiBuildingCoords!.values.map((c) => c.latitude);
      final lngs = _aiBuildingCoords!.values.map((c) => c.longitude);
      const pad = 0.001;
      sketchBounds = [
        lngs.reduce((a, b) => a < b ? a : b) - pad, // swLng
        lats.reduce((a, b) => a < b ? a : b) - pad, // swLat
        lngs.reduce((a, b) => a > b ? a : b) + pad, // neLng
        lats.reduce((a, b) => a > b ? a : b) + pad, // neLat
      ];
    }

    _sendToMap('init', {
      'token': MapConfig.mapboxAccessToken,
      'buildings': buildingsPayload,
      'sketch_image': sketchDataUrl,
      'sketch_bounds': sketchBounds ?? [],
      'center_lat': center.latitude,
      'center_lng': center.longitude,
      'zoom': _aiBuildingCoords != null ? 17.5 : 14.0,
      'mode': 'place_terminal',
      'terminal': _station2 != null
          ? {'lat': _station2!.latitude, 'lng': _station2!.longitude}
          : null,
    });
  }

  Map<String, double> _defaultBbox(double lat, double lng) {
    const half = 0.0003;
    return {
      'north': lat + half,
      'south': lat - half,
      'east': lng + half,
      'west': lng - half,
    };
  }

  void _onTerminalPlaced(double lat, double lng) {
    _suppressCoordSync = true;
    setState(() {
      _station2 = LatLng(lat, lng);
      _lat2Controller.text = lat.toStringAsFixed(6);
      _lng2Controller.text = lng.toStringAsFixed(6);
      _calculateDistance();
      _checkBuildingOverlap();
    });
    _suppressCoordSync = false;
    _tryAutoSave();
  }

  /// Real-time coordinate update during drag (called on every drag frame).
  void _onBuildingMarkerDragging(String key, double lat, double lng) {
    _suppressCoordSync = true;
    setState(() {
      _aiBuildingCoords![key] = LatLng(lat, lng);
      if (key == 'tower') {
        _station1 = LatLng(lat, lng);
        _lat1Controller.text = lat.toStringAsFixed(6);
        _lng1Controller.text = lng.toStringAsFixed(6);
      }
      if (key == 'CCR') {
        _ccrLatController.text = lat.toStringAsFixed(6);
        _ccrLngController.text = lng.toStringAsFixed(6);
      }
      if (_station2 != null) _calculateDistance();
      _checkBuildingOverlap();
    });
    _suppressCoordSync = false;
  }

  void _onBuildingMarkerDragged(String key, double lat, double lng) {
    _suppressCoordSync = true;
    setState(() {
      _aiBuildingCoords![key] = LatLng(lat, lng);
      if (key == 'tower') {
        _station1 = LatLng(lat, lng);
        _lat1Controller.text = lat.toStringAsFixed(6);
        _lng1Controller.text = lng.toStringAsFixed(6);
      }
      if (key == 'CCR') {
        _ccrLatController.text = lat.toStringAsFixed(6);
        _ccrLngController.text = lng.toStringAsFixed(6);
      }
      if (_station2 != null) _calculateDistance();
      _checkBuildingOverlap();
    });
    _suppressCoordSync = false;
  }

  /// Called when user manually types CCR coordinates.
  void _onCcrCoordChanged() {
    if (_suppressCoordSync) return;
    final lat = double.tryParse(_ccrLatController.text);
    final lng = double.tryParse(_ccrLngController.text);
    if (lat != null && lng != null && _aiBuildingCoords != null) {
      setState(() {
        _aiBuildingCoords!['CCR'] = LatLng(lat, lng);
        _checkBuildingOverlap();
      });
      _sendToMap('move_marker', {'key': 'CCR', 'lat': lat, 'lng': lng});
    }
  }

  // ================================================================
  // BUILDING OVERLAP VALIDATION
  // ================================================================

  /// Minimum distance in meters between any two buildings.
  static const double _minBuildingSeparationMeters = 10.0;

  /// Checks if any two buildings overlap (are too close together).
  /// Also checks against the terminal if placed.
  void _checkBuildingOverlap() {
    if (_aiBuildingCoords == null || _aiBuildingCoords!.length < 2) {
      _buildingOverlapError = null;
      return;
    }

    const dist = Distance();
    final entries = _aiBuildingCoords!.entries.toList();

    // Check building-to-building
    for (int i = 0; i < entries.length; i++) {
      for (int j = i + 1; j < entries.length; j++) {
        final meters = dist.as(
          LengthUnit.Meter,
          entries[i].value,
          entries[j].value,
        );
        if (meters < _minBuildingSeparationMeters) {
          _buildingOverlapError =
              '${entries[i].key} and ${entries[j].key} are overlapping '
              '(${meters.toStringAsFixed(1)}m apart, min ${_minBuildingSeparationMeters.toInt()}m)';
          return;
        }
      }
    }

    // Check building-to-terminal
    if (_station2 != null) {
      for (final entry in entries) {
        final meters = dist.as(
          LengthUnit.Meter,
          entry.value,
          _station2!,
        );
        if (meters < _minBuildingSeparationMeters) {
          _buildingOverlapError = '${entry.key} and Terminal are overlapping '
              '(${meters.toStringAsFixed(1)}m apart, min ${_minBuildingSeparationMeters.toInt()}m)';
          return;
        }
      }
    }

    _buildingOverlapError = null;
  }

  // ================================================================
  // COORDINATE & DISTANCE LOGIC
  // ================================================================

  void _tryAutoSave() {
    _autoSaveTimer?.cancel();
    if (_projectNameController.text.trim().isEmpty) return;
    if (_station1 == null || _station2 == null) return;
    _autoSaveTimer = Timer(const Duration(seconds: 2), () {
      _autoSaveDraft();
    });
  }

  void _onCoordChanged(int station) {
    if (_suppressCoordSync) return;
    final latCtrl = station == 1 ? _lat1Controller : _lat2Controller;
    final lngCtrl = station == 1 ? _lng1Controller : _lng2Controller;
    final lat = double.tryParse(latCtrl.text);
    final lng = double.tryParse(lngCtrl.text);
    if (lat != null && lng != null) {
      setState(() {
        if (station == 1) {
          _station1 = LatLng(lat, lng);
          // Sync tower marker on map
          if (_aiBuildingCoords != null &&
              _aiBuildingCoords!.containsKey('tower')) {
            _aiBuildingCoords!['tower'] = LatLng(lat, lng);
            _sendToMap('move_marker', {'key': 'tower', 'lat': lat, 'lng': lng});
          }
        } else {
          _station2 = LatLng(lat, lng);
          _sendToMap('update_terminal', {'lat': lat, 'lng': lng});
        }
        _calculateDistance();
        _checkBuildingOverlap();
      });
      _tryAutoSave();
    }
  }

  void _calculateDistance() {
    if (_station1 != null && _station2 != null) {
      const dist = Distance();
      final meters = dist.as(LengthUnit.Meter, _station1!, _station2!);
      final km = meters / 1000.0;
      setState(() {
        _distanceKm = km;
        _distanceMeters = meters;
        _distanceError = km > 30.0
            ? 'Distance ${_formatDistance(meters)} exceeds 30 km maximum'
            : null;
      });
      _fetchTerrainDistance();
    }
  }

  Future<void> _fetchTerrainDistance() async {
    if (_station1 == null || _station2 == null) return;
    setState(() => _fetchingTerrainDistance = true);
    try {
      final authService = Provider.of<AuthService>(context, listen: false);
      final token = await authService.currentUser?.getIdToken() ?? '';
      final result = await ApiService().getTerrainDistance(
        lat1: _station1!.latitude,
        lng1: _station1!.longitude,
        lat2: _station2!.latitude,
        lng2: _station2!.longitude,
        idToken: token,
      );
      if (mounted && result != null) {
        setState(() {
          _terrainDistanceKm =
              (result['terrain_distance_km'] as num?)?.toDouble();
          _fetchingTerrainDistance = false;
        });
      }
    } catch (e) {
      print('Terrain distance fetch error: $e');
      if (mounted) setState(() => _fetchingTerrainDistance = false);
    }
  }

  String _formatDistance(double meters) {
    if (meters < 1000) return '${meters.toStringAsFixed(1)} m';
    return '${(meters / 1000).toStringAsFixed(2)} km';
  }

  // ================================================================
  // IMAGE PICK + AI SKETCH ANALYSIS
  // ================================================================

  Future<void> _pickImage() async {
    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 85,
      );
      if (image != null) {
        setState(() {
          _selectedImage = image;
          _sketchAnalysisResult = null;
          _aiSiteDescription = null;
          _aiBuildingCoords = null;
          _aiBuildingBboxes = null;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error picking image: $e')),
        );
      }
    }
  }

  Future<void> _analyzeSketchWithAI() async {
    if (_selectedImage == null) return;

    setState(() {
      _isAnalyzingSketch = true;
      _sketchAnalysisResult = null;
      _aiSiteDescription = null;
    });

    try {
      final authService = context.read<AuthService>();
      final idToken = await authService.getIdToken();
      if (idToken == null) throw Exception('Not authenticated');

      final bytes = await _selectedImage!.readAsBytes();
      final base64Image = base64Encode(bytes);

      final apiService = ApiService();
      final result = await apiService.analyzeSketch(
        imageBase64: base64Image,
        idToken: idToken,
      );

      if (!mounted) return;

      if (result['success'] == true) {
        final buildings = result['buildings'] as Map<String, dynamic>?;
        final description = result['site_description'] as String? ?? '';
        final confidence = result['confidence'] as String? ?? 'medium';

        setState(() => _aiSiteDescription = description);

        if (buildings != null && buildings.isNotEmpty) {
          final parsedCoords = <String, LatLng>{};
          final parsedBboxes = <String, Map<String, double>>{};

          for (final entry in buildings.entries) {
            final bldg = entry.value as Map<String, dynamic>;
            final lat = (bldg['lat'] as num?)?.toDouble();
            final lng = (bldg['lng'] as num?)?.toDouble();

            if (lat != null && lng != null) {
              parsedCoords[entry.key] = LatLng(lat, lng);

              // Parse per-building bbox
              final bboxRaw = bldg['bbox'] as Map<String, dynamic>?;
              if (bboxRaw != null) {
                parsedBboxes[entry.key] = {
                  'north': (bboxRaw['north'] as num).toDouble(),
                  'south': (bboxRaw['south'] as num).toDouble(),
                  'east': (bboxRaw['east'] as num).toDouble(),
                  'west': (bboxRaw['west'] as num).toDouble(),
                };
              } else {
                parsedBboxes[entry.key] = _defaultBbox(lat, lng);
              }
            }
          }

          if (parsedCoords.isNotEmpty) {
            final towerCoord =
                parsedCoords['tower'] ?? parsedCoords.values.first;

            setState(() {
              _aiBuildingCoords = parsedCoords;
              _aiBuildingBboxes = parsedBboxes;
              _station1 = towerCoord;
              _suppressCoordSync = true;
              _lat1Controller.text = towerCoord.latitude.toStringAsFixed(6);
              _lng1Controller.text = towerCoord.longitude.toStringAsFixed(6);
              // Populate CCR controller if available
              final ccrCoord = parsedCoords['CCR'];
              if (ccrCoord != null) {
                _ccrLatController.text = ccrCoord.latitude.toStringAsFixed(6);
                _ccrLngController.text = ccrCoord.longitude.toStringAsFixed(6);
              }
              _suppressCoordSync = false;
              _sketchAnalysisResult =
                  '${parsedCoords.length} buildings plotted (confidence: $confidence)';
            });

            // Re-init map with new data if already loaded
            _mapInitSent = false;
            if (_mapReady) _sendInitToMap();

            if (_station2 != null) _calculateDistance();

            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                      '${parsedCoords.length} buildings plotted! Proceed to Step 2.'),
                  backgroundColor: const Color(0xFF2ECC71).withOpacity(0.9),
                  behavior: SnackBarBehavior.floating,
                  duration: const Duration(seconds: 3),
                ),
              );
            }
          } else {
            setState(() {
              _sketchAnalysisResult =
                  'No coordinates found. Try a clearer or more detailed sketch.';
            });
          }
        } else {
          setState(() {
            _sketchAnalysisResult =
                'No buildings detected. Try a clearer or more detailed sketch.';
          });
        }
      } else {
        setState(() {
          _sketchAnalysisResult =
              'AI could not analyze the image. Try a clearer image.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _sketchAnalysisResult = 'Analysis failed: $e');
      }
    } finally {
      if (mounted) setState(() => _isAnalyzingSketch = false);
    }
  }

  // ================================================================
  // DRAFT & NETWORK ANALYSIS
  // ================================================================

  Future<void> _autoSaveDraft() async {
    final authService = context.read<AuthService>();
    final userId = authService.currentUser?.uid;
    if (userId == null) return;

    final draftId = await _draftService.saveDraft(
      userId: userId,
      draftId: _currentDraftId,
      projectName: _projectNameController.text.trim(),
      station1: _station1 != null
          ? {'latitude': _station1!.latitude, 'longitude': _station1!.longitude}
          : null,
      station2: _station2 != null
          ? {'latitude': _station2!.latitude, 'longitude': _station2!.longitude}
          : null,
    );
    if (draftId != null) _currentDraftId = draftId;
  }

  Future<void> _saveDraft() async {
    if (_projectNameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a project name to save as draft')),
      );
      return;
    }

    setState(() => _isSavingDraft = true);
    await _autoSaveDraft();
    setState(() => _isSavingDraft = false);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Draft saved successfully'),
          backgroundColor: const Color(0xFF2ECC71).withOpacity(0.8),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _analyzeNetwork() async {
    if (!_formKey.currentState!.validate() || !_canAnalyze) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Please complete all steps before analyzing'),
          backgroundColor: Colors.redAccent.withOpacity(0.8),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      _isAnalyzing = true;
      _analysisStatus = 'Authenticating...';
      _analysisProgress = 0.05;
    });

    try {
      final authService = context.read<AuthService>();
      final idToken = await authService.getIdToken();
      final userId = authService.currentUser?.uid;
      if (idToken == null || userId == null)
        throw Exception('Not authenticated');

      if (mounted)
        setState(() {
          _analysisStatus = 'Preparing network diagram...';
          _analysisProgress = 0.10;
        });

      String base64Image = '';
      if (_selectedImage != null) {
        final bytes = await _selectedImage!.readAsBytes();
        base64Image = base64Encode(bytes);
      }

      if (mounted)
        setState(() {
          _analysisStatus = 'AI extracting network topology...';
          _analysisProgress = 0.20;
        });

      // Start a progress simulation for long AI calls
      final progressTimer =
          Stream.periodic(const Duration(milliseconds: 800), (i) => i)
              .listen((i) {
        if (!mounted || !_isAnalyzing) return;
        setState(() {
          if (_analysisProgress < 0.35) {
            _analysisStatus = 'AI analyzing diagram layout...';
            _analysisProgress += 0.02;
          } else if (_analysisProgress < 0.50) {
            _analysisStatus = 'Computing line of sight & elevation...';
            _analysisProgress += 0.02;
          } else if (_analysisProgress < 0.65) {
            _analysisStatus = 'Calculating link budget & Fresnel zone...';
            _analysisProgress += 0.02;
          } else if (_analysisProgress < 0.80) {
            _analysisStatus = 'AI generating BOM & pricing...';
            _analysisProgress += 0.015;
          } else if (_analysisProgress < 0.90) {
            _analysisStatus = 'AI writing telecom philosophy report...';
            _analysisProgress += 0.01;
          } else if (_analysisProgress < 0.95) {
            _analysisStatus = 'Finalizing analysis...';
            _analysisProgress += 0.005;
          }
        });
      });

      final apiService = ApiService();
      final projectJson = await apiService.analyzeNetwork(
        projectName: _projectNameController.text,
        lat1: _station1!.latitude,
        lng1: _station1!.longitude,
        lat2: _station2!.latitude,
        lng2: _station2!.longitude,
        imageBase64: base64Image,
        idToken: idToken,
      );

      progressTimer.cancel();

      if (mounted) {
        setState(() {
          _analysisStatus = 'Complete!';
          _analysisProgress = 1.0;
          _isAnalyzing = false;
        });
        if (projectJson != null) {
          final projectObj = Project.fromJson(projectJson);
          final savedId = await _draftService.saveCompletedProject(
            userId: userId,
            projectData: projectObj.toJson(),
            projectId: _currentDraftId,
          );

          if (mounted) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(
                builder: (_) => ResultScreen(
                  project: projectObj,
                  projectId: savedId,
                ),
              ),
            );
          }
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Analysis failed. Please try again.')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isAnalyzing = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  // ================================================================
  // BUILD - 4-STEP WIZARD
  // ================================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('Create Project',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Stack(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF000000), Color(0xFF050A0E)],
              ),
            ),
          ),
          SafeArea(
            child: Form(
              key: _formKey,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildStepProgressIndicator(),
                    const SizedBox(height: 24),
                    _buildStepCard(
                      stepIndex: 0,
                      title: 'Upload Sketch',
                      subtitle: 'AI-powered site analysis',
                      icon: Icons.auto_awesome,
                      isComplete: _step1Complete,
                      child: _buildStep1Content(),
                    ),
                    const SizedBox(height: 14),
                    _buildStepCard(
                      stepIndex: 1,
                      title: 'Align & Place',
                      subtitle: 'Verify alignment & set Main Terminal',
                      icon: Icons.map_outlined,
                      isComplete: _step2Complete,
                      child: _buildStep2Content(),
                    ),
                    const SizedBox(height: 14),
                    _buildStepCard(
                      stepIndex: 2,
                      title: 'Project Name',
                      subtitle: 'Name and save your project',
                      icon: Icons.folder_open_rounded,
                      isComplete: _step3Complete,
                      child: _buildStep3Content(),
                    ),
                    const SizedBox(height: 14),
                    _buildStepCard(
                      stepIndex: 3,
                      title: 'Analyze Network',
                      subtitle: 'Review and run analysis',
                      icon: Icons.analytics_outlined,
                      isComplete: false,
                      child: _buildStep4Content(),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ================================================================
  // STEP PROGRESS INDICATOR
  // ================================================================

  Widget _buildStepProgressIndicator() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: List.generate(7, (i) {
          if (i.isOdd) {
            final stepBefore = i ~/ 2;
            return Expanded(
              child: Container(
                height: 2,
                decoration: BoxDecoration(
                  gradient: _isStepComplete(stepBefore)
                      ? const LinearGradient(
                          colors: [Color(0xFF2ECC71), Color(0xFF27AE60)])
                      : null,
                  color: _isStepComplete(stepBefore)
                      ? null
                      : Colors.white.withOpacity(0.1),
                ),
              ),
            );
          }

          final step = i ~/ 2;
          final isComplete = _isStepComplete(step);
          final isCurrent = _currentStep == step;

          return GestureDetector(
            onTap: step < _currentStep
                ? () => setState(() => _currentStep = step)
                : null,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: isCurrent
                    ? const LinearGradient(
                        colors: [Color(0xFF00D9FF), Color(0xFF005C97)])
                    : isComplete
                        ? const LinearGradient(
                            colors: [Color(0xFF2ECC71), Color(0xFF27AE60)])
                        : null,
                color: (!isCurrent && !isComplete)
                    ? Colors.white.withOpacity(0.08)
                    : null,
                border: Border.all(
                  color: isCurrent
                      ? const Color(0xFF00D9FF)
                      : isComplete
                          ? const Color(0xFF2ECC71)
                          : Colors.white.withOpacity(0.15),
                  width: isCurrent ? 2 : 1,
                ),
              ),
              child: Center(
                child: isComplete
                    ? const Icon(Icons.check, color: Colors.white, size: 16)
                    : Text('${step + 1}',
                        style: TextStyle(
                          color: isCurrent ? Colors.white : Colors.white54,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        )),
              ),
            ),
          );
        }),
      ),
    );
  }

  // ================================================================
  // GLASSMORPHISM STEP CARD
  // ================================================================

  Widget _buildStepCard({
    required int stepIndex,
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isComplete,
    required Widget child,
  }) {
    final isCurrent = _currentStep == stepIndex;
    final isFuture = _currentStep < stepIndex;
    final isPast = _currentStep > stepIndex;

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 300),
      opacity: isFuture ? 0.4 : 1.0,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            padding: EdgeInsets.all(isCurrent ? 20 : 16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(isCurrent ? 0.1 : 0.05),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isComplete
                    ? const Color(0xFF2ECC71).withOpacity(0.4)
                    : isCurrent
                        ? const Color(0xFF00D9FF).withOpacity(0.4)
                        : Colors.white.withOpacity(0.08),
                width: isCurrent ? 1.5 : 1.0,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: isPast
                      ? () => setState(() => _currentStep = stepIndex)
                      : null,
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          gradient: isComplete
                              ? const LinearGradient(colors: [
                                  Color(0xFF2ECC71),
                                  Color(0xFF27AE60)
                                ])
                              : isCurrent
                                  ? const LinearGradient(colors: [
                                      Color(0xFF00D9FF),
                                      Color(0xFF005C97)
                                    ])
                                  : null,
                          color:
                              isFuture ? Colors.white.withOpacity(0.06) : null,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          isComplete ? Icons.check : icon,
                          color: isFuture ? Colors.white30 : Colors.white,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title,
                                style: TextStyle(
                                  color:
                                      isFuture ? Colors.white38 : Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                )),
                            Text(subtitle,
                                style: TextStyle(
                                  color: Colors.white
                                      .withOpacity(isFuture ? 0.15 : 0.4),
                                  fontSize: 11,
                                )),
                          ],
                        ),
                      ),
                      if (isPast)
                        const Icon(Icons.edit, color: Colors.white24, size: 16),
                    ],
                  ),
                ),
                if (isCurrent) ...[
                  const SizedBox(height: 16),
                  Divider(color: Colors.white.withOpacity(0.08), height: 1),
                  const SizedBox(height: 16),
                  child,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ================================================================
  // STEP 1: UPLOAD SKETCH
  // ================================================================

  Widget _buildStep1Content() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: _isAnalyzingSketch ? null : _pickImage,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: Container(
                height: 180,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _selectedImage != null
                        ? const Color(0xFF2ECC71).withOpacity(0.6)
                        : const Color(0xFF00D9FF).withOpacity(0.2),
                    width: 1.5,
                  ),
                ),
                child: _selectedImage != null
                    ? _buildSelectedImagePreview()
                    : _buildUploadPlaceholder(),
              ),
            ),
          ),
        ),
        if (_selectedImage != null && _sketchAnalysisResult == null) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              onPressed: _isAnalyzingSketch ? null : _analyzeSketchWithAI,
              icon: _isAnalyzingSketch
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.auto_awesome, size: 18),
              label: Text(
                _isAnalyzingSketch
                    ? 'AI analyzing layout and coordinates...'
                    : 'Analyze Sketch with AI',
                style:
                    const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF7C4DFF),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
        if (_sketchAnalysisResult != null) ...[
          const SizedBox(height: 12),
          _buildResultBanner(
            text: _sketchAnalysisResult!,
            isSuccess: _step1Complete,
          ),
        ],
        if (_aiSiteDescription != null && _aiSiteDescription!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.04),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withOpacity(0.08)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.smart_toy, color: Color(0xFF7C4DFF), size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(_aiSiteDescription!,
                      style: TextStyle(
                          color: Colors.white.withOpacity(0.6),
                          fontSize: 11,
                          height: 1.4)),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
        _buildGradientButton(
          label: 'Next',
          enabled: _step1Complete,
          onPressed: () => setState(() => _currentStep = 1),
        ),
      ],
    );
  }

  // ================================================================
  // STEP 2: MAP ALIGNMENT & BUILDING PLACEMENT
  // ================================================================

  Widget _buildStep2Content() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Enlarged Mapbox GL JS map
        _buildMapSection(),
        const SizedBox(height: 12),

        // AI coordinates: locked overlay + building editing
        if (_aiBuildingCoords != null) ...[
          // Fine-tune building positions (above the locked banner)
          if (!_isEditingLocations)
            OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  _isEditingLocations = true;
                  _originalBuildingCoords =
                      Map<String, LatLng>.from(_aiBuildingCoords!);
                });
                _sendToMap('set_mode', {'mode': 'edit_buildings'});
              },
              icon: const Icon(Icons.edit_location_alt, size: 18),
              label: const Text('Fine-tune Building Positions'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF00D9FF),
                side:
                    BorderSide(color: const Color(0xFF00D9FF).withOpacity(0.5)),
                minimumSize: const Size(double.infinity, 44),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),

          // Save/Cancel during building drag
          if (_isEditingLocations) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _aiBuildingCoords =
                            Map<String, LatLng>.from(_originalBuildingCoords!);
                        _isEditingLocations = false;
                        _buildingOverlapError = null;
                        final tower = _aiBuildingCoords?['tower'];
                        if (tower != null) {
                          _station1 = tower;
                          _lat1Controller.text =
                              tower.latitude.toStringAsFixed(6);
                          _lng1Controller.text =
                              tower.longitude.toStringAsFixed(6);
                        }
                        final ccr = _aiBuildingCoords?['CCR'];
                        if (ccr != null) {
                          _ccrLatController.text =
                              ccr.latitude.toStringAsFixed(6);
                          _ccrLngController.text =
                              ccr.longitude.toStringAsFixed(6);
                        }
                      });
                      // Reset markers to original positions in JS
                      _mapInitSent = false;
                      _sendInitToMap();
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      side: const BorderSide(color: Colors.redAccent),
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildGradientButton(
                    label: 'Save',
                    enabled: _buildingOverlapError == null,
                    onPressed: () {
                      setState(() {
                        _isEditingLocations = false;
                        _originalBuildingCoords = null;
                      });
                      _sendToMap('set_mode', {'mode': 'place_terminal'});
                    },
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 12),

          _buildResultBanner(
            text: 'Sketch alignment locked',
            isSuccess: true,
            icon: Icons.lock,
          ),
          const SizedBox(height: 12),

          // Overlap error
          if (_buildingOverlapError != null) ...[
            _buildErrorChip(_buildingOverlapError!),
            const SizedBox(height: 12),
          ],

          // Coordinate display/edit panel
          _buildCoordinateEditPanel(),
          const SizedBox(height: 12),

          if (_distanceKm != null) _buildDistanceChip(),
          if (_distanceError != null) ...[
            const SizedBox(height: 8),
            _buildErrorChip(_distanceError!),
          ],

          const SizedBox(height: 12),

          if (_station2 == null)
            _buildResultBanner(
              text: 'Click the map to place the Main Terminal',
              isSuccess: false,
              icon: Icons.touch_app,
            ),

          const SizedBox(height: 16),

          _buildGradientButton(
            label: 'Next',
            enabled: _step2Complete && _buildingOverlapError == null,
            onPressed: () => setState(() => _currentStep = 2),
          ),
        ],

      ],
    );
  }

  // ================================================================
  // MAP SECTION (Mapbox GL JS iframe)
  // ================================================================

  Widget _buildMapSection() {
    final screenHeight = MediaQuery.of(context).size.height;
    final mapHeight = (screenHeight * 0.65).clamp(450.0, 800.0);

    return Container(
      height: mapHeight,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: _isEditingLocations
              ? Colors.orange.withOpacity(0.5)
              : const Color(0xFF00D9FF).withOpacity(0.3),
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF00D9FF).withOpacity(0.1),
            blurRadius: 20,
            spreadRadius: -5,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            HtmlElementView(viewType: _mapInputViewId),
            if (!_mapReady)
              Container(
                color: const Color(0xFF050A0E),
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: Color(0xFF00D9FF)),
                      SizedBox(height: 16),
                      Text('Loading map...',
                          style:
                              TextStyle(color: Colors.white54, fontSize: 13)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ================================================================
  // COORDINATE EDIT PANEL
  // ================================================================

  Widget _buildCoordinateEditPanel() {
    final hasTower = _aiBuildingCoords?.containsKey('tower') ?? false;
    final hasCCR = _aiBuildingCoords?.containsKey('CCR') ?? false;
    final hasTerminal = _station2 != null;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.pin_drop, color: Color(0xFF00D9FF), size: 16),
              const SizedBox(width: 8),
              Text('Coordinates',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.9),
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  )),
            ],
          ),
          const SizedBox(height: 12),

          // Tower / Main Building
          if (hasTower)
            _buildCoordRow(
              label: 'Tower',
              color: const Color(0xFFEF5350),
              icon: '\u{1F4E1}',
              latController: _lat1Controller,
              lngController: _lng1Controller,
            ),

          if (hasTower && (hasCCR || hasTerminal))
            Divider(color: Colors.white.withOpacity(0.06), height: 16),

          // CCR
          if (hasCCR)
            _buildCoordRow(
              label: 'CCR',
              color: const Color(0xFF00D9FF),
              icon: '\u{1F3E2}',
              latController: _ccrLatController,
              lngController: _ccrLngController,
            ),

          if (hasCCR && hasTerminal)
            Divider(color: Colors.white.withOpacity(0.06), height: 16),

          // Terminal
          if (hasTerminal)
            _buildCoordRow(
              label: 'Terminal',
              color: const Color(0xFFE65100),
              icon: '\u{1F4CD}',
              latController: _lat2Controller,
              lngController: _lng2Controller,
            ),
        ],
      ),
    );
  }

  Widget _buildCoordRow({
    required String label,
    required Color color,
    required String icon,
    required TextEditingController latController,
    required TextEditingController lngController,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Text('$icon $label',
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                )),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: _buildCoordInput(
                controller: latController,
                hint: 'Latitude',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildCoordInput(
                controller: lngController,
                hint: 'Longitude',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCoordInput({
    required TextEditingController controller,
    required String hint,
  }) {
    return SizedBox(
      height: 36,
      child: TextField(
        controller: controller,
        keyboardType:
            const TextInputType.numberWithOptions(decimal: true, signed: true),
        style: const TextStyle(
            color: Colors.white, fontSize: 12, fontFamily: 'monospace'),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle:
              TextStyle(color: Colors.white.withOpacity(0.25), fontSize: 11),
          filled: true,
          fillColor: Colors.white.withOpacity(0.06),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          isDense: true,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Color(0xFF00D9FF), width: 1.5),
          ),
        ),
      ),
    );
  }

  // ================================================================
  // STEP 3: PROJECT NAME
  // ================================================================

  Widget _buildStep3Content() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildDarkTextField(
          controller: _projectNameController,
          label: 'Project Name',
          icon: Icons.folder_open_rounded,
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: _isSavingDraft ? null : _saveDraft,
          icon: _isSavingDraft
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Color(0xFF00D9FF)))
              : const Icon(Icons.save_outlined),
          label: const Text('SAVE AS DRAFT'),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF00D9FF),
            side: const BorderSide(color: Color(0xFF00D9FF)),
            minimumSize: const Size(double.infinity, 44),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 16),
        _buildGradientButton(
          label: 'Next',
          enabled: _step3Complete,
          onPressed: () => setState(() => _currentStep = 3),
        ),
      ],
    );
  }

  // ================================================================
  // STEP 4: ANALYZE NETWORK
  // ================================================================

  Widget _buildStep4Content() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withOpacity(0.1)),
          ),
          child: Column(
            children: [
              _buildSummaryRow('Project', _projectNameController.text,
                  Icons.folder_open_rounded),
              const SizedBox(height: 12),
              _buildSummaryRow(
                'Buildings',
                _aiBuildingCoords != null
                    ? '${_aiBuildingCoords!.length} plotted'
                    : '--',
                Icons.location_city,
              ),
              const SizedBox(height: 12),
              _buildSummaryRow(
                'Distance',
                _distanceMeters != null
                    ? _formatDistance(_distanceMeters!)
                    : '--',
                Icons.straighten,
              ),
              const SizedBox(height: 12),
              _buildSummaryRow(
                'Sketch',
                _selectedImage != null ? 'Uploaded' : 'None',
                Icons.image_outlined,
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        if (_isAnalyzing) ...[
          // Progress bar with status
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF0D1B2A),
              borderRadius: BorderRadius.circular(16),
              border:
                  Border.all(color: const Color(0xFF00D9FF).withOpacity(0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: const Color(0xFF00D9FF),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _analysisStatus,
                        style: const TextStyle(
                          color: Color(0xFF00D9FF),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '${(_analysisProgress * 100).toInt()}%',
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.5),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: _analysisProgress,
                    minHeight: 8,
                    backgroundColor: Colors.white.withOpacity(0.1),
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(Color(0xFF00D9FF)),
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          Container(
            height: 56,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: _canAnalyze
                    ? [const Color(0xFF00D9FF), const Color(0xFF005C97)]
                    : [Colors.grey.shade700, Colors.grey.shade800],
              ),
              borderRadius: BorderRadius.circular(12),
              boxShadow: _canAnalyze
                  ? [
                      BoxShadow(
                        color: const Color(0xFF00D9FF).withOpacity(0.3),
                        blurRadius: 12,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : [],
            ),
            child: ElevatedButton(
              onPressed: !_canAnalyze ? null : _analyzeNetwork,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                disabledBackgroundColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('ANALYZE NETWORK',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      letterSpacing: 1)),
            ),
          ),
        ],
      ],
    );
  }

  // ================================================================
  // SHARED WIDGETS
  // ================================================================

  Widget _buildSelectedImagePreview() {
    return Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.network(_selectedImage!.path, fit: BoxFit.cover),
        ),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.black.withOpacity(0.7)],
            ),
          ),
        ),
        Positioned(
          bottom: 12,
          left: 12,
          child: Row(
            children: [
              const Icon(Icons.image, color: Color(0xFF2ECC71), size: 18),
              const SizedBox(width: 8),
              const Text('Sketch uploaded',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        Positioned(
          top: 8,
          right: 8,
          child: GestureDetector(
            onTap: () => setState(() {
              _selectedImage = null;
              _sketchAnalysisResult = null;
              _aiSiteDescription = null;
              _aiBuildingCoords = null;
              _aiBuildingBboxes = null;
            }),
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.close, color: Colors.white70, size: 16),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildUploadPlaceholder() {
    return CustomPaint(
      painter: DashedBorderPainter(),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFF7C4DFF).withOpacity(0.2),
                  const Color(0xFF00D9FF).withOpacity(0.15),
                ],
              ),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.auto_awesome,
                size: 28, color: Color(0xFF7C4DFF)),
          ),
          const SizedBox(height: 12),
          const Text('Upload Site Sketch for AI Analysis',
              style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13)),
          const SizedBox(height: 4),
          Text('Aerial maps, site plans, diagrams - JPG, PNG',
              style: TextStyle(
                  color: Colors.white.withOpacity(0.4), fontSize: 11)),
        ],
      ),
    );
  }

  Widget _buildResultBanner({
    required String text,
    required bool isSuccess,
    IconData? icon,
  }) {
    final color = isSuccess ? const Color(0xFF2ECC71) : Colors.orange;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Icon(
            icon ?? (isSuccess ? Icons.check_circle : Icons.info_outline),
            color: color,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    color: color, fontSize: 12, fontWeight: FontWeight.w500)),
          ),
        ],
      ),
    );
  }

  Widget _buildDistanceChip() {
    final isError = _distanceError != null;
    final terrainDelta =
        (_terrainDistanceKm != null && _distanceKm != null && _distanceKm! > 0)
            ? ((_terrainDistanceKm! - _distanceKm!) / _distanceKm! * 100)
            : null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: isError
            ? Colors.redAccent.withOpacity(0.15)
            : const Color(0xFF00D9FF).withOpacity(0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isError
              ? Colors.redAccent.withOpacity(0.5)
              : const Color(0xFF00D9FF).withOpacity(0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isError ? Icons.warning_amber : Icons.straighten,
                color: isError ? Colors.redAccent : const Color(0xFF00D9FF),
                size: 18,
              ),
              const SizedBox(width: 10),
              Text(
                'Geodesic: ${_formatDistance(_distanceMeters!)}',
                style: TextStyle(
                  color: isError ? Colors.redAccent : Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (!isError) ...[
                const Spacer(),
                const Icon(Icons.check_circle,
                    color: Color(0xFF2ECC71), size: 18),
              ],
            ],
          ),
          if (_fetchingTerrainDistance) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const SizedBox(width: 28),
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: Colors.white.withOpacity(0.5),
                  ),
                ),
                const SizedBox(width: 8),
                Text('Fetching terrain distance...',
                    style: TextStyle(
                        color: Colors.white.withOpacity(0.5), fontSize: 12)),
              ],
            ),
          ] else if (_terrainDistanceKm != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const SizedBox(width: 28),
                Icon(Icons.terrain,
                    color: Colors.amber.withOpacity(0.8), size: 16),
                const SizedBox(width: 6),
                Text(
                  'Terrain: ${_terrainDistanceKm!.toStringAsFixed(2)} km',
                  style: TextStyle(
                    color: Colors.amber.withOpacity(0.9),
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
                if (terrainDelta != null && terrainDelta.abs() > 0.01) ...[
                  const SizedBox(width: 6),
                  Text(
                    '(${terrainDelta >= 0 ? '+' : ''}${terrainDelta.toStringAsFixed(1)}%)',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.5),
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildErrorChip(String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.redAccent.withOpacity(0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.redAccent.withOpacity(0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Colors.redAccent, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message,
                style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
          ),
        ],
      ),
    );
  }

  Widget _buildGradientButton({
    required String label,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: enabled
              ? [const Color(0xFF00D9FF), const Color(0xFF005C97)]
              : [Colors.grey.shade700, Colors.grey.shade800],
        ),
        borderRadius: BorderRadius.circular(12),
        boxShadow: enabled
            ? [
                BoxShadow(
                  color: const Color(0xFF00D9FF).withOpacity(0.3),
                  blurRadius: 12,
                  offset: const Offset(0, 6),
                ),
              ]
            : [],
      ),
      child: ElevatedButton(
        onPressed: enabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Text(label,
            style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Colors.white,
                letterSpacing: 1)),
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: const Color(0xFF00D9FF), size: 18),
        const SizedBox(width: 12),
        Text(label,
            style:
                TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 13)),
        const Spacer(),
        Text(value,
            style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 13)),
      ],
    );
  }

  Widget _buildDarkTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool isNumber = false,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: isNumber
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: Colors.white.withOpacity(0.7)),
        filled: true,
        fillColor: Colors.white.withOpacity(0.12),
        prefixIcon: Icon(icon, color: const Color(0xFF00D9FF)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withOpacity(0.3)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF00D9FF), width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.redAccent.withOpacity(0.5)),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.redAccent),
        ),
      ),
      validator: (value) => value?.isEmpty ?? true ? 'Required' : null,
    );
  }
}

class DashedBorderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = Colors.white.withOpacity(0.3)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    const double dashWidth = 8;
    const double dashSpace = 8;
    final Path path = Path()
      ..addRRect(RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, size.height),
        const Radius.circular(16),
      ));

    final pathMetrics = path.computeMetrics();
    for (final pathMetric in pathMetrics) {
      double distance = 0.0;
      while (distance < pathMetric.length) {
        canvas.drawPath(
          pathMetric.extractPath(distance, distance + dashWidth),
          paint,
        );
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
