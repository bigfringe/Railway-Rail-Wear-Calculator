import 'dart:async';
import 'package:video_player/video_player.dart';
import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:audioplayers/audioplayers.dart';

// NR4 provides a step reading (S), not a direct millimetre measurement.
// L is the lateral head loss in millimetres.
double lateralHeadLossFromNr4Step(double step) => 9.0 - (0.5 * step);

// GCRT5021 Issue 6, 3.2.8/Table 19: add lateral head loss to the
// base minimum when the rail is within 9 metres of a fishplate.
double minimumDepthForFishplateLocation({
  required double baseMinimum,
  required double lateralHeadLoss,
  required bool withinNineMetresOfFishplate,
}) => baseMinimum + (withinNineMetresOfFishplate ? lateralHeadLoss : 0.0);

void main() => runApp(const RailWearApp());

class RailWearApp extends StatelessWidget {
  const RailWearApp({super.key});

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xFFF0BE68);
    return MaterialApp(
    builder: (context, child) => _LaunchEye(child: child!),
      debugShowCheckedModeBanner: false,
      title: 'Rail Wear Calculator',
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF101418),
        colorScheme: ColorScheme.fromSeed(seedColor: gold, brightness: Brightness.dark),
      ),
      home: const RailWearHome(),
    );
  }
}

class RailWearHome extends StatefulWidget {
  const RailWearHome({super.key});
  @override
  State<RailWearHome> createState() => _RailWearHomeState();
}

class _RailWearHomeState extends State<RailWearHome> {
  static const gold = Color(0xFFF0BE68);
  static const panel = Color(0xFF20262C);
  static const border = Color(0xFFD6B477);
  // User-specified operational ceiling; controlled grinding standard verification pending.
  static const int shiftGrindingLimitMm = 5;

  final sideWear = TextEditingController();
  final measuredDepth = TextEditingController();
  final AudioPlayer _hornPlayer = AudioPlayer();
  String? railType;
  String? railAge;
  bool? jointProximity;
  bool? get withinNineMetresOfFishplate => jointProximity;
  // A combined Yes does not distinguish a fishplate from a potentially damaged clamped rail.
  bool get clampReviewRequired => jointProximity == true;
  double? sideResult;
  double? depthResult;
  int calculationId = 0;
  bool revealed = false;

  static const railTypes = <String>[
    '60E1 / 60E2 plain line',
    '60E1 / 60E2 S&C',
    '56E1 / 113A',
    '109 / 110A',
    '98 FB',
    '95 / 97.5 BH',
    '85 BH',
  ];

  static const railTypeDisplay = <String, String>{
    '60E1 / 60E2 plain line': '60E1 / 60E2 PLAIN LINE RAIL\nFull rail depth: 172.00 mm\nMinimum rail depth: 158.00 mm\nDifference: 14.00 mm',
    '60E1 / 60E2 S&C': '60E1 / 60E2 S&C RAIL\nFull rail depth: 172.00 mm\nMinimum rail depth: 162.00 mm\nDifference: 10.00 mm',
    '56E1 / 113A': '56E1 / 113A RAIL\nFull rail depth: 158.75 mm\nMinimum rail depth: 145.00 mm\nDifference: 13.75 mm',
    '109 / 110A': '109 / 110A RAIL\nFull rail depth: 158.75 mm\nMinimum rail depth: 145.00 mm\nDifference: 13.75 mm',
    '98 FB': '98 FB RAIL\nFull rail depth: 142.88 mm\nMinimum rail depth: 131.00 mm\nDifference: 11.88 mm',
    '95 / 97.5 BH': '95 / 97.5 BH RAIL\nFull rail depth: ≈145.26 mm\nMinimum rail depth: 131.00 mm\nDifference: ≈14.26 mm',
    '85 BH': '85 BH RAIL\nFull rail depth: 138.91 mm\nMinimum rail depth: 127.00 mm\nDifference: 11.91 mm',
  };

  static const fullDepth = <String, double>{
    '60E1 / 60E2 plain line': 172.00,
    '60E1 / 60E2 S&C': 172.00,
    '56E1 / 113A': 158.75,
    '109 / 110A': 158.75,
    '98 FB': 142.88,
    '95 / 97.5 BH': 145.26,
    '85 BH': 138.91,
  };

  static const minimumDepth = <String, double>{
    '60E1 / 60E2 plain line': 158,
    '60E1 / 60E2 S&C': 162,
    '56E1 / 113A': 145,
    '109 / 110A': 145,
    '98 FB': 131,
    '95 / 97.5 BH': 131,
    '85 BH': 127,
  };

  @override
  void dispose() {
    sideWear.dispose();
    measuredDepth.dispose();
    _hornPlayer.dispose();
    super.dispose();
  }

