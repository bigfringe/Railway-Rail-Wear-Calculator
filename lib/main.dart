import 'package:flutter/material.dart';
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
        scaffoldBackgroundColor: const Color(0xFF071820),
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
  static const panel = Color(0xFF182933);
  static const border = Color(0xFFB99459);

  final sideWear = TextEditingController();
  final measuredDepth = TextEditingController();
  final AudioPlayer _hornPlayer = AudioPlayer();
  String? railType;
  String? railAge;
  bool? withinNineMetresOfFishplate;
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
    final side = double.tryParse(sideWear.text);
    final depth = double.tryParse(measuredDepth.text);
    if (railType == null || side == null || depth == null ||
        withinNineMetresOfFishplate == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Select rail type and fishplate distance, then enter the NR4 reading and actual rail depth.'),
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
    fillColor: const Color(0xFF071820),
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
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF233744), panel, Color(0xFF101D28)]),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: Row(children: [
        Container(width: 48, height: 48, decoration: BoxDecoration(color: const Color(0xFF233744), borderRadius: BorderRadius.circular(14), border: Border.all(color: border)), child: Icon(icon, size: 27, color: gold)),
        const SizedBox(width: 10),
        Expanded(
          flex: 5,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: embedded ? 21 : 17, fontWeight: FontWeight.bold)),
            Text(subtitle, style: TextStyle(fontSize: embedded ? 16 : null, color: const Color(0xFFCFDBDE))),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 5,
          child: TextField(
            controller: controller,
            onChanged: (_) {
              if (sideResult != null || depthResult != null) {
                setState(() { sideResult = null; depthResult = null; });
              }
            },
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(fontSize: embedded ? 32 : 25, fontWeight: FontWeight.w800),
            decoration: fieldDecoration('0.0', unit: unit),
          ),
        ),
      ]),
    );
  }

  Widget infoTile(IconData icon, String label, String value) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF182933),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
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
        railType != null && withinNineMetresOfFishplate != null;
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
    final caution = !limitReached && grindAvailable < 5;
    final tone = limitReached ? Colors.redAccent : caution ? Colors.amber : const Color(0xFF00E653);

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
                  border: Border.all(color: gold, width: 1),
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
              decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF233744), panel, Color(0xFF101D28)]), borderRadius: BorderRadius.circular(18), border: Border.all(color: border)),
              child: Row(children: [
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
                const Expanded(flex: 4, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Rail type', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                ])),
                const SizedBox(width: 12),
                Expanded(
                  flex: 6,
                  child: DropdownButtonFormField<String>(
                    value: railType,
                    isExpanded: true,
                    decoration: InputDecoration(
                      hintText: 'Select rail type',
                      filled: true,
                      fillColor: const Color(0xFF071820),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFD2AC72))),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: gold, width: 2)),
                    ),
                    menuMaxHeight: 520,
                    items: railTypes.map((type) => DropdownMenuItem(
                      value: type,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: Color(0xFFB99459))),
                        ),
                        child: Text(railTypeDisplay[type]!, style: const TextStyle(fontSize: 12, height: 1.25), maxLines: 4),
                      ),
                    )).toList(),
                    selectedItemBuilder: (context) => railTypes.map((type) {
                      final display = railTypeDisplay[type]!;
                      final parts = display.split('\n');
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              parts.first,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, height: 1.0),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 5),
                            if (parts.length > 1)
                              Text(
                                parts.sublist(1).join(' '),
                                style: const TextStyle(fontSize: 10, height: 1.0),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (value) => setState(() { railType = value; sideResult = null; depthResult = null; }),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF233744), panel, Color(0xFF101D28)]), borderRadius: BorderRadius.circular(18), border: Border.all(color: border)),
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
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF233744), panel, Color(0xFF101D28)]),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: border),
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
                            colors: [Color(0xFFBBC7D0), Colors.white, Color(0xFFADBCC7), Colors.white, Color(0xFFC4D0D8)],
                            stops: [0, 0.33, 0.48, 0.7, 1],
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
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF233744), panel, Color(0xFF101D28)]),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: border),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [
                  Icon(Icons.rule, color: gold, size: 26),
                  SizedBox(width: 10),
                  Expanded(child: Text(
                    'Within 9 metres of a fishplate?',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                  )),
                ]),
                const SizedBox(height: 8),
                const Text(
                  'Select Yes if the rail is within 9 m of a fishplate, including at 9 m.',
                  style: TextStyle(color: Color(0xFFCFDBDE)),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<bool>(
                  value: withinNineMetresOfFishplate,
                  isExpanded: true,
                  hint: const Text('Select Yes or No'),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF071820),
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
                    DropdownMenuItem(value: true, child: Text('YES — within 9 metres')),
                    DropdownMenuItem(value: false, child: Text('NO — more than 9 metres away')),
                  ],
                  onChanged: (value) => setState(() {
                    withinNineMetresOfFishplate = value;
                    sideResult = null;
                    depthResult = null;
                  }),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 60,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: gold,
                  foregroundColor: Colors.black,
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
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (!revealed)
                    TweenAnimationBuilder<double>(
                      key: ValueKey(calculationId),
                      tween: Tween<double>(begin: 40.0, end: limitReached ? rawGrindAvailable : grindAvailable.toDouble()),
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
                        : '${caution ? "CAUTION — BELOW 5 mm" : "GRINDING RESULT"}\nDo not grind more than $grindAvailable mm',
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: tone)),
                    ),
                  const SizedBox(height: 12),
                  Text('NR4 lateral head loss: ${lateralLoss.toStringAsFixed(1)} mm'),
                  Text('Minimum depth used: ${sidewornMinDepth.toStringAsFixed(1)} mm'),
                  Text(withinNineMetresOfFishplate!
                      ? 'Fishplate rule: base minimum + lateral head loss'
                      : 'Fishplate rule: base minimum only (over 9 m away)'),
                  const SizedBox(height: 8),
                  const Text(
                    'Calculated rail-depth margin only. Verify the applicable controlled standards and all other grinding restrictions before work.',
                    style: TextStyle(color: Color(0xFFCFDBDE), fontSize: 12),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF233744), panel, Color(0xFF101D28)]), borderRadius: BorderRadius.circular(18), border: Border.all(color: border)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('REAL RAIL REFERENCE', style: TextStyle(color: gold, fontSize: 12, letterSpacing: 1.6, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    height: 250,
                    width: double.infinity,
                    color: Colors.white,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(72, 18, 34, 18),
                          child: Image.asset('assets/rail_reference.jpg', fit: BoxFit.contain),
                        ),
                        const Positioned(
                          left: 16, top: 38, bottom: 28,
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(Icons.arrow_upward, color: Colors.red, size: 27),
                            Expanded(child: SizedBox(width: 3, child: ColoredBox(color: Colors.red))),
                            Icon(Icons.arrow_downward, color: Colors.red, size: 27),
                          ]),
                        ),
                        const Positioned(
                          left: 48, top: 103,
                          child: Text('Rail depth\n(mm)', textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.black, fontSize: 15, fontWeight: FontWeight.w900)),
                        ),
                        const Positioned(
                          right: 52, top: 28,
                          child: Column(children: [
                            Text('Sidewear (mm)', style: TextStyle(color: Colors.black, fontSize: 15, fontWeight: FontWeight.w900)),
                            SizedBox(height: 2),
                            Row(children: [
                              Icon(Icons.arrow_back, color: Colors.red, size: 27),
                              SizedBox(width: 74, height: 3, child: ColoredBox(color: Colors.red)),
                              Icon(Icons.arrow_forward, color: Colors.red, size: 27),
                            ]),
                          ]),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                  Row(children:[Icon(Icons.height, color: gold, size: 18), SizedBox(width:6), Text('Rail depth', style: TextStyle(fontWeight: FontWeight.w700))]),
                  Row(children:[Icon(Icons.compare_arrows, color: gold, size: 18), SizedBox(width:6), Text('Sidewear', style: TextStyle(fontWeight: FontWeight.w700))]),
                ]),
              ]),
            ),
            const SizedBox(height: 14),
            const Text('RAIL DEPTH & SIDEWEAR', style: TextStyle(color: gold, fontSize: 13, letterSpacing: 1.8, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Column(children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF233744), panel, Color(0xFF101D28)]), borderRadius: BorderRadius.circular(18), border: Border.all(color: border)),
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
                decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF233744), panel, Color(0xFF101D28)]), borderRadius: BorderRadius.circular(18), border: Border.all(color: border)),
                child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('📖  QUICK REFERENCE', style: TextStyle(fontWeight: FontWeight.w800)),
                  Divider(),
                  Text('NR4 relationship\nL = 9 − 0.5S'),
                  Divider(),
                  Text('Pre-1979 rail\nUltrasonic test required before grinding'),
                  Divider(),
                  Text('Fishplate distance rule (GCRT5021, Table 19)\nWithin 9 m: base minimum + L\nOver 9 m: base minimum'),
                ]),
              ),
            ]),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF233744), panel, Color(0xFF101D28)]),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(8, 6, 8, 12),
                    child: Text('RAIL SECTION ENGINEERING PROFILES',
                      style: TextStyle(color: gold, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const RailProfileViewer(),
                    )),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: const RailSectionReference(),
                    ),
                  ),
                  const Center(child: Text('Tap to enlarge • Pinch or double-tap to zoom')),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF233744), panel, Color(0xFF101D28)]),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: border),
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
  bool opening = true;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(seconds: 4), () {
      if (mounted) setState(() => opening = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      ExcludeFocus(excluding: opening, child: widget.child),
      if (opening)
        BlockSemantics(child: ColoredBox(
          color: Colors.black,
          child: Image.asset('assets/think_atlas.gif',
              fit: BoxFit.contain, semanticLabel: 'Think Atlas'),
        )),
    ]);
  }
}

