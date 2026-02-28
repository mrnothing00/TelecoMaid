import 'package:cloud_firestore/cloud_firestore.dart';

// ==============================================================================
// 1. PROJECT SUMMARY (For Lists/Cards)
// ==============================================================================
class ProjectSummary {
  final String id;
  final String projectName;
  final DateTime createdAt;
  final String status;
  final SiteCoordinates? siteCoordinates;
  final SiteCoordinatesPair? siteCoordinatesPair;
  final double? totalCostRm;

  ProjectSummary({
    required this.id,
    required this.projectName,
    required this.createdAt,
    required this.status,
    this.siteCoordinates,
    this.siteCoordinatesPair,
    this.totalCostRm,
  });

  factory ProjectSummary.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;

    SiteCoordinatesPair? pair;
    if (data['station_1'] != null && data['station_2'] != null) {
      pair = SiteCoordinatesPair(
        station1: SiteCoordinates.fromMap(data['station_1']),
        station2: SiteCoordinates.fromMap(data['station_2']),
      );
    }

    return ProjectSummary(
      id: doc.id,
      projectName: data['project_name'] ?? 'Untitled Project',
      status: data['status'] ?? 'draft',
      totalCostRm:
          (data['bill_of_materials']?['total_cost_rm'] as num?)?.toDouble(),
      createdAt: (data['created_at'] is Timestamp)
          ? (data['created_at'] as Timestamp).toDate()
          : DateTime.now(),
      siteCoordinates: data['site_coordinates'] != null
          ? SiteCoordinates.fromMap(data['site_coordinates'])
          : null,
      siteCoordinatesPair: pair,
    );
  }
}

// ==============================================================================
// 2. DETAILED PROJECT (For Result Screen)
// ==============================================================================
class Project {
  final String projectName;
  final String analysisSummary;
  final SiteCoordinatesPair siteCoordinatesPair;
  final String mermaidDiagram;
  final LinkBudget linkBudget;
  final FresnelZone fresnelZone;
  final List<EquipmentNode> equipmentNodes;
  final List<Map<String, dynamic>> networkEdges;
  final List<BOMItem> bom;
  final double totalCostRm;
  final LosResult? losResult;
  final TelecomPhilosophy? telecomPhilosophy;

  Project({
    required this.projectName,
    required this.analysisSummary,
    required this.siteCoordinatesPair,
    required this.mermaidDiagram,
    required this.linkBudget,
    required this.fresnelZone,
    required this.equipmentNodes,
    this.networkEdges = const [],
    required this.bom,
    required this.totalCostRm,
    this.losResult,
    this.telecomPhilosophy,
  });