  void calculate() {
    if (clampReviewRequired) {
      setState(() { sideResult = null; depthResult = null; });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Engineering review required: confirm the rail condition and applicable clamp or joint restrictions before grinding.'),
      ));
      return;
    }
    final side = double.tryParse(sideWear.text);
    final depth = double.tryParse(measuredDepth.text);
    if (railType == null || side == null || depth == null ||
        withinNineMetresOfFishplate == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Select rail type and clamp/fishplate proximity, then enter the NR4 reading and actual rail depth.'),
      ));
      return;
    }
    if (side < 0 || side > 18 || depth <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Check the measurements entered.'),
      ));
      return;
    }
    final selectedFullDepth = fullDepth[railType]!;
    if (depth > selectedFullDepth) {
      setState(() { sideResult = null; depthResult = null; });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: Colors.red.shade800,
        content: Text('INVALID RAIL DEPTH — $railType cannot exceed ${selectedFullDepth.toStringAsFixed(2)} mm. Check rail type and measurement.'),
      ));
      return;
    }
    setState(() {
      calculationId++;
      revealed = false;
      sideResult = side;
      depthResult = depth;
    });
  }

  Future<void> _playTrainHorn() async {
    try {
      await _hornPlayer.stop();
      await _hornPlayer.play(AssetSource('train-horn-2 (1).mp3'));
    } catch (_) {
      // Keep the calculation usable even if audio playback fails.
    }
  }

  Future<void> _playFailHorn() async {
    try {
      await _hornPlayer.stop();
      await _hornPlayer.play(AssetSource('low-fail-horn.mp3'));
    } catch (_) {
      // Keep the calculation usable even if audio playback fails.
    }
  }

  InputDecoration fieldDecoration(String hint, {String unit = 'mm'}) => InputDecoration(
    hintText: hint,
    suffixText: unit,
    filled: true,
    fillColor: const Color(0xFF101418),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFD2AC72)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: gold, width: 2),
    ),
  );

  Widget measurementCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required TextEditingController controller,
    String unit = 'mm',
    bool embedded = false,
  }) {
    return Container(
      margin: embedded ? EdgeInsets.zero : const EdgeInsets.only(bottom: 10),
      padding: embedded ? EdgeInsets.zero : const EdgeInsets.all(14),
      decoration: embedded ? null : BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF343D45), panel, Color(0xFF11161B)]),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border, width: 1.4),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 3))],
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final heading = Row(children: [
          Container(width: 48, height: 48, decoration: BoxDecoration(color: const Color(0xFF343D45), borderRadius: BorderRadius.circular(14), border: Border.all(color: border)), child: Icon(icon, size: 27, color: gold)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: embedded ? 21 : 17, fontWeight: FontWeight.bold)),
            Text(subtitle, style: TextStyle(fontSize: embedded ? 16 : null, color: const Color(0xFFCFDBDE))),
          ])),
        ]);
        final field = TextField(
          controller: controller,
          onChanged: (_) {
            if (sideResult != null || depthResult != null) {
              setState(() { sideResult = null; depthResult = null; });
            }
          },
          keyboardType: TextInputType.number,
          inputFormatters: [
            TextInputFormatter.withFunction((oldValue, newValue) =>
              RegExp(r'^[0-9]*$').hasMatch(newValue.text) ? newValue : oldValue),
          ],
          style: TextStyle(fontSize: embedded ? 32 : 25, fontWeight: FontWeight.w800, letterSpacing: 1.5, fontFeatures: const [FontFeature.tabularFigures()]),
          decoration: fieldDecoration('0', unit: unit),
        );
        if (constraints.maxWidth < 480) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            heading, const SizedBox(height: 10), field,
          ]);
        }
        return Row(children: [
          Expanded(flex: 5, child: heading),
          const SizedBox(width: 12),
          Expanded(flex: 5, child: field),
        ]);
      }),
    );
  }

  Widget railTypeDetails(String type, {bool showTitle = true}) {
    final lines = railTypeDisplay[type]!.split('\n');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in (showTitle ? lines : lines.skip(1)))
              Text(line, style: TextStyle(
                fontSize: 14, height: 1.35,
                fontWeight: line.startsWith('Minimum') ? FontWeight.bold : FontWeight.normal,
                color: line.startsWith('Minimum') ? gold : null,
              )),
          ],
        )),
        const SizedBox(width: 6),
        SizedBox(width: 60, child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final index in RailProfileChart.indicesForType(type))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: RailProfileCrop(index: index, illustrationOnly: true),
              ),
          ],
        )),
      ],
    );
  }

  Widget infoTile(IconData icon, String label, String value) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF20262C),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: 1.4),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 3))],
      ),
      child: Column(children: [
        Icon(icon, color: Colors.white70),
        const SizedBox(height: 7),
        Text(label, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFCFDBDE), fontSize: 12)),
        const SizedBox(height: 5),
        Text(value, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final hasResult = sideResult != null && depthResult != null &&
        railType != null && withinNineMetresOfFishplate != null && !clampReviewRequired;
    final lateralLoss = hasResult ? lateralHeadLossFromNr4Step(sideResult!) : 0.0;
    final sidewornMinDepth = hasResult
        ? minimumDepthForFishplateLocation(
            baseMinimum: minimumDepth[railType]!,
            lateralHeadLoss: lateralLoss,
            withinNineMetresOfFishplate: withinNineMetresOfFishplate!,
          )
        : 0.0;
    final rawGrindAvailable = hasResult ? depthResult! - sidewornMinDepth : 0.0;
    final grindAvailable = rawGrindAvailable > 0 ? rawGrindAvailable.floor() : 0;
    final limitReached = grindAvailable < 1;
    final shiftUpperBound = grindAvailable > shiftGrindingLimitMm
        ? shiftGrindingLimitMm : grindAvailable;
    final tone = limitReached ? Colors.redAccent
        : shiftUpperBound < shiftGrindingLimitMm ? Colors.amber : const Color(0xFF00E653);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 34),
          children: [
            LayoutBuilder(builder: (context, bounds) {
              const title = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    TextSpan(text: 'Rail Wear ', style: TextStyle(color: gold)),
                    TextSpan(text: 'Calculator'),
                  ]), style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: -0.7)),
                  SizedBox(height: 4),
                  Text('PROFESSIONAL RAIL INSPECTION TOOL',
                    style: TextStyle(letterSpacing: 2.2, color: Color(0xFFCFDBDE), fontWeight: FontWeight.w600)),
                ]);
              final eye = Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  border: Border.all(color: gold, width: 2),
                  gradient: const LinearGradient(colors: [Color(0xFF343D45), Color(0xFF11161B)]),
                  boxShadow: const [BoxShadow(color: Color(0x55F0BE68), blurRadius: 8)],
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Image.asset('assets/think_atlas.gif',
                    width: 152, height: 100, fit: BoxFit.contain, excludeFromSemantics: true),
              );
              const brand = Text.rich(TextSpan(children: [
                TextSpan(text: 'Think '),
                TextSpan(text: 'Atlas', style: TextStyle(color: gold)),
              ]), style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold));
              if (bounds.maxWidth < 600 || MediaQuery.textScaleFactorOf(context) > 1.3) {
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  title,
                  Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center,
                      children: [eye, brand]),
                ]);
              }
              return Row(children: [
                const Expanded(flex: 6, child: title),
                eye,
                const Expanded(flex: 3, child: Align(alignment: Alignment.centerRight, child: brand)),
              ]);
            }),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF343D45), panel, Color(0xFF11161B)]), borderRadius: BorderRadius.circular(18), border: Border.all(color: border)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                Container(
                  width: 48,
                  height: 48,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFFFE7A0), Color(0xFF9B702A), Color(0xFFEBC66C), Color(0xFF80591E)],
                    ),
                    boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 5, offset: Offset(0, 2))],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'Screenshot_20261128_005800_com_google_android_googlequicksearchbox_GoogleAppActivi_edit_139221601251994.jpg',
                      fit: BoxFit.cover,
                      alignment: Alignment.center,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('Rail type', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold))),
                ]),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                    value: railType,
                    isExpanded: true,
                    isDense: false,
                    itemHeight: null,
                    selectedItemBuilder: (context) => railTypes.map((type) =>
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(railTypeDisplay[type]!.split('\n').first,
                          softWrap: true, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      ),
                    ).toList(),
                    decoration: InputDecoration(
                      hintText: 'Select rail type',
                      filled: true,
                      fillColor: const Color(0xFF101418),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFD2AC72))),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: gold, width: 2)),
                    ),
                    menuMaxHeight: 520,
                    items: railTypes.map((type) => DropdownMenuItem<String>(
                      value: type,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: railTypeDetails(type),
                      ),
                    )).toList(),
                    onChanged: (value) => setState(() { railType = value; sideResult = null; depthResult = null; }),
                  ),
                  if (railType != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF101418),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: border),
                      ),
                      child: railTypeDetails(railType!, showTitle: false),
                    ),
                  ],
              ]),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF343D45), panel, Color(0xFF11161B)]), borderRadius: BorderRadius.circular(18), border: Border.all(color: border)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Was the rail manufactured before 1979?',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                const SizedBox(height: 10),
                Wrap(spacing: 10, runSpacing: 4, children: [
                  for (final choice in const {'yes': 'Yes', 'no': 'No', 'unknown': 'Unknown'}.entries)
                    ChoiceChip(
                      label: Text(choice.value),
                      selected: railAge == choice.key,
                      selectedColor: const Color(0xFF675030),
                      onSelected: (_) => setState(() => railAge = choice.key),
                    ),
                ]),
                if (railAge == 'yes' || railAge == 'unknown') ...[
                  const SizedBox(height: 10),
                  const Row(children: [
                    Icon(Icons.help_outline, color: gold, size: 28),
                    SizedBox(width: 10),
                    Expanded(child: Text('Ultrasonic testing must be confirmed before grinding. This warning does not prevent calculation.',
                      style: TextStyle(color: gold, fontWeight: FontWeight.w700))),
                  ]),
                ],
              ]),
            ),
            const SizedBox(height: 10),
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF343D45), panel, Color(0xFF11161B)]),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: border, width: 1.4),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 3))],
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [
                  Icon(Icons.straighten, color: gold, size: 24),
                  SizedBox(width: 10),
                  Expanded(child: Text('NR4 Stepped Sidewear Gauge',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 24, height: 1.12))),
                ]),
                const SizedBox(height: 12),
                AspectRatio(
                  aspectRatio: 900 / 510,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      gradient: const RadialGradient(radius: 1, colors: [
                        Color(0xFF214B5B), Color(0xFF092631), Color(0xFF061921),
                      ]),
                    ),
                    child: FittedBox(
                      child: SizedBox(width: 900, height: 510, child: Stack(children: [
                        Positioned(top: -132, left: 0, child: ShaderMask(
                          blendMode: BlendMode.modulate,
                          shaderCallback: (bounds) => const LinearGradient(
                            begin: Alignment.topLeft, end: Alignment.bottomRight,
                            // Polished steel lighting; keep the original gauge image and graduations.
                            colors: [Color(0xFFC1CDD7), Color(0xFFE5EEF5), Colors.white, Color(0xFFEFF7FC), Color(0xFFA9BAC8), Color(0xFFDCE9F2), Colors.white, Color(0xFFD0DDE7)],
                            stops: [0, 0.16, 0.28, 0.34, 0.49, 0.63, 0.76, 1],
                          ).createShader(bounds),
                          child: ColorFiltered(
                          // Key out the white backing while retaining the original metal and markings.
                          colorFilter: const ColorFilter.matrix([
                            1.65, 0, 0, 0, -12,
                            0, 1.65, 0, 0, -12,
                            0, 0, 1.65, 0, -10,
                            -12, 0, 0, 1, 2772,
                          ]),
                          child: Image.asset('assets/nr4_reference-1.jpg',
                            width: 900, height: 670, semanticLabel: 'Two-piece NR4 stepped sidewear gauge'),
                        ))),
                      ])),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                measurementCard(icon: Icons.compare_arrows, title: 'Sidewear reading',
                  subtitle: 'Enter the gauge step', controller: sideWear, unit: 'step', embedded: true),
              ]),
            ),
            measurementCard(icon: Icons.height, title: 'Actual Rail Depth', subtitle: 'Enter the total measured rail height', controller: measuredDepth),
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF343D45), panel, Color(0xFF11161B)]),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: border, width: 1.4),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 3))],
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [
                  Icon(Icons.rule, color: gold, size: 26),
                  SizedBox(width: 10),
                  Expanded(child: Text(
                    'Within 9 metres of a clamp or fishplate?',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                  )),
                ]),
                const SizedBox(height: 8),
                const Text(
                  'Select Yes if either a clamp or fishplate is within 9 m (including exactly 9 m). Select No only after confirming neither is present.',
                  style: TextStyle(color: Color(0xFFCFDBDE)),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<bool>(
                  value: jointProximity,
                  isExpanded: true,
                  hint: const Text('Select Yes or No'),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF101418),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFD2AC72)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: gold, width: 2),
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(value: true, child: Text('YES')),
                    DropdownMenuItem(value: false, child: Text('NO')),
                  ],
                  onChanged: (value) => setState(() {
                    jointProximity = value;
                    sideResult = null;
                    depthResult = null;
                  }),
                ),
                if (clampReviewRequired) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'ENGINEERING REVIEW REQUIRED — a clamp or fishplate is present. Confirm rail condition and applicable restrictions before grinding. No grinding ceiling is calculated for this selection.',
                    style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w800),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 60,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: gold,
                  foregroundColor: Colors.black,
                  elevation: 6,
                  shadowColor: const Color(0xFF9B702A),
                  side: const BorderSide(color: Color(0xFFFFE7A0), width: 2),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: calculate,
                icon: const Icon(Icons.calculate, size: 29),
                label: const Text('CALCULATE', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: .4)),
              ),
            ),
            if (hasResult) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: panel,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: revealed ? tone : border, width: 2),
                  boxShadow: [BoxShadow(color: (revealed ? tone : border).withOpacity(0.20), blurRadius: 14, spreadRadius: 1)],
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (!revealed)
                    TweenAnimationBuilder<double>(
                      key: ValueKey(calculationId),
                      tween: Tween<double>(begin: 40.0, end: limitReached ? rawGrindAvailable : shiftUpperBound.toDouble()),
                      curve: Curves.easeOutCubic,
                      duration: const Duration(milliseconds: 1550),
                      onEnd: () {
                        setState(() => revealed = true);
                        if (limitReached) {
                          _playFailHorn();
                        } else {
                          _playTrainHorn();
                        }
                      },
                      builder: (context, value, child) => Text('Result countdown  ${value.ceil()}', style: const TextStyle(fontSize: 26)),
                    )
                  else
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0.45, end: 0.0),
                      duration: const Duration(milliseconds: 480),
                      builder: (context, intensity, child) => Container(
                        width: double.infinity, padding: const EdgeInsets.all(14),
                        color: tone.withOpacity(intensity), child: child,
                      ),
                      child: Text(limitReached
                        ? 'DO NOT GRIND\nRemaining: ${rawGrindAvailable.toStringAsFixed(2)} mm'
                         : 'Permissible grinding (shift ceiling): $shiftUpperBound mm\nRail depth left to grind (calculated): ${rawGrindAvailable.toStringAsFixed(rawGrindAvailable == rawGrindAvailable.truncateToDouble() ? 0 : 2)} mm',
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: tone)),
                    ),
                  const SizedBox(height: 12),
                   const Text('Draft result — not authorisation to grind.', style: TextStyle(color: Colors.amber, fontWeight: FontWeight.w700)),
                   const SizedBox(height: 8),
                   const Text('5 mm maximum in one shift without Rail Manager authorisation.', style: TextStyle(color: gold, fontWeight: FontWeight.w800, fontSize: 17)),
                   const SizedBox(height: 6),
                   const Text('Account for material already removed during this shift. Any total above 5 mm requires Rail Manager authorisation. Authorisation does not override rail wear limits.', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w700)),
                   const SizedBox(height: 8),
                  Text('NR4 lateral head loss: ${lateralLoss.toStringAsFixed(1)} mm'),
                  Text('Minimum depth used: ${sidewornMinDepth.toStringAsFixed(1)} mm'),
                  Text(withinNineMetresOfFishplate!
                      ? 'Fishplate rule: base minimum + lateral head loss'
                      : 'Fishplate rule: base minimum only (over 9 m away)'),
                  const SizedBox(height: 8),
                  const Text(
                    'Draft calculation only — not permission to grind. The 5 mm shift rule is user-specified and awaiting controlled-standard verification. The existing fishplate calculation also requires reconciliation with NR/L2/TRK/001 Module 09 Issue 7, Table 6 (sideworn rail). Verify all applicable limits and procedures before operational use.',
                    style: TextStyle(color: Color(0xFFCFDBDE), fontSize: 12),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF343D45), panel, Color(0xFF11161B)]), borderRadius: BorderRadius.circular(18), border: Border.all(color: border)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const RailDepthReferenceIllustration(),
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('Illustration only — use approved measurement procedures.',
                    style: TextStyle(fontSize: 12, color: Color(0xFFCFDBDE))),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            const Text('RAIL DEPTH & SIDEWEAR', style: TextStyle(color: gold, fontSize: 13, letterSpacing: 1.8, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Column(children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF343D45), panel, Color(0xFF11161B)]), borderRadius: BorderRadius.circular(18), border: Border.all(color: border)),
                child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('⚠  DEFECT GUIDANCE', style: TextStyle(fontWeight: FontWeight.w800)),
                  Divider(),
                  Text('Wheel burns                         Max 3 mm'),
                  Divider(),
                  Text('Squats                                  Max 3 mm'),

                ]),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF343D45), panel, Color(0xFF11161B)]), borderRadius: BorderRadius.circular(18), border: Border.all(color: border)),
                child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('📖  QUICK REFERENCE', style: TextStyle(fontWeight: FontWeight.w800)),
                  Divider(),
                  Text('NR4 relationship\nL = 9 − 0.5S'),
                   Divider(),
                   Text('Grinding per shift: 5 mm maximum without Rail Manager authorisation (pending controlled-standard verification).'),
                  Divider(),
                  Text('Pre-1979 rail\nUltrasonic test required before grinding'),
                  Divider(),
                  Text('Fishplate distance rule (GCRT5021, Table 19)\nWithin 9 m: base minimum + L\nOver 9 m: base minimum'),
                  Divider(),
                  Text('Clamp or fishplate within 9 m: engineering review required before a grinding ceiling can be displayed. Clamp-specific rules are not yet verified.'),
                ]),
              ),
            ]),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF343D45), panel, Color(0xFF11161B)]),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: border, width: 1.4),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 3))],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(8, 6, 8, 12),
                    child: Text('RAIL SECTION ENGINEERING PROFILES',
                      style: TextStyle(color: gold, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                  ),
                  const Padding(padding: EdgeInsets.all(8), child: Text('Rail section reference — verify applicable dimensions and wear limits against the controlled standard before use.', textAlign: TextAlign.center, style: TextStyle(color: Colors.amber, fontSize: 12))),
                  LayoutBuilder(builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 700 ? 3 : (constraints.maxWidth >= 500 ? 2 : 1);
                    final tileWidth = (constraints.maxWidth - (columns - 1) * 8) / columns;
                    return Wrap(spacing: 8, runSpacing: 8, children: [
                      for (var index = 0; index < RailProfileChart.panels.length; index++)
                        SizedBox(width: tileWidth, child: InkWell(
                          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => RailProfileViewer(profileIndex: index),
                          )),
                          child: RailProfileCrop(index: index),
                        )),
                    ]);
                  }),
                  const SizedBox(height: 8),
                  const Center(child: Text('Tap a rail profile to enlarge')),
                  const SizedBox(height: 12),
                  GestureDetector(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const RailProfileViewer(),
                    )),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: const RailProfileChart(),
                    ),
                  ),
                  const Center(child: Text('Full reference chart • Tap to enlarge')),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF343D45), panel, Color(0xFF11161B)]),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: border, width: 1.4),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 3))],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(8, 6, 8, 12),
                    child: Text('RAIL IDENTIFICATION & BRAND MARKINGS',
                      style: TextStyle(color: gold, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const RailProfileViewer(brandMarkings: true),
                    )),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.asset('a_dark_themed_infographic_table_image_like_a_rail.png', width: double.infinity, fit: BoxFit.fitWidth),
                    ),
                  ),
                  const Center(child: Text('Tap to enlarge • Pinch or double-tap to zoom')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class FlashingWarning extends StatefulWidget {
  final String text;
  const FlashingWarning({super.key, required this.text});
  @override
  State<FlashingWarning> createState() => _FlashingWarningState();
}

class _FlashingWarningState extends State<FlashingWarning> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..repeat(reverse: true);
  }
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween<double>(begin: 0.35, end: 1.0).animate(_controller),
    child: Text(widget.text, textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Colors.redAccent)),
  );
}


