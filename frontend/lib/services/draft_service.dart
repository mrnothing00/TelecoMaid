import 'package:cloud_firestore/cloud_firestore.dart';

class DraftService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// Save or update a draft. Returns the draft document ID.
  Future<String?> saveDraft({
    required String userId,
    String? draftId,
    required String projectName,
    Map<String, double>? station1,
    Map<String, double>? station2,
  }) async {
    try {
      final data = <String, dynamic>{
        'userId': userId,
        'project_name': projectName,
        'station_1': station1,
        'station_2': station2,
        'updated_at': FieldValue.serverTimestamp(),
        'status': 'draft',
      };

      if (draftId != null) {
        await _firestore.collection('projects').doc(draftId).update(data);
        return draftId;
      } else {
        data['created_at'] = FieldValue.serverTimestamp();
        final doc = await _firestore.collection('projects').add(data);
        return doc.id;
      }
    } catch (e) {
      print('DraftService error: $e');
      return null;
    }
  }

  /// Save a completed project analysis to Firestore.
  Future<String?> saveCompletedProject({
    required String userId,
    required Map<String, dynamic> projectData,
    String? projectId,
  }) async {
    try {
      final data = <String, dynamic>{
        ...projectData,
        'userId': userId,
        'status': 'completed',
        'updated_at': FieldValue.serverTimestamp(),
      };

      if (projectId != null) {
        await _firestore.collection('projects').doc(projectId).update(data);
        return projectId;
      } else {
        data['created_at'] = FieldValue.serverTimestamp();
        final doc = await _firestore.collection('projects').add(data);
        return doc.id;
      }
    } catch (e) {
      print('DraftService.saveCompletedProject error: $e');
      return null;
    }
  }

  /// Load a completed project by document ID.
  Future<Map<String, dynamic>?> loadProject(String projectId) async {
    try {
      final doc =
          await _firestore.collection('projects').doc(projectId).get();
      if (doc.exists) return doc.data();
      return null;
    } catch (e) {
      print('DraftService.loadProject error: $e');
      return null;
    }
  }
}
