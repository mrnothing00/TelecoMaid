import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import '../../config/map_config.dart';
import '../../models/project_model.dart';
import '../../services/auth_service.dart';
import '../../services/draft_service.dart';
import 'new_project_screen.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

class ResultScreen extends StatefulWidget {
  final Project project;
  final String? projectId;

  const ResultScreen({super.key, required this.project, this.projectId});

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late final String _mapViewId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    _mapViewId =
        'map3d-${widget.project.projectName.hashCode}-${DateTime.now().millisecondsSinceEpoch}';
    _registerMapView();
  }

  void _registerMapView() {
    final pair = widget.project.siteCoordinatesPair;
    final s1Lat = pair.station1.latitude;
    final s1Lng = pair.station1.longitude;
    final s2Lat = pair.station2.latitude;
    final s2Lng = pair.station2.longitude;

    final geodesicKm = widget.project.losResult?.distanceKm ?? 0.0;
    final terrainKm = widget.project.losResult?.terrainDistanceKm ?? geodesicKm;

    final params = 's1lat=$s1Lat&s1lng=$s1Lng&s2lat=$s2Lat&s2lng=$s2Lng'
        '&token=${MapConfig.mapboxAccessToken}'
        '&geodesic_km=${geodesicKm.toStringAsFixed(3)}'
        '&terrain_km=${terrainKm.toStringAsFixed(3)}';
    final mapUrl = 'map_view.html?$params';

    // ignore: undefined_prefixed_name
    ui_web.platformViewRegistry.registerViewFactory(
      _mapViewId,
      (int viewId) {
        final iframe = html.IFrameElement()
          ..src = mapUrl
          ..style.border = 'none'
          ..style.width = '100%'
          ..style.height = '100%'
          ..setAttribute('allow', 'webgl; autoplay');
        return iframe;
      },
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(110),
        child: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF0D253F).withOpacity(0.5),
                border: Border(
                  bottom: BorderSide(color: Colors.white.withOpacity(0.08)),
                ),
              ),
              child: SafeArea(
                child: Column(
                  children: [
                    // Top row: back button, title, action buttons
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.arrow_back,
                                color: Colors.white),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                          Expanded(
                            child: Text(
                              widget.project.projectName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          _buildGlassIconButton(
                            icon: Icons.refresh,
                            color: const Color(0xFFFF9800),
                            tooltip: 'Regenerate',
                            onPressed: _handleRegenerate,
                          ),
                          const SizedBox(width: 6),
                          _buildGlassIconButton(
                            icon: Icons.save,
                            color: const Color(0xFF2ECC71),
                            tooltip: 'Save',
                            onPressed: _handleSave,
                          ),
                          const SizedBox(width: 6),
                          _buildGlassIconButton(
                            icon: Icons.home,
                            color: const Color(0xFF00D9FF),
                            tooltip: 'Dashboard',
                            onPressed: _handleExitToDashboard,
                          ),
                          const SizedBox(width: 6),
                          _buildGlassIconButton(
                            icon: Icons.description,
                            color: const Color(0xFF00D9FF),
                            tooltip: 'Generate full report',
                            onPressed: _exportPdf,
                          ),
                          const SizedBox(width: 4),
                        ],
                      ),
                    ),
                    // Tab bar
                    TabBar(
                      controller: _tabController,
                      indicatorColor: const Color(0xFF00D9FF),
                      indicatorWeight: 3,
                      isScrollable: true,
                      labelColor: const Color(0xFF00D9FF),
                      unselectedLabelColor: Colors.white60,
                      labelStyle: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13),
                      tabs: const [
                        Tab(text: 'Overview'),
                        Tab(text: 'Telecom Philosophy'),
                        Tab(text: 'Link Budget'),
                        Tab(text: 'Map'),
                        Tab(text: 'BOM'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          // Animated gradient background matching dashboard
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF005C97),
                  Color(0xFF363795),
                ],
              ),
            ),
          ),
          // Blurry accent shapes
          Positioned(
            top: -60,
            right: -40,
            child: Container(
              width: 200,
              height: 200,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.cyan.withOpacity(0.3),
                boxShadow: [
                  BoxShadow(
                      color: Colors.cyan.withOpacity(0.3),
                      blurRadius: 60,
                      spreadRadius: 10),
                ],
              ),
            ),
          ),
          Positioned(
            bottom: 60,
            left: -50,
            child: Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.blueAccent.withOpacity(0.3),
                boxShadow: [
                  BoxShadow(
                      color: Colors.blueAccent.withOpacity(0.3),
                      blurRadius: 60,
                      spreadRadius: 10),
                ],
              ),
            ),
          ),
          // Content
          SafeArea(
            child: TabBarView(
              controller: _tabController,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _buildOverviewTab(),
                _buildTelecomPhilosophyTab(),
                _buildLinkBudgetTab(),
                _buildMapTab(),
                _buildBOMTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGlassIconButton({
    required IconData icon,
    required Color color,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: color.withOpacity(0.15),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withOpacity(0.4)),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
      ),
    );
  }

  // ============================================================
  // PDF EXPORT — Telecommunication Philosophy Report
  // ============================================================
  Future<void> _exportPdf() async {
    // Show loading while fonts download and PDF generates
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      await _generatePdf();
    } finally {
      if (mounted) Navigator.of(context).pop(); // dismiss loading
    }
  }

  Future<void> _generatePdf() async {
    final project = widget.project;

    // Load Unicode-safe fonts
    final baseFont = await PdfGoogleFonts.notoSansRegular();
    final boldFont = await PdfGoogleFonts.notoSansBold();
    final italicFont = await PdfGoogleFonts.notoSansItalic();
    final boldItalicFont = await PdfGoogleFonts.notoSansBoldItalic();
    final pdfTheme = pw.ThemeData.withFont(
      base: baseFont,
      bold: boldFont,
      italic: italicFont,
      boldItalic: boldItalicFont,
    );

    final pdf = pw.Document(theme: pdfTheme);

    // Professional WHITE color palette — formal engineering document
    const headerBg =
        PdfColor.fromInt(0xFF1B3A5C); // deep navy for table headers
    const cardBg = PdfColor.fromInt(0xFFF5F6F8); // light grey for cards
    const accent = PdfColor.fromInt(0xFF0077B6); // professional blue accent
    const green = PdfColor.fromInt(0xFF27AE60);
    const red = PdfColor.fromInt(0xFFE74C3C);
    const orange = PdfColor.fromInt(0xFFE67E22);
    const textDark = PdfColor.fromInt(0xFF1A1A1A); // main text
    const textMid = PdfColor.fromInt(0xFF555555); // labels
    const textLight = PdfColor.fromInt(0xFF333333); // sub-headings
    const borderColor = PdfColor.fromInt(0xFFCCCCCC); // table/card borders
    const altRowBg = PdfColor.fromInt(0xFFEEF1F5); // alternating row

    pw.TextStyle heading(double size, {PdfColor color = accent}) =>
        pw.TextStyle(
          fontSize: size,
          fontWeight: pw.FontWeight.bold,
          color: color,
        );
    pw.TextStyle labelStyle() => pw.TextStyle(fontSize: 9, color: textMid);
    pw.TextStyle valueStyle({PdfColor color = textDark}) =>
        pw.TextStyle(fontSize: 9, color: color, fontWeight: pw.FontWeight.bold);
    pw.TextStyle bodyStyle() =>
        const pw.TextStyle(fontSize: 9, color: textDark);

    final now = DateTime.now();
    final dateStr = '${now.day.toString().padLeft(2, '0')}/'
        '${now.month.toString().padLeft(2, '0')}/${now.year}';

    pw.Widget sectionHeading(String text) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8, top: 14),
          child: pw.Column(children: [
            pw.Row(children: [
              pw.Container(width: 4, height: 16, color: accent),
              pw.SizedBox(width: 8),
              pw.Text(text, style: heading(13)),
            ]),
            pw.SizedBox(height: 4),
            pw.Divider(color: accent, thickness: 0.5),
          ]),
        );

    pw.Widget tableCell(String text,
            {bool isHeader = false,
            pw.Alignment align = pw.Alignment.centerLeft,
            PdfColor? color}) =>
        pw.Container(
          alignment: align,
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: pw.Text(
            text,
            style: pw.TextStyle(
              fontSize: isHeader ? 9 : 8.5,
              fontWeight: isHeader ? pw.FontWeight.bold : pw.FontWeight.normal,
              color: color ?? (isHeader ? PdfColors.white : textDark),
            ),
          ),
        );

    pw.Widget passFailBadge(bool pass) => pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: pw.BoxDecoration(
            color: pass
                ? const PdfColor.fromInt(0x332ECC71)
                : const PdfColor.fromInt(0x33E74C3C),
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: pw.Text(pass ? 'PASS' : 'FAIL',
              style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                  color: pass ? green : red)),
        );

    pw.Widget infoRow(String lbl, String val, {PdfColor? valColor}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 2),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                width: 140,
                child: pw.Text(lbl, style: labelStyle()),
              ),
              pw.Expanded(
                child: pw.Text(val,
                    style: valueStyle(color: valColor ?? textDark)),
              ),
            ],
          ),
        );

    pw.Widget card(List<pw.Widget> children) => pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 8),
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(
            color: cardBg,
            borderRadius: pw.BorderRadius.circular(6),
            border: pw.Border.all(color: borderColor, width: 0.5),
          ),
          child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: children),
        );

    // Footer builder
    pw.Widget footer(pw.Context ctx) => pw.Container(
          alignment: pw.Alignment.center,
          margin: const pw.EdgeInsets.only(top: 8),
          padding: const pw.EdgeInsets.only(top: 6),
          decoration: const pw.BoxDecoration(
            border:
                pw.Border(top: pw.BorderSide(color: borderColor, width: 0.3)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('TelcoMaid - AI-Powered Telecom Network Planning',
                  style: pw.TextStyle(fontSize: 7, color: textMid)),
              pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                  style: pw.TextStyle(fontSize: 7, color: textMid)),
            ],
          ),
        );

    final tp = project.telecomPhilosophy;
    final lb = project.linkBudget;
    final fz = project.fresnelZone;
    final los = project.losResult;

    // ================================================================
    // PAGE 1: COVER — Title, Project Info, Date, Executive Summary
    // ================================================================
    final summaryText = project.analysisSummary.trim().isEmpty
        ? 'This Telecommunication Philosophy Report provides a comprehensive analysis of the DMR radio link between the Compressor Station and Main Terminal for project "${project.projectName}". The report covers site details, equipment specifications, link budget analysis, Fresnel zone clearance, network topology, and a detailed bill of materials with estimated costs.'
        : project.analysisSummary;

    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      footer: (ctx) => pw.Container(
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: borderColor, width: 0.5)),
        ),
        padding: const pw.EdgeInsets.only(top: 8),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('TelcoMaid Report — ${project.projectName}',
                style: pw.TextStyle(fontSize: 7, color: textMid)),
            pw.Text('Generated: $dateStr',
                style: pw.TextStyle(fontSize: 7, color: textMid)),
          ],
        ),
      ),
      build: (ctx) => [
        pw.SizedBox(height: 60),
        pw.Container(
          padding: const pw.EdgeInsets.all(2),
          decoration: const pw.BoxDecoration(
            border: pw.Border(left: pw.BorderSide(color: accent, width: 4)),
          ),
          child: pw.Padding(
            padding: const pw.EdgeInsets.only(left: 12),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('TELECOMMUNICATION',
                    style: heading(32, color: textDark)),
                pw.Text('PHILOSOPHY REPORT', style: heading(32, color: accent)),
              ],
            ),
          ),
        ),
        pw.SizedBox(height: 40),
        pw.Divider(color: accent, thickness: 2),
        pw.SizedBox(height: 24),
        infoRow('Project Name', project.projectName),
        infoRow('Date', dateStr),
        infoRow('Generated By', 'TelcoMaid AI Engine'),
        pw.SizedBox(height: 24),
        pw.Divider(color: borderColor, thickness: 0.5),
        pw.SizedBox(height: 16),
        pw.Text('SITE OVERVIEW', style: heading(11, color: textLight)),
        pw.SizedBox(height: 10),
        card([
          infoRow(
              'Station 1 - Compressor Station',
              '${project.siteCoordinatesPair.station1.latitude.toStringAsFixed(6)}°N, '
                  '${project.siteCoordinatesPair.station1.longitude.toStringAsFixed(6)}°E'),
          infoRow(
              'Station 2 - Main Terminal',
              '${project.siteCoordinatesPair.station2.latitude.toStringAsFixed(6)}°N, '
                  '${project.siteCoordinatesPair.station2.longitude.toStringAsFixed(6)}°E'),
          infoRow('Link Distance', '${lb.distanceKm} km'),
          infoRow('Link Frequency', '${lb.frequencyMhz} MHz'),
        ]),
      ],
    ));

    // ================================================================
    // PAGE 2: EXECUTIVE SUMMARY (dedicated page)
    // ================================================================
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      footer: (ctx) => pw.Container(
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: borderColor, width: 0.5)),
        ),
        padding: const pw.EdgeInsets.only(top: 8),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('TelcoMaid Report — ${project.projectName}',
                style: pw.TextStyle(fontSize: 7, color: textMid)),
            pw.Text('Generated: $dateStr',
                style: pw.TextStyle(fontSize: 7, color: textMid)),
          ],
        ),
      ),
      build: (ctx) => [
        pw.Text('Executive Summary', style: heading(18)),
        pw.Divider(color: accent, thickness: 1),
        pw.SizedBox(height: 12),
        card([pw.Text(summaryText, style: bodyStyle())]),
      ],
    ));

    // ================================================================
    // PAGE 2: SITE DETAILS & EQUIPMENT (MultiPage for overflow)
    // ================================================================
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      header: (ctx) => ctx.pageNumber > 0 && ctx.pagesCount > 1
          ? pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 10),
              child: pw.Text('Site Details & Equipment (continued)',
                  style: pw.TextStyle(fontSize: 9, color: textMid)),
            )
          : pw.SizedBox(),
      footer: (ctx) => pw.Container(
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: borderColor, width: 0.5)),
        ),
        padding: const pw.EdgeInsets.only(top: 8),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('TelcoMaid Report — ${project.projectName}',
                style: pw.TextStyle(fontSize: 7, color: textMid)),
            pw.Text('Generated: $dateStr',
                style: pw.TextStyle(fontSize: 7, color: textMid)),
          ],
        ),
      ),
      build: (ctx) => [
        pw.Text('Site Details & Equipment', style: heading(18)),
        pw.Divider(color: accent, thickness: 1),

        // Station coordinate tables
        sectionHeading('Station Coordinates'),
        pw.Table(
          border: pw.TableBorder.all(color: borderColor, width: 0.5),
          columnWidths: {
            0: const pw.FlexColumnWidth(2.5),
            1: const pw.FlexColumnWidth(2),
            2: const pw.FlexColumnWidth(2),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: headerBg),
              children: [
                tableCell('Station', isHeader: true),
                tableCell('Latitude (°N)',
                    isHeader: true, align: pw.Alignment.center),
                tableCell('Longitude (°E)',
                    isHeader: true, align: pw.Alignment.center),
              ],
            ),
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: PdfColors.white),
              children: [
                tableCell('Station 1 - Compressor Station'),
                tableCell(
                    project.siteCoordinatesPair.station1.latitude
                        .toStringAsFixed(6),
                    align: pw.Alignment.center),
                tableCell(
                    project.siteCoordinatesPair.station1.longitude
                        .toStringAsFixed(6),
                    align: pw.Alignment.center),
              ],
            ),
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: altRowBg),
              children: [
                tableCell('Station 2 - Main Terminal'),
                tableCell(
                    project.siteCoordinatesPair.station2.latitude
                        .toStringAsFixed(6),
                    align: pw.Alignment.center),
                tableCell(
                    project.siteCoordinatesPair.station2.longitude
                        .toStringAsFixed(6),
                    align: pw.Alignment.center),
              ],
            ),
          ],
        ),

        // Equipment & Materials
        sectionHeading('Equipment & Materials'),
        pw.Table(
          border: pw.TableBorder.all(color: borderColor, width: 0.5),
          columnWidths: {
            0: const pw.FlexColumnWidth(0.8),
            1: const pw.FlexColumnWidth(3),
            2: const pw.FlexColumnWidth(2),
            3: const pw.FlexColumnWidth(2),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: headerBg),
              children: [
                tableCell('No.', isHeader: true),
                tableCell('Equipment', isHeader: true),
                tableCell('Type', isHeader: true),
                tableCell('Location', isHeader: true),
              ],
            ),
            ...project.equipmentNodes.asMap().entries.map((entry) {
              final i = entry.key;
              final node = entry.value;
              final bgColor = i.isEven ? PdfColors.white : altRowBg;
              return pw.TableRow(
                decoration: pw.BoxDecoration(color: bgColor),
                children: [
                  tableCell('${i + 1}'),
                  tableCell(node.name),
                  tableCell(node.type),
                  tableCell(node.location ?? '-'),
                ],
              );
            }),
          ],
        ),

        // Communication Systems
        sectionHeading('Communication Systems'),
        card([
          pw.Text('External Communications - DMR Digital Radio',
              style: pw.TextStyle(
                  fontSize: 10, fontWeight: pw.FontWeight.bold, color: accent)),
          pw.SizedBox(height: 6),
          infoRow('Type', tp?.externalComms['type'] ?? 'DMR Digital Radio'),
          infoRow('Frequency Band',
              tp?.externalComms['frequency_band'] ?? 'UHF 400 MHz'),
          infoRow(
              'Purpose',
              tp?.externalComms['purpose'] ??
                  'External link between Compressor Station and Main Terminal'),
          if (tp?.externalComms['selected_antenna_m'] != null)
            infoRow('Selected Antenna',
                '${tp!.externalComms['selected_antenna_m']}m diameter'),
        ]),
        pw.SizedBox(height: 6),
        card([
          pw.Text('Internal Communications - VHF FM Radio',
              style: pw.TextStyle(
                  fontSize: 10, fontWeight: pw.FontWeight.bold, color: accent)),
          pw.SizedBox(height: 6),
          infoRow('Type', tp?.internalComms['type'] ?? 'VHF FM Radio'),
          infoRow('Frequency Band',
              tp?.internalComms['frequency_band'] ?? 'VHF 136-174 MHz'),
          infoRow('Purpose',
              tp?.internalComms['purpose'] ?? 'Internal site communication'),
        ]),

        // Cable Routing
        sectionHeading('Cable Routing'),
        pw.Table(
          border: pw.TableBorder.all(color: borderColor, width: 0.5),
          columnWidths: {
            0: const pw.FlexColumnWidth(2.5),
            1: const pw.FlexColumnWidth(2),
            2: const pw.FlexColumnWidth(2),
            3: const pw.FlexColumnWidth(2),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: headerBg),
              children: [
                tableCell('Cable Type', isHeader: true),
                tableCell('From', isHeader: true),
                tableCell('To', isHeader: true),
                tableCell('Routing', isHeader: true),
              ],
            ),
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: PdfColors.white),
              children: [
                tableCell('Fiber Optic Cable (FOC)'),
                tableCell((tp?.cableRouting['internal_foc'] as Map?)?['from'] ??
                    'Security Room & FAR'),
                tableCell(
                    (tp?.cableRouting['internal_foc'] as Map?)?['to'] ?? 'CCR'),
                tableCell('Cable trays'),
              ],
            ),
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: altRowBg),
              children: [
                tableCell('Coaxial Cable (LMR-400)'),
                tableCell((tp?.cableRouting['coax'] as Map?)?['from'] ?? 'CCR'),
                tableCell((tp?.cableRouting['coax'] as Map?)?['to'] ??
                    'Antenna Mast'),
                tableCell('Cable trays'),
              ],
            ),
          ],
        ),
      ],
    ));

    // ================================================================
    // PAGE 3: LINK BUDGET ANALYSIS & ANTENNA OPTIONS
    // ================================================================
    final antennaOptions = [
      {'size': 0.6, 'gain': 18.0},
      {'size': 1.2, 'gain': 24.0},
      {'size': 2.4, 'gain': 30.0},
      {'size': 3.0, 'gain': 33.0},
    ];
    final selectedAntenna = lb.antennaSizeM;

    pdf.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      build: (ctx) => pw.Container(
        color: PdfColors.white,
        padding: const pw.EdgeInsets.all(40),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('Link Budget Analysis', style: heading(18)),
            pw.Divider(color: accent, thickness: 1),

            // DMR Link Parameters
            sectionHeading('DMR Radio Link Parameters'),
            card([
              infoRow('Operating Frequency', '${lb.frequencyMhz} MHz'),
              infoRow('Link Distance', '${lb.distanceKm} km'),
              infoRow('Free Space Path Loss (FSPL)', '${lb.fsplDb} dB'),
              infoRow('Transmit Power', '${lb.txPowerDbm} dBm'),
              infoRow('Receiver Sensitivity', '${lb.rxSensitivityDbm} dBm'),
              if (selectedAntenna != null)
                infoRow('Selected Antenna', '${selectedAntenna}m diameter'),
            ]),

            // Antenna Options Comparison Table
            sectionHeading('Antenna Size Comparison'),
            pw.Table(
              border: pw.TableBorder.all(color: borderColor, width: 0.5),
              columnWidths: {
                0: const pw.FlexColumnWidth(1.5),
                1: const pw.FlexColumnWidth(1.5),
                2: const pw.FlexColumnWidth(2),
                3: const pw.FlexColumnWidth(2),
                4: const pw.FlexColumnWidth(2),
                5: const pw.FlexColumnWidth(1.2),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: headerBg),
                  children: [
                    tableCell('Antenna',
                        isHeader: true, align: pw.Alignment.center),
                    tableCell('Gain',
                        isHeader: true, align: pw.Alignment.center),
                    tableCell('Fade Margin',
                        isHeader: true, align: pw.Alignment.center),
                    tableCell('Availability',
                        isHeader: true, align: pw.Alignment.center),
                    tableCell('Fresnel Zone',
                        isHeader: true, align: pw.Alignment.center),
                    tableCell('Status',
                        isHeader: true, align: pw.Alignment.center),
                  ],
                ),
                ...antennaOptions.map((opt) {
                  final size = opt['size'] as double;
                  final gain = opt['gain'] as double;
                  final isSelected = selectedAntenna == size;
                  final bgColor = isSelected
                      ? const PdfColor.fromInt(0xFFE8F5E9)
                      : (antennaOptions.indexOf(opt).isEven
                          ? PdfColors.white
                          : altRowBg);
                  // Simplified estimate: fade margin scales with antenna gain difference
                  final baseGain = 18.0;
                  final gainDelta = gain - baseGain;
                  final estFadeMargin = lb.fadeMarginDb + gainDelta * 2;
                  final estAvailability = estFadeMargin >= 30
                      ? 99.999
                      : (estFadeMargin >= 20 ? 99.99 : 99.9);
                  final fresnelOk = los?.fresnelPass ?? true;

                  return pw.TableRow(
                    decoration: pw.BoxDecoration(color: bgColor),
                    children: [
                      tableCell('${size}m',
                          align: pw.Alignment.center,
                          color: isSelected ? green : textDark),
                      tableCell('${gain} dBi', align: pw.Alignment.center),
                      tableCell('${estFadeMargin.toStringAsFixed(1)} dB',
                          align: pw.Alignment.center,
                          color: estFadeMargin >= 30 ? green : orange),
                      tableCell('${estAvailability}%',
                          align: pw.Alignment.center,
                          color: estAvailability >= 99.997 ? green : orange),
                      pw.Container(
                        alignment: pw.Alignment.center,
                        padding: const pw.EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        child: passFailBadge(fresnelOk),
                      ),
                      pw.Container(
                        alignment: pw.Alignment.center,
                        padding: const pw.EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        child: isSelected
                            ? pw.Text('SELECTED',
                                style: pw.TextStyle(
                                    fontSize: 7,
                                    fontWeight: pw.FontWeight.bold,
                                    color: green))
                            : pw.Text('-',
                                style:
                                    pw.TextStyle(fontSize: 8, color: textMid)),
                      ),
                    ],
                  );
                }),
              ],
            ),

            // Link Status Summary
            sectionHeading('Link Status Summary'),
            card([
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Fade Margin', style: labelStyle()),
                  pw.Row(children: [
                    pw.Text('${lb.fadeMarginDb} dB  ',
                        style: valueStyle(
                            color: lb.fadeMarginDb >= 30 ? green : red)),
                    passFailBadge(lb.fadeMarginDb >= 30),
                  ]),
                ],
              ),
              pw.SizedBox(height: 4),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Link Availability (target: 99.997%)',
                      style: labelStyle()),
                  pw.Row(children: [
                    pw.Text('${lb.linkAvailabilityPercent}%  ',
                        style: valueStyle(
                            color: lb.linkAvailabilityPercent >= 99.997
                                ? green
                                : red)),
                    passFailBadge(lb.linkAvailabilityPercent >= 99.997),
                  ]),
                ],
              ),
              pw.SizedBox(height: 8),
              pw.Center(
                child: pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                      horizontal: 24, vertical: 8),
                  decoration: pw.BoxDecoration(
                    color: lb.status == 'PASS'
                        ? const PdfColor.fromInt(0x332ECC71)
                        : const PdfColor.fromInt(0x33E74C3C),
                    borderRadius: pw.BorderRadius.circular(6),
                    border: pw.Border.all(
                        color: lb.status == 'PASS' ? green : red, width: 1),
                  ),
                  child: pw.Text('OVERALL LINK STATUS: ${lb.status}',
                      style: pw.TextStyle(
                          fontSize: 12,
                          fontWeight: pw.FontWeight.bold,
                          color: lb.status == 'PASS' ? green : red)),
                ),
              ),
            ]),

            // Fresnel Zone
            sectionHeading('Fresnel Zone Clearance'),
            card([
              infoRow('Frequency', '${fz.frequencyMhz} MHz'),
              infoRow('Distance', '${fz.distanceKm} km'),
              infoRow('60% Fresnel Radius', '${fz.clearanceRequiredMeters} m'),
              if (los != null) ...[
                pw.SizedBox(height: 4),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('Line of Sight', style: labelStyle()),
                    passFailBadge(los.losPass),
                  ],
                ),
                pw.SizedBox(height: 2),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('Fresnel Zone 100% Clear', style: labelStyle()),
                    passFailBadge(los.fresnelPass),
                  ],
                ),
                if (los.failureReason != null) ...[
                  pw.SizedBox(height: 6),
                  pw.Container(
                    padding: const pw.EdgeInsets.all(6),
                    decoration: pw.BoxDecoration(
                      color: const PdfColor.fromInt(0x33E74C3C),
                      borderRadius: pw.BorderRadius.circular(4),
                    ),
                    child: pw.Text('Warning: ${los.failureReason}',
                        style: pw.TextStyle(fontSize: 8, color: red)),
                  ),
                ],
              ],
            ]),

            pw.Spacer(),
            footer(ctx),
          ],
        ),
      ),
    ));

    // ================================================================
    // PAGE 4: COSTING — Bill of Materials (MultiPage for overflow)
    // ================================================================
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      header: (ctx) => ctx.pageNumber > 0 && ctx.pagesCount > 1
          ? pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 10),
              child: pw.Text('Costing - Bill of Materials (continued)',
                  style: pw.TextStyle(fontSize: 9, color: textMid)),
            )
          : pw.SizedBox(),
      footer: (ctx) => pw.Container(
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: borderColor, width: 0.5)),
        ),
        padding: const pw.EdgeInsets.only(top: 8),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('TelcoMaid Report — ${project.projectName}',
                style: pw.TextStyle(fontSize: 7, color: textMid)),
            pw.Text('Generated: $dateStr',
                style: pw.TextStyle(fontSize: 7, color: textMid)),
          ],
        ),
      ),
      build: (ctx) => [
        pw.Text('Costing - Bill of Materials', style: heading(18)),
        pw.Divider(color: accent, thickness: 1),
        pw.SizedBox(height: 12),

        // BOM Table
        pw.Table(
          border: pw.TableBorder.all(color: borderColor, width: 0.5),
          columnWidths: {
            0: const pw.FlexColumnWidth(0.8),
            1: const pw.FlexColumnWidth(3.5),
            2: const pw.FlexColumnWidth(2),
            3: const pw.FlexColumnWidth(1.8),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: headerBg),
              children: [
                tableCell('No.', isHeader: true, align: pw.Alignment.center),
                tableCell('Item Description', isHeader: true),
                tableCell('Category', isHeader: true),
                tableCell('Est. Cost (RM)',
                    isHeader: true, align: pw.Alignment.centerRight),
              ],
            ),
            ...project.bom.asMap().entries.map((entry) {
              final i = entry.key;
              final item = entry.value;
              final bgColor = i.isEven ? PdfColors.white : altRowBg;
              return pw.TableRow(
                decoration: pw.BoxDecoration(color: bgColor),
                children: [
                  tableCell('${i + 1}', align: pw.Alignment.center),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                        horizontal: 8, vertical: 6),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(item.itemName,
                            style:
                                pw.TextStyle(fontSize: 8.5, color: textDark)),
                        if (item.supplier != null)
                          pw.Text('Supplier: ${item.supplier}',
                              style: pw.TextStyle(fontSize: 7, color: textMid)),
                        if (item.notes != null)
                          pw.Text(item.notes!,
                              style: pw.TextStyle(
                                  fontSize: 7,
                                  color: textMid,
                                  fontStyle: pw.FontStyle.italic)),
                      ],
                    ),
                  ),
                  tableCell(item.category),
                  tableCell(
                    item.totalPriceRm != null
                        ? item.totalPriceRm!.toStringAsFixed(2)
                        : '-',
                    align: pw.Alignment.centerRight,
                  ),
                ],
              );
            }),
          ],
        ),

        pw.SizedBox(height: 16),

        // Total Cost
        pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(
            color: const PdfColor.fromInt(0xFFE8F5E9),
            borderRadius: pw.BorderRadius.circular(8),
            border: pw.Border.all(color: green, width: 1),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('TOTAL ESTIMATED PROJECT COST',
                  style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                      color: textDark)),
              pw.Text('RM ${project.totalCostRm.toStringAsFixed(2)}',
                  style: pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                      color: green)),
            ],
          ),
        ),

        pw.SizedBox(height: 20),

        // Disclaimer
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: cardBg,
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: pw.Text(
            'Note: All costs are estimated based on current market pricing for Malaysian '
            'Ringgit (RM). Actual costs may vary depending on supplier, quantity, '
            'installation complexity, and project-specific requirements. '
            'This report is generated by the TelcoMaid AI engine for planning purposes.',
            style: pw.TextStyle(
                fontSize: 7, color: textMid, fontStyle: pw.FontStyle.italic),
          ),
        ),
      ],
    ));

    // ================================================================
    // PAGE 5 (OPTIONAL): SITE MAP APPENDIX
    // ================================================================
    pw.MemoryImage? mapImage;
    try {
      final s1 = project.siteCoordinatesPair.station1;
      final s2 = project.siteCoordinatesPair.station2;

      // Offset constant matching map_view.html D=0.001
      const d = 0.001;
      final twr1Lng = s1.longitude - d * 0.8;
      final twr1Lat = s1.latitude - d * 0.1;
      final ccrLng = s1.longitude + d * 0.6;
      final ccrLat = s1.latitude + d * 0.6;
      final farLng = s1.longitude + d * 0.8;
      final farLat = s1.latitude - d * 0.5;
      final secLng = s1.longitude - d * 0.5;
      final secLat = s1.latitude + d * 0.8;

      // Cable paths: sec>ccr, far>ccr, ccr>twr1, twr1>twr2(s2)
      final focPath =
          'path-2+FFD700-0.9(${secLng}%2C${secLat}%2C${ccrLng}%2C${ccrLat}),'
          'path-2+FFD700-0.9(${farLng}%2C${farLat}%2C${ccrLng}%2C${ccrLat})';
      final coaxPath =
          'path-2+FF9800-0.9(${ccrLng}%2C${ccrLat}%2C${twr1Lng}%2C${twr1Lat})';
      final dmrPath =
          'path-3+00D9FF-0.8(${twr1Lng}%2C${twr1Lat}%2C${s2.longitude}%2C${s2.latitude})';

      // Facility markers
      final markers = [
        'pin-l-1+1565C0(${s1.longitude},${s1.latitude})', // Station 1
        'pin-l-2+E65100(${s2.longitude},${s2.latitude})', // Station 2
        'pin-s-communications-tower+FF6B35($twr1Lng,$twr1Lat)', // Tower 1
        'pin-s-building+00838F($ccrLng,$ccrLat)', // CCR
        'pin-s-warehouse+2E7D32($farLng,$farLat)', // FAR
        'pin-s-police+C62828($secLng,$secLat)', // Security
      ];

      final overlays = [...markers, focPath, coaxPath, dmrPath].join(',');

      // BBox: encompass ALL facility coords (not just s1/s2)
      final allLngs = [
        s1.longitude,
        s2.longitude,
        twr1Lng,
        ccrLng,
        farLng,
        secLng
      ];
      final allLats = [
        s1.latitude,
        s2.latitude,
        twr1Lat,
        ccrLat,
        farLat,
        secLat
      ];
      final minLng = allLngs.reduce((a, b) => a < b ? a : b);
      final maxLng = allLngs.reduce((a, b) => a > b ? a : b);
      final minLat = allLats.reduce((a, b) => a < b ? a : b);
      final maxLat = allLats.reduce((a, b) => a > b ? a : b);

      // Padding: ~100px at 800x600@2x ≈ 6.25% of viewport per side in degrees
      final lngSpan = maxLng - minLng;
      final latSpan = maxLat - minLat;
      final pad = (lngSpan > latSpan ? lngSpan : latSpan) * 0.35;
      final padLng = pad < 0.0004 ? 0.0004 : pad;
      final padLat = pad < 0.0004 ? 0.0004 : pad;

      // Use bbox viewport: [minLng,minLat,maxLng,maxLat]
      final viewport =
          '[${(minLng - padLng).toStringAsFixed(6)},${(minLat - padLat).toStringAsFixed(6)},'
          '${(maxLng + padLng).toStringAsFixed(6)},${(maxLat + padLat).toStringAsFixed(6)}]';
      final mapUrl =
          'https://api.mapbox.com/styles/v1/mapbox/satellite-streets-v12/static/'
          '$overlays/$viewport/800x600@2x?padding=80&access_token=${MapConfig.mapboxAccessToken}';
      final resp = await http.get(Uri.parse(mapUrl));
      if (resp.statusCode == 200) {
        mapImage = pw.MemoryImage(resp.bodyBytes);
      }
    } catch (_) {}

    pdf.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      build: (ctx) => pw.Container(
        color: PdfColors.white,
        padding: const pw.EdgeInsets.all(40),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text('Appendix - Site Map', style: heading(18)),
            pw.Divider(color: accent, thickness: 1),
            pw.SizedBox(height: 16),
            if (mapImage != null)
              pw.Expanded(
                child: pw.Center(
                  child: pw.Container(
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: accent, width: 1.5),
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.ClipRRect(
                      horizontalRadius: 5,
                      verticalRadius: 5,
                      child: pw.Image(mapImage, fit: pw.BoxFit.contain),
                    ),
                  ),
                ),
              )
            else
              pw.Expanded(
                child: pw.Center(
                  child: pw.Container(
                    width: 480,
                    height: 360,
                    decoration: pw.BoxDecoration(
                      color: cardBg,
                      border: pw.Border.all(color: borderColor),
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.Center(
                      child: pw.Text('Satellite map image unavailable',
                          style: pw.TextStyle(color: textMid, fontSize: 11)),
                    ),
                  ),
                ),
              ),
            pw.SizedBox(height: 16),
            pw.Table(
              border: pw.TableBorder.all(color: borderColor, width: 0.5),
              columnWidths: {
                0: const pw.FlexColumnWidth(2),
                1: const pw.FlexColumnWidth(3),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: headerBg),
                  children: [
                    tableCell('Reference', isHeader: true),
                    tableCell('Value', isHeader: true),
                  ],
                ),
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.white),
                  children: [
                    tableCell('Station 1 (Compressor)'),
                    tableCell(
                        '${project.siteCoordinatesPair.station1.latitude.toStringAsFixed(6)}°N, '
                        '${project.siteCoordinatesPair.station1.longitude.toStringAsFixed(6)}°E'),
                  ],
                ),
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: altRowBg),
                  children: [
                    tableCell('Station 2 (Main Terminal)'),
                    tableCell(
                        '${project.siteCoordinatesPair.station2.latitude.toStringAsFixed(6)}°N, '
                        '${project.siteCoordinatesPair.station2.longitude.toStringAsFixed(6)}°E'),
                  ],
                ),
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.white),
                  children: [
                    tableCell('Link Distance'),
                    tableCell('${lb.distanceKm} km'),
                  ],
                ),
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: altRowBg),
                  children: [
                    tableCell('Map Style'),
                    tableCell('Mapbox Satellite Streets v12'),
                  ],
                ),
              ],
            ),
            pw.Spacer(),
            pw.Divider(color: borderColor, thickness: 0.3),
            pw.SizedBox(height: 6),
            pw.Center(
              child: pw.Text(
                  'End of Report - Generated by TelcoMaid AI-Powered Telecom Network Planning Engine',
                  style: pw.TextStyle(fontSize: 7, color: textMid)),
            ),
            pw.SizedBox(height: 2),
            footer(ctx),
          ],
        ),
      ),
    ));

    await Printing.layoutPdf(
      name: '${project.projectName}_Telecom_Philosophy_Report.pdf',
      onLayout: (format) => pdf.save(),
    );
  }

  // ============================================================
  // TAB 1: OVERVIEW
  // ============================================================
  Widget _buildOverviewTab() {
    final pair = widget.project.siteCoordinatesPair;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Project Coordinates Details
          _buildSectionTitle('Project Coordinates'),
          _buildDashboardCard(
            child: Table(
              border: TableBorder.all(
                  color: Colors.white.withOpacity(0.15), width: 0.5),
              columnWidths: const {
                0: FlexColumnWidth(2.5),
                1: FlexColumnWidth(2),
                2: FlexColumnWidth(2),
              },
              children: [
                _tableHeaderRow(['Station', 'Latitude', 'Longitude']),
                _tableDataRow([
                  'Station 1 - Compressor',
                  pair.station1.latitude.toStringAsFixed(6),
                  pair.station1.longitude.toStringAsFixed(6)
                ], 0),
                _tableDataRow([
                  'Station 2 - Main Terminal',
                  pair.station2.latitude.toStringAsFixed(6),
                  pair.station2.longitude.toStringAsFixed(6)
                ], 1),
              ],
            ),
          ),
          if (widget.project.linkBudget.distanceKm > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.straighten,
                          color: Color(0xFF00D9FF), size: 16),
                      const SizedBox(width: 8),
                      Text(
                          'Geodesic: ${widget.project.linkBudget.distanceKm} km',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13)),
                    ],
                  ),
                  if (widget.project.losResult != null &&
                      widget.project.losResult!.terrainDistanceKm > 0) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.terrain,
                            color: Color(0xFFFFD54F), size: 16),
                        const SizedBox(width: 8),
                        Text(
                            'Terrain: ${widget.project.losResult!.terrainDistanceKm.toStringAsFixed(3)} km',
                            style: const TextStyle(
                                color: Color(0xFFFFD54F), fontSize: 13)),
                        if (widget.project.linkBudget.distanceKm > 0) ...[
                          const SizedBox(width: 8),
                          Text(
                            '(${(((widget.project.losResult!.terrainDistanceKm - widget.project.linkBudget.distanceKm) / widget.project.linkBudget.distanceKm) * 100).toStringAsFixed(1)}%)',
                            style: TextStyle(
                                color: Colors.white.withOpacity(0.4),
                                fontSize: 12),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),

          const SizedBox(height: 8),
          _buildSectionTitle('Executive Summary'),
          _buildDashboardCard(
            child: _buildMarkdownBody(widget.project.analysisSummary),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // TAB 2: TELECOM PHILOSOPHY
  // ============================================================
  Widget _buildTelecomPhilosophyTab() {
    final tp = widget.project.telecomPhilosophy;
    final foc = tp?.cableRouting['internal_foc'] as Map<String, dynamic>?;
    final coax = tp?.cableRouting['coax'] as Map<String, dynamic>?;
    final selectedSize = tp?.linkBudgetDetail['antenna_size_m']?.toDouble();

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionTitle('External Communications - DMR Digital Radio'),
          _buildDashboardCard(
            child: Column(
              children: [
                _labelValueRow(
                    'Type', tp?.externalComms['type'] ?? 'DMR Digital Radio'),
                _labelValueRow('Frequency Band',
                    tp?.externalComms['frequency_band'] ?? 'UHF 400 MHz'),
                _labelMarkdownRow(
                    'Purpose',
                    tp?.externalComms['purpose'] ??
                        'External link between Compressor Station and Main Terminal'),
                if (tp?.externalComms['selected_antenna_m'] != null)
                  _labelValueRow('Selected Antenna',
                      '${tp!.externalComms['selected_antenna_m']}m diameter'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _buildSectionTitle('Internal Communications - VHF FM Radio'),
          _buildDashboardCard(
            child: Column(
              children: [
                _labelValueRow(
                    'Type', tp?.internalComms['type'] ?? 'VHF FM Radio'),
                _labelValueRow('Frequency Band',
                    tp?.internalComms['frequency_band'] ?? 'VHF 136-174 MHz'),
                _labelMarkdownRow(
                    'Purpose',
                    tp?.internalComms['purpose'] ??
                        'Internal site communication'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _buildSectionTitle('Internal Routing (FOC & Coax)'),
          _buildDashboardCard(
            child: Table(
              border: TableBorder.all(
                  color: Colors.white.withOpacity(0.15), width: 0.5),
              columnWidths: const {
                0: FlexColumnWidth(2.5),
                1: FlexColumnWidth(2),
                2: FlexColumnWidth(2),
                3: FlexColumnWidth(1.5),
              },
              children: [
                _tableHeaderRow(['Cable Type', 'From', 'To', 'Routing']),
                _tableDataRow([
                  'Fiber Optic (FOC)',
                  foc?['from'] ?? 'Security & FAR',
                  foc?['to'] ?? 'CCR',
                  'Cable trays',
                ], 0),
                _tableDataRow([
                  'Coaxial (LMR-400)',
                  coax?['from'] ?? 'CCR',
                  coax?['to'] ?? 'Antenna Mast',
                  'Cable trays',
                ], 1),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _buildSectionTitle('Antenna Selection'),
          _buildDashboardCard(
            child: Table(
              border: TableBorder.all(
                  color: Colors.white.withOpacity(0.15), width: 0.5),
              columnWidths: const {
                0: FlexColumnWidth(2),
                1: FlexColumnWidth(2),
                2: FlexColumnWidth(1.5),
              },
              children: [
                _tableHeaderRow(['Diameter', 'Gain', 'Status']),
                ...[
                  {'size': 0.6, 'gain': 18.0},
                  {'size': 1.2, 'gain': 24.0},
                  {'size': 2.4, 'gain': 30.0},
                  {'size': 3.0, 'gain': 33.0},
                ].asMap().entries.map((entry) {
                  final opt = entry.value;
                  final isSelected = selectedSize == opt['size'];
                  return TableRow(
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF2ECC71).withOpacity(0.15)
                          : (entry.key.isEven
                              ? Colors.white.withOpacity(0.04)
                              : Colors.white.withOpacity(0.08)),
                    ),
                    children: [
                      _tableDataCell('${opt['size']}m',
                          color: isSelected ? const Color(0xFF2ECC71) : null,
                          bold: isSelected),
                      _tableDataCell('${opt['gain']} dBi'),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: isSelected
                            ? Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color:
                                      const Color(0xFF2ECC71).withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text('SELECTED',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        color: Color(0xFF2ECC71),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 11)),
                              )
                            : const Text('-',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white38)),
                      ),
                    ],
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // TAB 3: LINK BUDGET
  // ============================================================
  Widget _buildLinkBudgetTab() {
    final lb = widget.project.linkBudget;
    final fz = widget.project.fresnelZone;
    final los = widget.project.losResult;
    final isAvailPass = lb.linkAvailabilityPercent >= 99.997;
    final isFadePass = lb.fadeMarginDb >= 30;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionTitle('External DMR Link Budget'),

          // Link Parameters Table
          _buildDashboardCard(
            child: Table(
              border: TableBorder.all(
                  color: Colors.white.withOpacity(0.15), width: 0.5),
              columnWidths: const {
                0: FlexColumnWidth(3),
                1: FlexColumnWidth(2),
              },
              children: [
                _tableHeaderRow(['Parameter', 'Value']),
                _tableDataRow(
                    ['Operating Frequency', '${lb.frequencyMhz} MHz'], 0),
                _tableDataRow(['Link Distance', '${lb.distanceKm} km'], 1),
                if (lb.antennaSizeM != null)
                  _tableDataRow(
                      ['Antenna Size', '${lb.antennaSizeM}m diameter'], 2),
                _tableDataRow(
                    ['Free Space Path Loss (FSPL)', '${lb.fsplDb} dB'], 3),
                _tableDataRow(['Transmit Power', '${lb.txPowerDbm} dBm'], 4),
                _tableDataRow(
                    ['Receiver Sensitivity', '${lb.rxSensitivityDbm} dBm'], 5),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Prominent Availability + Fade Margin indicators
          Row(
            children: [
              Expanded(
                child: _buildStatusIndicator(
                  label: 'Link Availability',
                  value: '${lb.linkAvailabilityPercent}%',
                  subtitle: 'Target: 99.997%',
                  pass: isAvailPass,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildStatusIndicator(
                  label: 'Fade Margin',
                  value: '${lb.fadeMarginDb} dB',
                  subtitle: 'Min: 30 dB',
                  pass: isFadePass,
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Overall Status Banner
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              color: lb.status == 'PASS'
                  ? const Color(0xFF2ECC71).withOpacity(0.15)
                  : const Color(0xFFE74C3C).withOpacity(0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: lb.status == 'PASS'
                    ? const Color(0xFF2ECC71)
                    : const Color(0xFFE74C3C),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  lb.status == 'PASS' ? Icons.check_circle : Icons.cancel,
                  color: lb.status == 'PASS'
                      ? const Color(0xFF2ECC71)
                      : const Color(0xFFE74C3C),
                  size: 28,
                ),
                const SizedBox(width: 12),
                Text(
                  'OVERALL LINK STATUS: ${lb.status}',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: lb.status == 'PASS'
                        ? const Color(0xFF2ECC71)
                        : const Color(0xFFE74C3C),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),
          _buildSectionTitle('Fresnel Zone Clearance'),
          _buildDashboardCard(
            child: Column(
              children: [
                _labelValueRow('Frequency', '${fz.frequencyMhz} MHz'),
                _labelValueRow('Distance', '${fz.distanceKm} km'),
                _labelValueRow(
                    '60% Fresnel Radius', '${fz.clearanceRequiredMeters} m'),
                if (los != null) ...[
                  const Divider(color: Colors.white24, height: 24),
                  _buildPassFailRow('Line of Sight', los.losPass),
                  _buildPassFailRow('Fresnel Zone 100% Clear', los.fresnelPass),
                  if (los.failureReason != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.redAccent.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: Colors.redAccent.withOpacity(0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.warning_amber,
                              color: Colors.redAccent, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(los.failureReason!,
                                style: const TextStyle(
                                    color: Colors.redAccent, fontSize: 13)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),

          if (los != null && los.elevationProfile.isNotEmpty) ...[
            const SizedBox(height: 24),
            _buildSectionTitle('Terrain Elevation Profile'),
            _buildDashboardCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Chart legend
                  Wrap(
                    spacing: 16,
                    runSpacing: 6,
                    children: [
                      _chartLegendItem(const Color(0xFF2ECC71), 'Terrain',
                          filled: true),
                      _chartLegendItem(
                        los.losPass
                            ? const Color(0xFF00D9FF)
                            : Colors.redAccent,
                        'Line of Sight',
                      ),
                      _chartLegendItem(Colors.orange, '60% Fresnel Zone',
                          dashed: true),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 240,
                    child: CustomPaint(
                      size: const Size(double.infinity, 240),
                      painter: ElevationProfilePainter(
                        elevations: los.elevationProfile,
                        losHeights: los.losHeights,
                        fresnelRadii: los.fresnelRadii,
                        fresnelRadius: los.maxFresnelRadiusM,
                        distanceKm: los.distanceKm,
                        towerHeightM: los.towerHeightM,
                        losPass: los.losPass,
                        fresnelPass: los.fresnelPass,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${los.elevationProfile.length} elevation samples over ${los.distanceKm} km',
                        style: TextStyle(
                            color: Colors.white.withOpacity(0.4), fontSize: 10),
                      ),
                      Text(
                        'Source: Open-Elevation API',
                        style: TextStyle(
                            color: Colors.white.withOpacity(0.3), fontSize: 10),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusIndicator({
    required String label,
    required String value,
    required String subtitle,
    required bool pass,
  }) {
    final color = pass ? const Color(0xFF2ECC71) : const Color(0xFFE74C3C);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Column(
        children: [
          Text(value,
              style: TextStyle(
                  fontSize: 28, fontWeight: FontWeight.bold, color: color)),
          const SizedBox(height: 4),
          Text(label,
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
          Text(subtitle,
              style: const TextStyle(color: Colors.white38, fontSize: 11)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: color.withOpacity(0.2),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(pass ? 'PASS' : 'FAIL',
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 12, color: color)),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // TAB 4: MAP (3D Mapbox GL JS)
  // ============================================================
  Widget _buildMapTab() {
    return HtmlElementView(viewType: _mapViewId);
  }

  // ============================================================
  // TAB 5: BOM
  // ============================================================
  Widget _buildBOMTab() {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      children: [
        _buildSectionTitle('Bill of Materials'),
        _buildDashboardCard(
          child: Table(
            border: TableBorder.all(
                color: Colors.white.withOpacity(0.15), width: 0.5),
            columnWidths: const {
              0: FlexColumnWidth(0.8),
              1: FlexColumnWidth(3.5),
              2: FlexColumnWidth(2),
              3: FlexColumnWidth(1.8),
            },
            children: [
              _tableHeaderRow(['#', 'Item', 'Category', 'Est. Cost (RM)']),
              ...widget.project.bom.asMap().entries.map((entry) {
                final i = entry.key;
                final item = entry.value;
                return TableRow(
                  decoration: BoxDecoration(
                    color: i.isEven
                        ? Colors.white.withOpacity(0.04)
                        : Colors.white.withOpacity(0.08),
                  ),
                  children: [
                    _tableDataCell('${i + 1}', align: TextAlign.center),
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.itemName,
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.white)),
                          if (item.supplier != null)
                            Text('Supplier: ${item.supplier}',
                                style: const TextStyle(
                                    fontSize: 10, color: Colors.white38)),
                        ],
                      ),
                    ),
                    _tableDataCell(item.category),
                    _tableDataCell(
                      item.totalPriceRm != null
                          ? item.totalPriceRm!.toStringAsFixed(2)
                          : '-',
                      align: TextAlign.right,
                    ),
                  ],
                );
              }),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF2ECC71).withOpacity(0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF2ECC71)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('TOTAL ESTIMATED COST',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
              Text(
                'RM ${widget.project.totalCostRm.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF2ECC71),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Action bar removed — buttons now in AppBar

  void _handleRegenerate() {
    final pair = widget.project.siteCoordinatesPair;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => NewProjectScreen(
          draftId: widget.projectId,
          initialName: widget.project.projectName,
          initialStation1: {
            'latitude': pair.station1.latitude,
            'longitude': pair.station1.longitude,
          },
          initialStation2: {
            'latitude': pair.station2.latitude,
            'longitude': pair.station2.longitude,
          },
        ),
      ),
    );
  }

  Future<void> _handleSave() async {
    try {
      final authService = context.read<AuthService>();
      final userId = authService.currentUser?.uid;
      if (userId == null) throw Exception('Not authenticated');

      final draftService = DraftService();
      final savedId = await draftService.saveCompletedProject(
        userId: userId,
        projectData: widget.project.toJson(),
        projectId: widget.projectId,
      );

      if (mounted && savedId != null) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            backgroundColor: Colors.white.withOpacity(0.04),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: const Color(0xFF00D9FF).withOpacity(0.3)),
            ),
            title: const Row(
              children: [
                Icon(Icons.check_circle, color: Color(0xFF2ECC71), size: 28),
                SizedBox(width: 12),
                Text('Project Saved',
                    style: TextStyle(color: Colors.white, fontSize: 18)),
              ],
            ),
            content: const Text(
              'Project saved successfully. Would you like to go to the Dashboard to review it?',
              style: TextStyle(color: Colors.white70),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Stay Here',
                    style: TextStyle(color: Colors.white54)),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00D9FF),
                ),
                child: const Text('Yes', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        );
      } else {
        throw Exception('Save returned null');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save: $e'),
            backgroundColor: Colors.redAccent.withOpacity(0.8),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _handleExitToDashboard() {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  // ============================================================
  // SHARED WIDGETS — Professional Dashboard Components
  // ============================================================

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(width: 4, height: 20, color: const Color(0xFF00D9FF)),
          const SizedBox(width: 10),
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Color(0xFF00D9FF),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboardCard({required Widget child}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withOpacity(0.12)),
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  TableRow _tableHeaderRow(List<String> headers) {
    return TableRow(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.12),
      ),
      children: headers
          .map((h) => Padding(
                padding: const EdgeInsets.all(10),
                child: Text(h,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: Color(0xFF00D9FF))),
              ))
          .toList(),
    );
  }

  TableRow _tableDataRow(List<String> cells, int index) {
    return TableRow(
      decoration: BoxDecoration(
        color: index.isEven
            ? Colors.white.withOpacity(0.04)
            : Colors.white.withOpacity(0.08),
      ),
      children: cells.map((c) => _tableDataCell(c)).toList(),
    );
  }

  Widget _tableDataCell(String text,
      {TextAlign align = TextAlign.left, Color? color, bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Text(text,
          textAlign: align,
          style: TextStyle(
              fontSize: 12,
              color: color ?? Colors.white,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
    );
  }

  // Renders AI-generated markdown text with a dark-theme-compatible style.
  Widget _buildMarkdownBody(String text) {
    return MarkdownBody(
      data: text,
      styleSheet: MarkdownStyleSheet(
        p: TextStyle(
          fontSize: 13,
          color: Colors.white.withOpacity(0.9),
          height: 1.6,
        ),
        h1: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: Color(0xFF00D9FF),
          height: 1.4,
        ),
        h2: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: Color(0xFF00D9FF),
          height: 1.4,
        ),
        h3: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: Color(0xFF00D9FF),
          height: 1.4,
        ),
        strong: const TextStyle(
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
        em: TextStyle(
          fontStyle: FontStyle.italic,
          color: Colors.white.withOpacity(0.9),
        ),
        listBullet: const TextStyle(
          fontSize: 13,
          color: Color(0xFF00D9FF),
        ),
        blockSpacing: 8,
      ),
    );
  }

  // Label + markdown value in a column layout (for long AI-generated text).
  Widget _labelMarkdownRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  color: Colors.white60, fontSize: 12)),
          const SizedBox(height: 4),
          _buildMarkdownBody(value),
        ],
      ),
    );
  }

  Widget _labelValueRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 160,
            child: Text(label,
                style: const TextStyle(color: Colors.white60, fontSize: 13)),
          ),
          Expanded(
            child: Text(value,
                style: TextStyle(
                    color: valueColor ?? Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _chartLegendItem(Color color, String label,
      {bool filled = false, bool dashed = false}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 18,
          height: filled ? 10 : 3,
          decoration: BoxDecoration(
            color: filled ? color.withOpacity(0.4) : null,
            border: filled
                ? null
                : Border(bottom: BorderSide(color: color, width: 2)),
            borderRadius: filled ? BorderRadius.circular(2) : null,
          ),
        ),
        const SizedBox(width: 5),
        Text(label,
            style:
                TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 10)),
      ],
    );
  }

  Widget _buildPassFailRow(String label, bool pass) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
              child: Text(label,
                  style: const TextStyle(color: Colors.white60, fontSize: 13))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: pass
                  ? const Color(0xFF2ECC71).withOpacity(0.2)
                  : const Color(0xFFE74C3C).withOpacity(0.2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              pass ? 'PASS' : 'FAIL',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 12,
                color: pass ? const Color(0xFF2ECC71) : const Color(0xFFE74C3C),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// ELEVATION PROFILE PAINTER
// ============================================================
class ElevationProfilePainter extends CustomPainter {
  final List<double> elevations;
  final List<double> losHeights;
  final List<double> fresnelRadii;
  final double fresnelRadius;
  final double distanceKm;
  final double towerHeightM;
  final bool losPass;
  final bool fresnelPass;

  ElevationProfilePainter({
    required this.elevations,
    this.losHeights = const [],
    this.fresnelRadii = const [],
    required this.fresnelRadius,
    this.distanceKm = 0,
    this.towerHeightM = 40,
    required this.losPass,
    required this.fresnelPass,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (elevations.isEmpty) return;

    // Layout: leave space for axis labels
    const leftPad = 42.0;
    const bottomPad = 22.0;
    const topPad = 14.0;
    const rightPad = 10.0;
    final plotW = size.width - leftPad - rightPad;
    final plotH = size.height - topPad - bottomPad;

    final n = elevations.length;
    final dx = plotW / (n - 1);

    // Use backend-provided LoS heights, or fallback to simple interpolation
    final losH = losHeights.isNotEmpty && losHeights.length == n
        ? losHeights
        : List.generate(n, (i) {
            final h1 = elevations.first + towerHeightM;
            final h2 = elevations.last + towerHeightM;
            return h1 + (h2 - h1) * i / (n - 1);
          });

    // Use per-point Fresnel radii, or fallback to uniform
    final fRadii = fresnelRadii.isNotEmpty && fresnelRadii.length == n
        ? fresnelRadii
        : List.filled(n, fresnelRadius);

    // Y-axis range: include terrain, LoS, tower tops, and Fresnel zone
    final allVals = <double>[...elevations, ...losH];
    for (int i = 0; i < n; i++) {
      allVals.add(losH[i] - fRadii[i] * 0.6);
    }
    final dataMin = allVals.reduce(math.min);
    final dataMax = allVals.reduce(math.max);
    final margin = (dataMax - dataMin) * 0.1 + 5;
    final minElev = dataMin - margin;
    final maxElev = dataMax + margin;
    final range = maxElev - minElev;
    if (range <= 0) return;

    double toX(int i) => leftPad + i * dx;
    double toY(double elev) =>
        topPad + plotH - ((elev - minElev) / range * plotH);

    // ---- Gridlines ----
    final gridPaint = Paint()
      ..color = const Color(0xFF333333)
      ..strokeWidth = 0.5;
    final tp = TextPainter(textDirection: TextDirection.ltr);

    // Y-axis gridlines (elevation)
    final yStep = _niceStep(range, 5);
    var yVal = (minElev / yStep).ceil() * yStep;
    while (yVal <= maxElev) {
      final y = toY(yVal);
      if (y >= topPad && y <= topPad + plotH) {
        canvas.drawLine(
            Offset(leftPad, y), Offset(leftPad + plotW, y), gridPaint);
        tp.text = TextSpan(
          text: '${yVal.toInt()}m',
          style: const TextStyle(color: Color(0xFF666666), fontSize: 9),
        );
        tp.layout();
        tp.paint(canvas, Offset(leftPad - tp.width - 4, y - tp.height / 2));
      }
      yVal += yStep;
    }

    // X-axis gridlines (distance)
    if (distanceKm > 0) {
      final xStep = _niceStep(distanceKm, 5);
      var xVal = xStep;
      while (xVal < distanceKm) {
        final xi = (xVal / distanceKm * (n - 1)).round();
        final x = toX(xi);
        canvas.drawLine(
            Offset(x, topPad), Offset(x, topPad + plotH), gridPaint);
        tp.text = TextSpan(
          text: '${xVal.toStringAsFixed(xStep < 1 ? 1 : 0)}km',
          style: const TextStyle(color: Color(0xFF666666), fontSize: 9),
        );
        tp.layout();
        tp.paint(canvas, Offset(x - tp.width / 2, topPad + plotH + 4));
        xVal += xStep;
      }
    }

    // ---- Fresnel zone fill (per-point, 60% clearance) ----
    final fresnelUpperPath = Path();
    final fresnelLowerPath = Path();
    for (int i = 0; i < n; i++) {
      final x = toX(i);
      final lower = toY(losH[i] - fRadii[i] * 0.6);
      final upper = toY(losH[i]);
      if (i == 0) {
        fresnelUpperPath.moveTo(x, upper);
        fresnelLowerPath.moveTo(x, lower);
      } else {
        fresnelUpperPath.lineTo(x, upper);
        fresnelLowerPath.lineTo(x, lower);
      }
    }
    // Fill between LoS and lower Fresnel boundary
    final fresnelFill = Path();
    fresnelFill.addPath(fresnelUpperPath, Offset.zero);
    for (int i = n - 1; i >= 0; i--) {
      final x = toX(i);
      fresnelFill.lineTo(x, toY(losH[i] - fRadii[i] * 0.6));
    }
    fresnelFill.close();
    canvas.drawPath(
      fresnelFill,
      Paint()..color = Colors.orange.withOpacity(0.12),
    );
    // Fresnel lower boundary line (dashed effect via short segments)
    for (int i = 0; i < n - 1; i += 2) {
      canvas.drawLine(
        Offset(toX(i), toY(losH[i] - fRadii[i] * 0.6)),
        Offset(
            toX(math.min(i + 1, n - 1)),
            toY(losH[math.min(i + 1, n - 1)] -
                fRadii[math.min(i + 1, n - 1)] * 0.6)),
        Paint()
          ..color = Colors.orange.withOpacity(0.7)
          ..strokeWidth = 1.2
          ..style = PaintingStyle.stroke,
      );
    }

    // ---- Terrain fill ----
    final terrainPath = Path();
    terrainPath.moveTo(toX(0), topPad + plotH);
    for (int i = 0; i < n; i++) {
      terrainPath.lineTo(toX(i), toY(elevations[i]));
    }
    terrainPath.lineTo(toX(n - 1), topPad + plotH);
    terrainPath.close();
    canvas.drawPath(terrainPath,
        Paint()..color = const Color(0xFF2ECC71).withOpacity(0.25));

    // ---- Terrain line ----
    final terrainLine = Path();
    terrainLine.moveTo(toX(0), toY(elevations[0]));
    for (int i = 1; i < n; i++) {
      terrainLine.lineTo(toX(i), toY(elevations[i]));
    }
    canvas.drawPath(
      terrainLine,
      Paint()
        ..color = const Color(0xFF2ECC71)
        ..strokeWidth = 1.8
        ..style = PaintingStyle.stroke,
    );

    // ---- LoS line ----
    final losColor = losPass ? const Color(0xFF00D9FF) : Colors.redAccent;
    canvas.drawLine(
      Offset(toX(0), toY(losH.first)),
      Offset(toX(n - 1), toY(losH.last)),
      Paint()
        ..color = losColor
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );

    // ---- Tower markers ----
    final towerPaint = Paint()
      ..color = const Color(0xFFEF5350)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    // Tower A
    final tA_base = toY(elevations.first);
    final tA_top = toY(losH.first);
    canvas.drawLine(
        Offset(toX(0), tA_base), Offset(toX(0), tA_top), towerPaint);
    canvas.drawCircle(
        Offset(toX(0), tA_top), 3, Paint()..color = const Color(0xFFEF5350));
    // Tower B
    final tB_base = toY(elevations.last);
    final tB_top = toY(losH.last);
    canvas.drawLine(
        Offset(toX(n - 1), tB_base), Offset(toX(n - 1), tB_top), towerPaint);
    canvas.drawCircle(Offset(toX(n - 1), tB_top), 3,
        Paint()..color = const Color(0xFFEF5350));

    // ---- Station labels ----
    tp.text = TextSpan(
      text: 'Tower A (${towerHeightM.toInt()}m)',
      style: const TextStyle(
          color: Color(0xFF1565C0), fontSize: 9, fontWeight: FontWeight.bold),
    );
    tp.layout();
    tp.paint(canvas, Offset(toX(0) + 4, tA_top - 14));

    tp.text = TextSpan(
      text: 'Tower B (${towerHeightM.toInt()}m)',
      style: const TextStyle(
          color: Color(0xFFE65100), fontSize: 9, fontWeight: FontWeight.bold),
    );
    tp.layout();
    tp.paint(canvas, Offset(toX(n - 1) - tp.width - 4, tB_top - 14));

    // ---- Axis labels ----
    // X-axis start/end
    tp.text = const TextSpan(
      text: '0',
      style: TextStyle(color: Color(0xFF888888), fontSize: 9),
    );
    tp.layout();
    tp.paint(canvas, Offset(leftPad - tp.width / 2, topPad + plotH + 4));

    if (distanceKm > 0) {
      tp.text = TextSpan(
        text: '${distanceKm.toStringAsFixed(1)}km',
        style: const TextStyle(color: Color(0xFF888888), fontSize: 9),
      );
      tp.layout();
      tp.paint(
          canvas, Offset(leftPad + plotW - tp.width / 2, topPad + plotH + 4));
    }

    // Plot border
    canvas.drawRect(
      Rect.fromLTWH(leftPad, topPad, plotW, plotH),
      Paint()
        ..color = const Color(0xFF444444)
        ..strokeWidth = 0.5
        ..style = PaintingStyle.stroke,
    );
  }

  double _niceStep(double range, int targetTicks) {
    final rough = range / targetTicks;
    final mag = math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
    final residual = rough / mag;
    if (residual <= 1.5) return mag;
    if (residual <= 3) return 2 * mag;
    if (residual <= 7) return 5 * mag;
    return 10 * mag;
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