class Nr4GaugePainter extends CustomPainter {
  const Nr4GaugePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final metal = Paint()..shader = const LinearGradient(colors: [Color(0xFFE1E5E7), Color(0xFF92999E), Color(0xFFCDD2D5)]).createShader(Offset.zero & size)..style = PaintingStyle.fill;
    final edge = Paint()..color = const Color(0xFF42484D)..style = PaintingStyle.stroke..strokeWidth = 3;
    final ink = Paint()..color = const Color(0xFF202428)..strokeWidth = 2;
    final body = Path()
      ..moveTo(size.width*.10,size.height*.25)..lineTo(size.width*.42,size.height*.25)
      ..quadraticBezierTo(size.width*.47,size.height*.25,size.width*.49,size.height*.38)
      ..lineTo(size.width*.53,size.height*.70)..lineTo(size.width*.32,size.height*.78)
      ..lineTo(size.width*.27,size.height*.50)..lineTo(size.width*.10,size.height*.50)..close();
    canvas.drawShadow(body, Colors.black, 5, false); canvas.drawPath(body, metal); canvas.drawPath(body, edge); canvas.drawCircle(Offset(size.width*.19,size.height*.38), size.height*.055, Paint()..color=const Color(0xFF6C7479)); canvas.drawCircle(Offset(size.width*.19,size.height*.38), size.height*.055, edge);
    final bar=RRect.fromRectAndRadius(Rect.fromLTWH(size.width*.48,size.height*.36,size.width*.43,size.height*.20),const Radius.circular(4));
    canvas.drawShadow(Path()..addRRect(bar), Colors.black, 3, false); canvas.drawRRect(bar,metal); canvas.drawRRect(bar,edge);
    for(int i=0;i<10;i++){final x=size.width*(.51+i*.041); canvas.drawLine(Offset(x,size.height*.37),Offset(x,size.height*(i.isEven ? .47 : .44)),ink);}
    final tp=TextPainter(textDirection:TextDirection.ltr,textAlign:TextAlign.center);
    tp.text=const TextSpan(text:'NR4-ABT-1004-0001',style:TextStyle(color:Color(0xFF202428),fontSize:12,fontWeight:FontWeight.bold));tp.layout();tp.paint(canvas,Offset(size.width*.18,size.height*.32));
    tp.text=const TextSpan(text:'SIDE WEAR  •  STEPPED GAUGE',style:TextStyle(color:Color(0xFF202428),fontSize:11,fontWeight:FontWeight.bold));tp.layout();tp.paint(canvas,Offset(size.width*.56,size.height*.62));
  }
  @override bool shouldRepaint(covariant CustomPainter oldDelegate)=>false;
}

