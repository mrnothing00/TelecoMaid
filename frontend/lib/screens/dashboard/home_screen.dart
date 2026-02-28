import 'dart:ui'; // For ImageFilter
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../services/auth_service.dart';
import '../../services/draft_service.dart';
import '../../models/project_model.dart';
import '../project/new_project_screen.dart';
import '../project/result_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  late AnimationController _floatingController;

  @override
  void initState() {
    super.initState();
    _floatingController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _floatingController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authService = context.watch<AuthService>();
    final currentUser = authService.currentUser;

    return Scaffold(
      extendBodyBehindAppBar: true,
      // Updated Gradient Floating Action Button
      floatingActionButton: Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF00D9FF), Color(0xFF005C97)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(30),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF00D9FF).withOpacity(0.4),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: FloatingActionButton.extended(
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const NewProjectScreen()),
            );
          },
          backgroundColor: Colors.transparent, // Make transparent to show gradient
          elevation: 0,
          highlightElevation: 0,
          icon: const Icon(Icons.add_rounded, color: Colors.white),
          label: const Text(
            'NEW PROJECT',
            style: TextStyle(
              fontWeight: FontWeight.bold, 
              letterSpacing: 1,
              color: Colors.white
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          // 1. Animated Background
          _buildAnimatedBackground(),

          // 2. Glass Overlay / Content
          SafeArea(
            child: NestedScrollView(
              headerSliverBuilder: (context, innerBoxIsScrolled) => [
                _buildSliverAppBar(context, authService, innerBoxIsScrolled),
              ],
              body: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('projects')
                    .where('userId', isEqualTo: currentUser?.uid)
                    .orderBy('created_at', descending: true)
                    .snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator(color: Color(0xFF00D9FF)));
                  }

                  if (snapshot.hasError) {
                    return _buildErrorState(context, snapshot.error.toString());
                  }

                  final docs = snapshot.data?.docs ?? [];
                  
                  // --- Calculate Analytics (Defaults to 0 if empty) ---
                  final completedDocs = docs.where((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    return (data['status'] as String?)?.toLowerCase() == 'completed';
                  }).toList();
                  final totalProjects = docs.length;
                  final totalDiagrams = completedDocs.length;
                  final totalCost = completedDocs.fold<double>(0, (sum, doc) {
                     final data = doc.data() as Map<String, dynamic>;
                     final bom = data['bill_of_materials'] as Map<String, dynamic>?;
                     return sum + ((bom?['total_cost_rm'] as num?)?.toDouble() ?? 0);
                  });

                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 100), // Extra bottom padding for FAB
                    children: [
                      // 1. Analytics Dashboard Box (Always Visible)
                      _buildAnalyticsDashboard(totalProjects, totalDiagrams, totalCost),
                      
                      const SizedBox(height: 24),
                      
                      const Padding(
                        padding: EdgeInsets.only(left: 8, bottom: 12),
                        child: Text(
                          "Recent Projects",
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1,
                          ),
                        ),
                      ),

                      // 2. Project List OR Empty State inside the list
                      if (docs.isEmpty)
                        _buildInlineEmptyState()
                      else
                        ...docs.map((doc) {
                          final project = ProjectSummary.fromFirestore(doc);
                          return _buildGlassProjectCard(context, project);
                        }),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- BACKGROUND BUILDER ---
  Widget _buildAnimatedBackground() {
    return AnimatedBuilder(
      animation: _floatingController,
      builder: (context, child) {
        return Stack(
          children: [
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft + Alignment(
                    0.2 * math.sin(_floatingController.value * 2 * math.pi),
                    0.2 * math.cos(_floatingController.value * 2 * math.pi)
                  ),
                  end: Alignment.bottomRight,
                  colors: const [
                    Color(0xFF005C97), // Light Blue
                    Color(0xFF363795), // Deep Blue
                  ],
                ),
              ),
            ),
            Positioned(
              top: -50 + (20 * math.sin(_floatingController.value * math.pi)),
              left: -50,
              child: _buildBlurryShape(200, Colors.cyan.withOpacity(0.4)),
            ),
            Positioned(
              bottom: 100,
              right: -60 + (30 * math.cos(_floatingController.value * math.pi)),
              child: _buildBlurryShape(250, Colors.blueAccent.withOpacity(0.4)),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBlurryShape(double size, Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: [
          BoxShadow(color: color, blurRadius: 60, spreadRadius: 10)
        ],
      ),
    );
  }

  // --- ANALYTICS DASHBOARD ---
  Widget _buildAnalyticsDashboard(int totalProjects, int totalDiagrams, double totalCost) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.1),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withOpacity(0.2)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.1),
                blurRadius: 10,
                spreadRadius: 2,
              )
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
               Row(
                 mainAxisAlignment: MainAxisAlignment.spaceBetween,
                 children: [
                   const Text(
                    "Analytics Overview",
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF00D9FF).withOpacity(0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text("Live", style: TextStyle(color: Color(0xFF00D9FF), fontSize: 10, fontWeight: FontWeight.bold)),
                  )
                 ],
               ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: _buildStatItem(
                      "Projects Created",
                      totalProjects.toString(),
                      Icons.folder_open_rounded,
                      Colors.orangeAccent,
                    ),
                  ),
                  Container(width: 1, height: 40, color: Colors.white.withOpacity(0.1)),
                  Expanded(
                    child: _buildStatItem(
                      "Completed",
                      totalDiagrams.toString(),
                      Icons.check_circle_outline,
                      const Color(0xFF2ECC71),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Divider(color: Colors.white.withOpacity(0.1)),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    "Est. Network Investment",
                    style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 12),
                  ),
                  Text(
                    "RM ${totalCost.toStringAsFixed(0)}",
                    style: const TextStyle(
                      color: Color(0xFF2ECC71),
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      fontFamily: 'monospace'
                    ),
                  ),
                ],
              )
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatItem(String label, String value, IconData icon, Color color) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withOpacity(0.15),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(height: 8),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withOpacity(0.6),
            fontSize: 11,
          ),
        ),
      ],
    );
  }

  // --- APP BAR ---
  Widget _buildSliverAppBar(BuildContext context, AuthService authService, bool innerBoxIsScrolled) {
    return SliverAppBar(
      expandedHeight: 100.0,
      floating: true,
      pinned: true,
      backgroundColor: Colors.transparent,
      flexibleSpace: ClipRRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: innerBoxIsScrolled ? 10 : 0, sigmaY: innerBoxIsScrolled ? 10 : 0),
          child: FlexibleSpaceBar(
            centerTitle: false,
            titlePadding: const EdgeInsets.only(left: 16, bottom: 16),
            title: Text(
              'Dashboard',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: innerBoxIsScrolled ? 20 : 24,
              ),
            ),
            background: Container(
              color: innerBoxIsScrolled ? const Color(0xFF0D253F).withOpacity(0.5) : Colors.transparent,
            ),
          ),
        ),
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16.0),
          child: Container(
             decoration: BoxDecoration(
               color: Colors.white.withOpacity(0.1),
               shape: BoxShape.circle,
               border: Border.all(color: Colors.white.withOpacity(0.2))
             ),
             child: IconButton(
              icon: const Icon(Icons.person_outline, color: Colors.white),
              onPressed: () => _showProfileMenu(context, authService),
            ),
          ),
        ),
      ],
    );
  }

  // --- PROJECT CARD ---
  Widget _buildGlassProjectCard(BuildContext context, ProjectSummary project) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withOpacity(0.1)),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () async {
                  if (project.status.toLowerCase() == 'draft') {
                    // Navigate to NewProjectScreen with draft data
                    final pair = project.siteCoordinatesPair;
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => NewProjectScreen(
                          draftId: project.id,
                          initialName: project.projectName,
                          initialStation1: pair?.station1 != null &&
                                  (pair!.station1.latitude != 0 || pair.station1.longitude != 0)
                              ? {'latitude': pair.station1.latitude, 'longitude': pair.station1.longitude}
                              : null,
                          initialStation2: pair?.station2 != null &&
                                  (pair!.station2.latitude != 0 || pair.station2.longitude != 0)
                              ? {'latitude': pair.station2.latitude, 'longitude': pair.station2.longitude}
                              : null,
                        ),
                      ),
                    );
                  } else if (project.status.toLowerCase() == 'completed') {
                    // Load full project and open ResultScreen
                    final data = await DraftService().loadProject(project.id);
                    if (data != null && mounted) {
                      final projectObj = Project.fromJson(data);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ResultScreen(
                            project: projectObj,
                            projectId: project.id,
                          ),
                        ),
                      );
                    } else if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Failed to load project')),
                      );
                    }
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              const Color(0xFF00D9FF).withOpacity(0.2),
                              Colors.blueAccent.withOpacity(0.1),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white.withOpacity(0.1)),
                        ),
                        child: const Icon(Icons.wifi_tethering, color: Color(0xFF00D9FF)),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              project.projectName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _formatDate(project.createdAt),
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.5),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _buildStatusBadge(project.status),
                          const SizedBox(height: 8),
                          GestureDetector(
                            onTap: () => _confirmDeleteProject(context, project.id, project.projectName),
                            child: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                          ),
                        ],
                      )
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    Color color;
    switch (status.toLowerCase()) {
      case 'completed': color = const Color(0xFF2ECC71); break;
      case 'planning': color = Colors.orangeAccent; break;
      case 'failed': color = Colors.redAccent; break;
      default: color = const Color(0xFF00D9FF);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.5), width: 0.5),
      ),
      child: Text(
        status,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  // --- HELPERS ---

  // New Empty State that sits inside the ListView
  Widget _buildInlineEmptyState() {
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.05)),
      ),
      child: Column(
        children: [
          Icon(Icons.dashboard_customize_outlined, size: 50, color: Colors.white.withOpacity(0.2)),
          const SizedBox(height: 16),
          const Text(
            'No Active Projects',
            style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            'Create a new network plan to see details here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 14),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(BuildContext context, String error) {
    return Center(
      child: Text("Error: $error", style: const TextStyle(color: Colors.red)),
    );
  }

  String _formatDate(DateTime date) {
    const months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final min = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';
    return '${months[date.month - 1]} ${date.day}, ${date.year} - $hour:$min $period';
  }

  void _confirmDeleteProject(BuildContext context, String projectId, String projectName) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0D253F),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Project', style: TextStyle(color: Colors.white)),
        content: Text(
          'Delete "$projectName"? This cannot be undone.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.white60)),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await FirebaseFirestore.instance
                  .collection('projects')
                  .doc(projectId)
                  .delete();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Project deleted'),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
  }

  void _showProfileMenu(BuildContext context, AuthService authService) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: const Color(0xFF0D253F).withOpacity(0.9),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.person, color: Color(0xFF00D9FF)),
              title: Text(authService.currentUser?.displayName ?? 'User', style: const TextStyle(color: Colors.white)),
              subtitle: Text(authService.currentUser?.email ?? '', style: const TextStyle(color: Colors.white60)),
            ),
            const Divider(color: Colors.white24),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.redAccent),
              title: const Text('Sign Out', style: TextStyle(color: Colors.redAccent)),
              onTap: () {
                Navigator.pop(context);
                authService.signOut();
              },
            ),
          ],
        ),
      ),
    );
  }
}