class RailProfileViewer extends StatefulWidget {
  final bool brandMarkings;
  const RailProfileViewer({super.key, this.brandMarkings = false});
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
    appBar: AppBar(title: Text(widget.brandMarkings ? 'Rail identification & brand markings' : 'Rail section profiles')),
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
        child: widget.brandMarkings ? SizedBox.expand(child: Image.asset('a_dark_themed_infographic_table_image_like_a_rail.png', fit: BoxFit.contain)) : const Center(child: RailSectionReference()),
      ),
    ),
  );
}

class RailSectionReference extends StatelessWidget {
  const RailSectionReference({super.key});
  @override
  Widget build(BuildContext context) {
    const entries = <List<String>>[
      ['RT60 / 60E1', '72', '172', '158'],
      ['NR60 / 60E2', '72', '172', '158'],
      ['60E1 / E2 S&C', '72', '172', '162'],
      ['113A / 56E1', '69.85', '158.75', '145'],
      ['110A', '', '', ''],
      ['109 FB', '', '', ''],
      ['98 FB', '', '', ''],
      ['95RBH', '69.85', '145.26', '131'],
      ['97.5 BH', '', '', ''],
      ['85 BH', '', '', ''],
    ];
    return Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('UK RAIL SECTIONS • DRAFT REFERENCE', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFF0BE68), fontWeight: FontWeight.bold)),
      for (int i = 0; i < entries.length; i += 3)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (int j = i; j < i + 3; j++)
            Expanded(child: j >= entries.length ? const SizedBox() : Padding(
              padding: const EdgeInsets.all(2),
              child: AspectRatio(aspectRatio: 0.85, child: CustomPaint(painter: _ReferenceSectionPainter(entries[j]))),
            )),
        ]),
      const Text('Schematic only. Historical no-sidewear limits; not grinding authority. Current controlled standard and legacy dimensions require verification.', textAlign: TextAlign.center, style: TextStyle(fontSize: 10)),
    ]);
  }
}
class _ReferenceSectionPainter extends CustomPainter {
  final List<String> data;
  _ReferenceSectionPainter(this.data);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 120, size.height / 142);
    const gold = Color(0xFFF0BE68);
    final edge = Paint()..color=gold..style=PaintingStyle.stroke..strokeWidth=0.8;
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(1,1,118,140),const Radius.circular(5)),edge);
    void label(String value,double x,double y,Color color,double font) {
      final p=TextPainter(text:TextSpan(text:value,style:TextStyle(color:color,fontSize:font,fontWeight:FontWeight.bold)),textDirection:TextDirection.ltr,textAlign:TextAlign.center)..layout(maxWidth:116);
      p.paint(canvas,Offset(x-p.width/2,y));
    }
    label(data[0],60,5,gold,9);
    if(data[1].isEmpty) {
      label('Dimensions pending',60,60,Colors.white,9);
      canvas.restore(); return;
    }
    final h=double.parse(data[2]), w=double.parse(data[1]), min=double.parse(data[3]);
    final scale=78/h, half=w*scale/2, left=54-half,right=54+half;
    final top=32.0, bottom=110.0;
    final bh=data[0].contains('BH');
    final path=Path()..moveTo(left,top+3)..quadraticBezierTo(54,top-3,right,top+3)..lineTo(right,top+16)..quadraticBezierTo(right,top+20,58,top+24)..lineTo(58,bottom-15)..lineTo(bh?right:88,bottom-7)..lineTo(bh?right:88,bottom)..lineTo(bh?left:20,bottom)..lineTo(bh?left:20,bottom-7)..lineTo(50,bottom-15)..lineTo(50,top+24)..quadraticBezierTo(left,top+20,left,top+16)..close();
    canvas.drawPath(path,Paint()..shader=const LinearGradient(colors:[Color(0xFF777D82),Color(0xFFE5E7EA),Color(0xFF92999E)]).createShader(const Rect.fromLTWH(20,32,68,78)));
    canvas.drawLine(Offset(left,26),Offset(right,26),edge);
    canvas.drawLine(const Offset(99,32),const Offset(99,110),edge);
    for(final x in [left,right]) {canvas.drawLine(Offset(x,23),Offset(x,29),edge);}
    for(final y in [32.0,110.0]) {canvas.drawLine(Offset(96,y),Offset(102,y),edge);}
    label('${data[1]} mm',54,16,gold,8);
    label(data[2],99,64,gold,7);
    final y=bottom-min*scale;
    canvas.drawLine(Offset(left-3,y),Offset(right+3,y),Paint()..color=Colors.redAccent..strokeWidth=2);
    label('Min ${data[3]} mm',60,114,Colors.redAccent,9);
    label('Wear ${(h-min).toStringAsFixed(2)} mm',60,127,Colors.white,8);
    canvas.restore();
  }
  @override
  bool shouldRepaint(covariant _ReferenceSectionPainter oldDelegate)=>oldDelegate.data!=data;
}