class RailProfilePainter extends CustomPainter {
  const RailProfilePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final rail=Paint()..color=const Color(0xFFB8BDC1);
    final line=Paint()..color=const Color(0xFFF0BE68)..strokeWidth=4..strokeCap=StrokeCap.round;
    final cx=size.width*.5;
    canvas.drawShadow(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx-62,22,124,34),const Radius.circular(14))), Colors.black, 7, false);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx-62,22,124,34),const Radius.circular(14)),rail);
    canvas.drawRect(Rect.fromLTWH(cx-17,52,34,82),rail);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cx-72,130,144,30),const Radius.circular(8)),rail);
    canvas.drawLine(Offset(cx-100,24),Offset(cx-100,158),line);
    canvas.drawLine(Offset(cx-108,34),Offset(cx-100,24),line);canvas.drawLine(Offset(cx-92,34),Offset(cx-100,24),line);
    canvas.drawLine(Offset(cx-108,148),Offset(cx-100,158),line);canvas.drawLine(Offset(cx-92,148),Offset(cx-100,158),line);
    canvas.drawLine(Offset(cx+65,39),Offset(cx+145,39),line);
    canvas.drawLine(Offset(cx+135,31),Offset(cx+145,39),line);canvas.drawLine(Offset(cx+135,47),Offset(cx+145,39),line);
    final tp=TextPainter(textDirection:TextDirection.ltr);
    tp.text=const TextSpan(text:'Rail depth',style:TextStyle(color:Colors.white,fontSize:16,fontWeight:FontWeight.bold));tp.layout();tp.paint(canvas,Offset(8,82));
    tp.text=const TextSpan(text:'Sidewear',style:TextStyle(color:Colors.white,fontSize:16,fontWeight:FontWeight.bold));tp.layout();tp.paint(canvas,Offset(cx+82,55));
  }
  @override bool shouldRepaint(covariant CustomPainter oldDelegate)=>false;
}

