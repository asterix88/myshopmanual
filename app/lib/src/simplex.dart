/// SimpleX tab of Konversi Satuan: hydraulic torque wrench tables. The pump
/// pressure to set for a wanted torque is the torque divided by the tool's
/// torque factor. Enerpac prints the factors in its S-Series manual
/// (section 6.2); Hytorc prints only the chart, so its factors are fitted to
/// that chart (least squares through zero; the chart itself is shown as
/// printed and differs from the factor by 1.3 % at most).
library;

/// Metric (Nm, bar) or imperial (ft.lb, psi).
enum TorqueSystem {
  metric('Nm', 'bar', 'Bar'),
  imperial('ft.lb', 'psi', 'Psi');

  const TorqueSystem(this.torque, this.pressure, this.pressureLabel);

  final String torque;
  final String pressure;

  /// How the pressure starts the formula line ("Bar = Torque / 6.3370").
  final String pressureLabel;
}

class WrenchSeries {
  const WrenchSeries(this.name, {required this.metric, required this.imperial, required this.metricRows, required this.imperialRows});

  final String name;
  final double metric;
  final double imperial;

  /// The maker's chart: (pressure, torque) rows, pressure going up.
  final List<(int, int)> metricRows;
  final List<(int, int)> imperialRows;

  double factor(TorqueSystem s) => s == TorqueSystem.metric ? metric : imperial;
  List<(int, int)> rows(TorqueSystem s) => s == TorqueSystem.metric ? metricRows : imperialRows;

  /// The highest pressure of the chart: the tool's limit.
  int maxPressure(TorqueSystem s) => rows(s).last.$1;
}

class WrenchBrand {
  const WrenchBrand(this.name, this.source, this.series);

  final String name;

  /// The maker's manual the numbers come from.
  final String source;
  final List<WrenchSeries> series;

  WrenchSeries named(String name) => series.firstWhere((s) => s.name == name, orElse: () => series.first);
}

List<(int, int)> _byFactor(double factor, int from, int to, int step) => [
      for (var p = from; p <= to; p += step) (p, (p * factor + 1e-9).round()),
    ];

WrenchSeries _enerpac(String name, double metric, double imperial) => WrenchSeries(
      name,
      metric: metric,
      imperial: imperial,
      metricRows: _byFactor(metric, 70, 690, 10),
      imperialRows: _byFactor(imperial, 1000, 10000, 500),
    );

final enerpac = WrenchBrand('Enerpac', 'https://literature.enerpac.com/pdf/L4105_d_EN.pdf', [
  _enerpac('S1500X', 2.8295, 0.144),
  _enerpac('S3000X', 6.3370, 0.3225),
  _enerpac('S6000X', 12.0845, 0.615),
]);

/// Hytorc MXT chart: metric pressure is printed as "100 x kPa", which is bar.
const hytorc = WrenchBrand('Hytorc', 'https://www.hytorcwest.com/wp-content/uploads/2022/08/MXT-All-in-One.pdf', [
  WrenchSeries(
    '3MXT',
    metric: 6.3388,
    imperial: 0.3223,
    metricRows: [
      (100, 626), (120, 756), (140, 880), (160, 1010), (180, 1134), (200, 1259), (220, 1388), (240, 1513),
      (260, 1636), (280, 1760), (300, 1895), (320, 2023), (340, 2151), (360, 2282), (380, 2405), (400, 2530),
      (420, 2654), (440, 2783), (460, 2908), (480, 3037), (500, 3165), (520, 3293), (540, 3421), (560, 3555),
      (580, 3683), (600, 3811), (620, 3945), (640, 4070), (660, 4192), (680, 4317), (690, 4379),
    ],
    imperialRows: [
      (1500, 480), (1600, 512), (1800, 576), (2000, 640), (2200, 704), (2400, 768), (2600, 832), (2800, 896),
      (3000, 960), (3200, 1024), (3400, 1088), (3600, 1152), (3800, 1216), (4000, 1280), (4200, 1346),
      (4400, 1412), (4600, 1478), (4800, 1544), (5000, 1610), (5200, 1674), (5400, 1738), (5600, 1802),
      (5800, 1866), (6000, 1930), (6200, 1994), (6400, 2058), (6600, 2122), (6800, 2186), (7000, 2250),
      (7200, 2316), (7400, 2382), (7600, 2448), (7800, 2514), (8000, 2580), (8200, 2646), (8400, 2712),
      (8600, 2778), (8800, 2844), (9000, 2910), (9200, 2974), (9400, 3038), (9600, 3102), (9800, 3166),
      (10000, 3230),
    ],
  ),
  WrenchSeries(
    '5MXT',
    metric: 10.9839,
    imperial: 0.5585,
    metricRows: [
      (100, 1088), (120, 1312), (140, 1527), (160, 1754), (180, 1971), (200, 2189), (220, 2416), (240, 2633),
      (260, 2849), (280, 3067), (300, 3294), (320, 3511), (340, 3727), (360, 3956), (380, 4172), (400, 4389),
      (420, 4607), (440, 4834), (460, 5052), (480, 5278), (500, 5496), (520, 5712), (540, 5930), (560, 6156),
      (580, 6374), (600, 6590), (620, 6819), (640, 7036), (660, 7252), (680, 7470), (690, 7578),
    ],
    imperialRows: [
      (1500, 835), (1600, 890), (1800, 1000), (2000, 1110), (2200, 1222), (2400, 1334), (2600, 1446),
      (2800, 1558), (3000, 1670), (3200, 1782), (3400, 1894), (3600, 2006), (3800, 2118), (4000, 2230),
      (4200, 2342), (4400, 2454), (4600, 2566), (4800, 2678), (5000, 2790), (5200, 2902), (5400, 3014),
      (5600, 3126), (5800, 3238), (6000, 3350), (6200, 3462), (6400, 3574), (6600, 3686), (6800, 3798),
      (7000, 3910), (7200, 4022), (7400, 4134), (7600, 4246), (7800, 4358), (8000, 4470), (8200, 4582),
      (8400, 4694), (8600, 4806), (8800, 4918), (9000, 5030), (9200, 5142), (9400, 5254), (9600, 5366),
      (9800, 5478), (10000, 5590),
    ],
  ),
]);

final wrenchBrands = [enerpac, hytorc];

WrenchBrand wrenchBrand(String name) => wrenchBrands.firstWhere((b) => b.name == name, orElse: () => enerpac);

/// Whole numbers with spaced thousands, as in the makers' charts: 1 331.
String groupDigits(int n) {
  final s = n.abs().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');
  return n < 0 ? '-$s' : s;
}