  factory Project.fromJson(Map<String, dynamic> json) {
    // Support both old single-coordinate and new two-point format
    SiteCoordinatesPair pair;
    if (json['site_coordinates'] != null &&
        json['site_coordinates']['station_1'] != null) {
      pair = SiteCoordinatesPair.fromMap(json['site_coordinates']);
    } else {
      // Fallback: old format with single lat/lng
      final coords =
          SiteCoordinates.fromMap(json['site_coordinates'] ?? {});
      pair = SiteCoordinatesPair(station1: coords, station2: coords);
    }

    return Project(
      projectName: json['project_name'] ?? 'New Project',
      analysisSummary: json['summary'] ?? 'No summary available.',
      siteCoordinatesPair: pair,
      mermaidDiagram: json['network_topology']?['mermaid_diagram'] ??
          'graph TD\nError[No Diagram]',
      linkBudget: LinkBudget.fromMap(json['link_budget'] ?? {}),
      fresnelZone: FresnelZone.fromMap(json['fresnel_zone'] ?? {}),
      equipmentNodes: (json['network_topology']?['nodes'] as List? ?? [])
          .map((n) => EquipmentNode.fromMap(n))
          .toList(),
      networkEdges: (json['network_topology']?['edges'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      bom: (json['bill_of_materials']?['items'] as List? ?? [])
          .map((i) => BOMItem.fromMap(i))
          .toList(),
      totalCostRm:
          (json['bill_of_materials']?['total_cost_rm'] as num?)?.toDouble() ??
              0.0,
      losResult: json['los_result'] != null
          ? LosResult.fromMap(json['los_result'])
          : null,
      telecomPhilosophy: json['telecom_philosophy'] != null
          ? TelecomPhilosophy.fromMap(json['telecom_philosophy'])
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'project_name': projectName,
      'summary': analysisSummary,
      'site_coordinates': {
        'station_1': siteCoordinatesPair.station1.toMap(),
        'station_2': siteCoordinatesPair.station2.toMap(),
      },
      'station_1': siteCoordinatesPair.station1.toMap(),
      'station_2': siteCoordinatesPair.station2.toMap(),
      'network_topology': {
        'mermaid_diagram': mermaidDiagram,
        'edges': networkEdges,
        'nodes': equipmentNodes
            .map((n) => {
                  'id': n.id,
                  'name': n.name,
                  'type': n.type,
                  'location': n.location,
                })
            .toList(),
      },
      'link_budget': {
        'frequency_mhz': linkBudget.frequencyMhz,
        'distance_km': linkBudget.distanceKm,
        'fspl_db': linkBudget.fsplDb,
        'tx_power_dbm': linkBudget.txPowerDbm,
        'rx_sensitivity_dbm': linkBudget.rxSensitivityDbm,
        'fade_margin_db': linkBudget.fadeMarginDb,
        'link_availability_percent': linkBudget.linkAvailabilityPercent,
        'status': linkBudget.status,
        'antenna_size_m': linkBudget.antennaSizeM,
      },
      'fresnel_zone': {
        'frequency_mhz': fresnelZone.frequencyMhz,
        'distance_km': fresnelZone.distanceKm,
        'clearance_required_m': fresnelZone.clearanceRequiredMeters,
      },
      'bill_of_materials': {
        'items': bom
            .map((i) => {
                  'category': i.category,
                  'item_name': i.itemName,
                  'unit_price_rm': i.totalPriceRm,
                  'supplier': i.supplier,
                  'notes': i.notes,
                })
            .toList(),
        'total_cost_rm': totalCostRm,
      },
      'los_result': losResult != null
          ? {
              'los_pass': losResult!.losPass,
              'fresnel_pass': losResult!.fresnelPass,
              'distance_km': losResult!.distanceKm,
              'terrain_distance_km': losResult!.terrainDistanceKm,
              'elevation_profile': losResult!.elevationProfile,
              'max_fresnel_radius_m': losResult!.maxFresnelRadiusM,
              'failure_reason': losResult!.failureReason,
            }
          : null,
      'telecom_philosophy': telecomPhilosophy != null
          ? {
              'external_comms': telecomPhilosophy!.externalComms,
              'internal_comms': telecomPhilosophy!.internalComms,
              'cable_routing': telecomPhilosophy!.cableRouting,
              'link_budget_detail': telecomPhilosophy!.linkBudgetDetail,
              'fresnel_result': telecomPhilosophy!.fresnelResult,
            }
          : null,
    };
  }
}

// ==============================================================================
// 3. SUPPORTING CLASSES
// ==============================================================================

class SiteCoordinates {
  final double latitude;
  final double longitude;

  SiteCoordinates({required this.latitude, required this.longitude});

  factory SiteCoordinates.fromMap(Map<String, dynamic> map) {
    return SiteCoordinates(
      latitude: (map['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (map['longitude'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toMap() =>
      {'latitude': latitude, 'longitude': longitude};
}

class SiteCoordinatesPair {
  final SiteCoordinates station1;
  final SiteCoordinates station2;

  SiteCoordinatesPair({required this.station1, required this.station2});

  factory SiteCoordinatesPair.fromMap(Map<String, dynamic> map) {
    return SiteCoordinatesPair(
      station1: SiteCoordinates.fromMap(map['station_1'] ?? {}),
      station2: SiteCoordinates.fromMap(map['station_2'] ?? {}),
    );
  }
}

class LinkBudget {
  final double frequencyMhz;
  final double distanceKm;
  final double fsplDb;
  final double txPowerDbm;
  final double rxSensitivityDbm;
  final double fadeMarginDb;
  final double linkAvailabilityPercent;
  final String status;
  final double? antennaSizeM;

  LinkBudget({
    required this.frequencyMhz,
    required this.distanceKm,
    required this.fsplDb,
    required this.txPowerDbm,
    required this.rxSensitivityDbm,
    required this.fadeMarginDb,
    required this.linkAvailabilityPercent,
    required this.status,
    this.antennaSizeM,
  });

  factory LinkBudget.fromMap(Map<String, dynamic> map) {
    return LinkBudget(
      frequencyMhz: (map['frequency_mhz'] as num?)?.toDouble() ?? 0.0,
      distanceKm: (map['distance_km'] as num?)?.toDouble() ?? 0.0,
      fsplDb: (map['fspl_db'] as num?)?.toDouble() ?? 0.0,
      txPowerDbm: (map['tx_power_dbm'] as num?)?.toDouble() ?? 0.0,
      rxSensitivityDbm:
          (map['rx_sensitivity_dbm'] as num?)?.toDouble() ?? 0.0,
      fadeMarginDb: (map['fade_margin_db'] as num?)?.toDouble() ?? 0.0,
      linkAvailabilityPercent:
          (map['link_availability_percent'] as num?)?.toDouble() ?? 0.0,
      status: map['status'] ?? 'UNKNOWN',
      antennaSizeM: (map['antenna_size_m'] as num?)?.toDouble(),
    );
  }
}

class FresnelZone {
  final double frequencyMhz;
  final double distanceKm;
  final double clearanceRequiredMeters;

  FresnelZone({
    required this.frequencyMhz,
    required this.distanceKm,
    required this.clearanceRequiredMeters,
  });

  factory FresnelZone.fromMap(Map<String, dynamic> map) {
    return FresnelZone(
      frequencyMhz: (map['frequency_mhz'] as num?)?.toDouble() ?? 0.0,
      distanceKm: (map['distance_km'] as num?)?.toDouble() ?? 0.0,
      clearanceRequiredMeters:
          (map['clearance_required_m'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class EquipmentNode {
  final String id;
  final String name;
  final String type;
  final String? location;

  EquipmentNode(
      {required this.id,
      required this.name,
      required this.type,
      this.location});

  factory EquipmentNode.fromMap(Map<String, dynamic> map) {
    return EquipmentNode(
      id: map['id'] ?? '',
      name: map['name'] ?? 'Unknown Device',
      type: map['type'] ?? 'General',
      location: map['location'],
    );
  }
}

class BOMItem {
  final String category;
  final String itemName;
  final double? totalPriceRm;
  final String? supplier;
  final String? notes;

  BOMItem({
    required this.category,
    required this.itemName,
    this.totalPriceRm,
    this.supplier,
    this.notes,
  });

  factory BOMItem.fromMap(Map<String, dynamic> map) {
    return BOMItem(
      category: map['category'] ?? 'General',
      itemName: map['item_name'] ?? 'Item',
      totalPriceRm: (map['unit_price_rm'] as num?)?.toDouble(),
      supplier: map['supplier'],
      notes: map['notes'],
    );
  }
}

// ==============================================================================
// 4. LoS & TELECOM PHILOSOPHY
// ==============================================================================

class LosResult {
  final bool losPass;
  final bool fresnelPass;
  final double distanceKm;
  final double terrainDistanceKm;
  final List<double> elevationProfile;
  final List<double> losHeights;
  final List<double> fresnelRadii;
  final double maxFresnelRadiusM;
  final double towerHeightM;
  final String? failureReason;

  LosResult({
    required this.losPass,
    required this.fresnelPass,
    required this.distanceKm,
    required this.terrainDistanceKm,
    required this.elevationProfile,
    required this.losHeights,
    required this.fresnelRadii,
    required this.maxFresnelRadiusM,
    required this.towerHeightM,
    this.failureReason,
  });

  factory LosResult.fromMap(Map<String, dynamic> map) {
    final distKm = (map['distance_km'] as num?)?.toDouble() ?? 0.0;
    return LosResult(
      losPass: map['los_pass'] ?? false,
      fresnelPass: map['fresnel_pass'] ?? false,
      distanceKm: distKm,
      terrainDistanceKm: (map['terrain_distance_km'] as num?)?.toDouble() ?? distKm,
      elevationProfile: (map['elevation_profile'] as List?)
              ?.map((e) => (e as num).toDouble())
              .toList() ??
          [],
      losHeights: (map['los_heights'] as List?)
              ?.map((e) => (e as num).toDouble())
              .toList() ??
          [],
      fresnelRadii: (map['fresnel_radii'] as List?)
              ?.map((e) => (e as num).toDouble())
              .toList() ??
          [],
      maxFresnelRadiusM:
          (map['max_fresnel_radius_m'] as num?)?.toDouble() ?? 0.0,
      towerHeightM:
          (map['tower_height_m'] as num?)?.toDouble() ?? 40.0,
      failureReason: map['failure_reason'],
    );
  }
}

class TelecomPhilosophy {
  final Map<String, dynamic> externalComms;
  final Map<String, dynamic> internalComms;
  final Map<String, dynamic> cableRouting;
  final Map<String, dynamic> linkBudgetDetail;
  final Map<String, dynamic> fresnelResult;

  TelecomPhilosophy({
    required this.externalComms,
    required this.internalComms,
    required this.cableRouting,
    required this.linkBudgetDetail,
    required this.fresnelResult,
  });

  factory TelecomPhilosophy.fromMap(Map<String, dynamic> map) {
    return TelecomPhilosophy(
      externalComms:
          Map<String, dynamic>.from(map['external_comms'] ?? {}),
      internalComms:
          Map<String, dynamic>.from(map['internal_comms'] ?? {}),
      cableRouting:
          Map<String, dynamic>.from(map['cable_routing'] ?? {}),
      linkBudgetDetail:
          Map<String, dynamic>.from(map['link_budget_detail'] ?? {}),
      fresnelResult:
          Map<String, dynamic>.from(map['fresnel_result'] ?? {}),
    );
  }
}