class _LaunchEye extends StatefulWidget {
  const _LaunchEye({required this.child});
  final Widget child;

  @override
  State<_LaunchEye> createState() => _LaunchEyeState();
}

class _LaunchEyeState extends State<_LaunchEye> {
  final VideoPlayerController _video =
      VideoPlayerController.asset('Think_Atlas_Closing_Eye.mp4');
  Timer? _timeout;
  bool opening = true;
  bool _ready = false;
  bool _fading = false;

  @override
  void initState() {
    super.initState();
    _timeout = Timer(const Duration(seconds: 15), _finish);
    _start();
  }

  Future<void> _start() async {
    try {
      await _video.initialize();
      if (!mounted || _fading) return;
      await _video.setLooping(false);
      await _video.setVolume(0);
      if (!mounted || _fading) return;
      _video.addListener(_checkEnd);
      setState(() => _ready = true);
      await _video.play();
    } catch (_) {
      _finish();
    }
  }

  void _checkEnd() {
    final value = _video.value;
    if (value.hasError || value.isCompleted) _finish();
  }

  void _finish() {
    if (!mounted || _fading) return;
    _timeout?.cancel();
    setState(() => _fading = true);
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _video.removeListener(_checkEnd);
    _video.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      ExcludeFocus(excluding: opening, child: IgnorePointer(
        ignoring: opening, child: widget.child)),
      if (opening)
        BlockSemantics(child: AnimatedOpacity(
          opacity: _fading ? 0 : 1,
          duration: const Duration(milliseconds: 650),
          onEnd: () {
            if (mounted && _fading) setState(() => opening = false);
          },
          child: ColoredBox(
            color: Colors.black,
            child: Center(child: _ready
                ? AspectRatio(aspectRatio: _video.value.aspectRatio,
                    child: VideoPlayer(_video))
                : const SizedBox.shrink()),
          ),
        )),
    ]);
  }
}

// The chart uses the original artwork, cropped at display time so the
// individual illustrations and full reference stay consistent. Coordinates
// are measured on a 1490 x 1024 reference canvas, scaled from the source JPEG.
// Preserve the original reference photograph and recolour only its
// bottom-left legend arrow, to match the red vertical measurement arrow.
class RailDepthReferenceIllustration extends StatelessWidget {
  const RailDepthReferenceIllustration({super.key});
  static const _asset = 'Screenshot_20261205_054042.jpg';
  // Coordinates in a proportional 1664 x 1491 reference canvas.
  static const double _width = 1664;
  static const double _height = 1491;
  static const double _left = 108;
  static const double _top = 1331;
  static const double _cropWidth = 74;
  static const double _cropHeight = 120;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'Rail depth and sidewear reference illustration',
    child: AspectRatio(
      aspectRatio: _width / _height,
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(width: _width, height: _height,
          child: Stack(children: [
            Positioned.fill(child: Image.asset(_asset, fit: BoxFit.fill, excludeFromSemantics: true)),
            Positioned(
              left: _left, top: _top, width: _cropWidth, height: _cropHeight,
              child: ClipRect(child: Stack(clipBehavior: Clip.hardEdge, children: [
                Positioned(
                  left: -_left, top: -_top, width: _width, height: _height,
                  child: ColorFiltered(
                    colorFilter: const ColorFilter.matrix(<double>[
                      1, 0, 0, 0, 0,
                      0, 0.035, 0, 0, 0,
                      0, 0.035, 0, 0, 0,
                      0, 0, 0, 1, 0,
                    ]),
                    child: Image.asset(_asset, fit: BoxFit.fill, excludeFromSemantics: true),
                  ),
                ),
              ])),
            ),
          ]),
        ),
      ),
    ),
  );
}

class RailProfileChart extends StatelessWidget {
  const RailProfileChart({super.key});
  static const double chartWidth = 1490;
  static const double chartHeight = 1024;
  static const asset = 'Screenshot_20261205_052034_com_openai_chatgpt_MainActivity_edit_65572470314881.jpg';
  static const panels = <Rect>[
    Rect.fromLTWH(8, 142, 488, 205),
    Rect.fromLTWH(505, 142, 484, 205),
    Rect.fromLTWH(997, 142, 486, 205),
    Rect.fromLTWH(8, 348, 488, 196),
    Rect.fromLTWH(505, 348, 484, 196),
    Rect.fromLTWH(997, 348, 486, 196),
    Rect.fromLTWH(8, 545, 488, 184),
    Rect.fromLTWH(505, 545, 484, 184),
    Rect.fromLTWH(997, 545, 486, 184),
    Rect.fromLTWH(8, 731, 488, 190),
  ];
  static const names = <String>[
    'RT60 / 60E1 flat bottom', 'NR60 / 60E2 flat bottom',
    'RT60 / NR60 switches and crossings', '113A / 56E1 flat bottom',
    '110A flat bottom', '109 flat bottom', '98 flat bottom',
    '95RBH bullhead', '97.5 bullhead', '85 bullhead',
  ];
  static const _labels = <Rect>[
    Rect.fromLTWH(255, 257, 125, 41),
    Rect.fromLTWH(748, 257, 125, 41),
    Rect.fromLTWH(1242, 257, 125, 41),
    Rect.fromLTWH(255, 453, 125, 40),
    Rect.fromLTWH(748, 453, 125, 40),
    Rect.fromLTWH(1242, 453, 125, 40),
    Rect.fromLTWH(255, 646, 125, 40),
    Rect.fromLTWH(748, 646, 125, 40),
    Rect.fromLTWH(1242, 646, 125, 40),
    Rect.fromLTWH(255, 830, 125, 41),
  ];
  static List<int> indicesForType(String type) {
    switch (type) {
      case '60E1 / 60E2 plain line': return const [0, 1];
      case '60E1 / 60E2 S&C': return const [2];
      case '56E1 / 113A': return const [3];
      case '109 / 110A': return const [5, 4];
      case '98 FB': return const [6];
      case '95 / 97.5 BH': return const [7, 8];
      case '85 BH': return const [9];
      default: return const [];
    }
  }
  static Widget canvas() => SizedBox(
    width: chartWidth, height: chartHeight,
    child: Stack(children: [
      Positioned.fill(child: Image.asset(asset, fit: BoxFit.fill, excludeFromSemantics: true)),
      // Cover only the original label, not the numerical minimum or its units.
      for (final rect in _labels)
        Positioned.fromRect(rect: rect, child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Color(0xFFD40000), Color(0xFFA80000), Color(0xFF650000)]),
          ),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 2),
            child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
              child: Text('Minimum height', maxLines: 1,
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600))),
          ),
        )),
      // The key now uses a red highlight swatch rather than a line symbol.
      Positioned(left: 780, top: 773, width: 65, height: 23,
        child: DecoratedBox(decoration: BoxDecoration(color: const Color(0xFF080808),
          borderRadius: BorderRadius.circular(3)), child: Center(child: Container(
            width: 55, height: 16, decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4), color: const Color(0xFFC80000)),
          )))),
    ]),
  );
  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: chartWidth / chartHeight,
    child: FittedBox(fit: BoxFit.contain, child: canvas()),
  );
}

class RailProfileCrop extends StatelessWidget {
  final int index;
  final bool illustrationOnly;
  const RailProfileCrop({super.key, required this.index, this.illustrationOnly = false});
  @override
  Widget build(BuildContext context) {
    final panel = RailProfileChart.panels[index];
    final rect = illustrationOnly
      ? Rect.fromLTWH(panel.left + 15, panel.top + 37, 220, panel.height - 45)
      : panel;
    return Semantics(
      image: true,
      label: RailProfileChart.names[index] + ' — reference illustration',
      child: AspectRatio(
        aspectRatio: rect.width / rect.height,
        child: FittedBox(fit: BoxFit.contain,
          child: SizedBox(width: rect.width, height: rect.height,
            child: ClipRect(child: Stack(clipBehavior: Clip.hardEdge, children: [
              Positioned(left: -rect.left, top: -rect.top,
                width: RailProfileChart.chartWidth, height: RailProfileChart.chartHeight,
                child: RailProfileChart.canvas()),
            ])),
          ),
        ),
      ),
    );
  }
}

class RailProfileViewer extends StatefulWidget {
  final bool brandMarkings;
  final int? profileIndex;
  const RailProfileViewer({super.key, this.brandMarkings = false, this.profileIndex});
  @override
  State<RailProfileViewer> createState() => _RailProfileViewerState();
}
class _RailProfileViewerState extends State<RailProfileViewer> {
  final TransformationController _zoom = TransformationController();
  TapDownDetails? _tap;
  @override
  void dispose() { _zoom.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(title: Text(widget.brandMarkings ? 'Rail identification & brand markings' : widget.profileIndex == null ? 'Rail section profiles' : RailProfileChart.names[widget.profileIndex!])),
    bottomNavigationBar: widget.brandMarkings ? null : const SafeArea(
      child: Padding(padding: EdgeInsets.all(10), child: Text(
        'Rail section reference — check applicable dimensions and limits against the controlled standard.',
        textAlign: TextAlign.center, style: TextStyle(color: Colors.amber, fontSize: 12))),
    ),
    body: GestureDetector(
      onDoubleTapDown: (details) => _tap = details,
      onDoubleTap: () {
        if (_zoom.value.getMaxScaleOnAxis() > 1.01) {
          _zoom.value = Matrix4.identity();
        } else {
          final p = _tap?.localPosition ?? Offset.zero;
          _zoom.value = Matrix4.identity()..translate(-p.dx * 2, -p.dy * 2)..scale(3.0);
        }
      },
      child: InteractiveViewer(
        transformationController: _zoom,
        minScale: 1,
        maxScale: 8,
        child: widget.brandMarkings
          ? SizedBox.expand(child: Image.asset('a_dark_themed_infographic_table_image_like_a_rail.png', fit: BoxFit.contain))
          : Center(child: widget.profileIndex == null
              ? const RailProfileChart()
              : RailProfileCrop(index: widget.profileIndex!)),
      ),
    ),
  );
}

