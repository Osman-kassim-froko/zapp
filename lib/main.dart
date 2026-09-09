// zApp — automatic personal finance tracker
// Single-file Flutter app. Replace lib/main.dart with this file.
//
// pubspec dependencies required:
//   flutter_sms_inbox, permission_handler, intl, shared_preferences
// No chart package needed — the charts here are hand-painted so nothing breaks
// when a third-party library changes its API.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_sms_inbox/flutter_sms_inbox.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ledger/ledger_engine.dart' as ledger;

const _widgetChannel = MethodChannel('zapp/widget');

Future<void> _refreshHomeScreenWidget() async {
  try {
    await _widgetChannel.invokeMethod<void>('update');
  } on MissingPluginException {
    // Home-screen widgets are only available on Android.
  } on PlatformException {
    // A widget refresh must never make a successful balance sync fail.
  }
}

// =============================================================================
// ENTRY POINT
// =============================================================================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ZAppLoadingScreen());
  final prefs = await SharedPreferences.getInstance();
  final settings = Settings(prefs)..load();
  final store = FinanceStore(prefs)..loadCache();
  runApp(ZApp(settings: settings, store: store));
}

class ZAppLoadingScreen extends StatelessWidget {
  const ZAppLoadingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1E1B4B), Color(0xFF0F172A)],
            ),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: SvgPicture.asset(
                    'assets/branding/zApp_logo.svg',
                    width: 112,
                    height: 112,
                  ),
                ),
                const SizedBox(height: 20),
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFF38BDF8),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ZApp extends StatelessWidget {
  final Settings settings;
  final FinanceStore store;
  const ZApp({super.key, required this.settings, required this.store});

  @override
  Widget build(BuildContext context) {
    return AppScope(
      settings: settings,
      store: store,
      child: AnimatedBuilder(
        animation: settings,
        builder: (context, _) {
          final accent = settings.accent;
          return MaterialApp(
            title: 'zApp',
            debugShowCheckedModeBanner: false,
            themeMode: settings.themeMode,
            theme: buildTheme(Brightness.light, accent, settings.skin),
            darkTheme: buildTheme(Brightness.dark, accent, settings.skin),
            home: const HomeShell(),
          );
        },
      ),
    );
  }
}

/// Makes [Settings] and [FinanceStore] reachable from anywhere in the tree
/// without pulling in a state-management package.
class AppScope extends InheritedWidget {
  final Settings settings;
  final FinanceStore store;
  const AppScope({
    super.key,
    required this.settings,
    required this.store,
    required super.child,
  });

  static AppScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope oldWidget) => false;
}

// =============================================================================
// THEME
// =============================================================================

class AccentOption {
  final String name;
  final Color light;
  final Color dark;
  const AccentOption(this.name, this.light, this.dark);
}

const List<AccentOption> kAccents = [
  AccentOption('Jade', Color(0xFF0E9F6E), Color(0xFF2ED3A0)),
  AccentOption('Indigo', Color(0xFF4F46E5), Color(0xFF8B87FF)),
  AccentOption('Ember', Color(0xFFE0602A), Color(0xFFFF8A4C)),
  AccentOption('Ocean', Color(0xFF0B7FBF), Color(0xFF38BDF8)),
  AccentOption('Plum', Color(0xFF9333EA), Color(0xFFC084FC)),
  AccentOption('Clay', Color(0xFFB45309), Color(0xFFF0B429)),
  AccentOption('Pink', Color(0xFFE83E8C), Color(0xFFFF8AC0)),
  AccentOption('Black Steel', Color(0xFF607D8B), Color(0xFFB0BEC5)),
];

class SkinOption {
  final String name;
  final Color lightBackground;
  final Color darkBackground;
  final Color lightCard;
  final Color darkCard;
  final Color accent;
  const SkinOption(
    this.name,
    this.lightBackground,
    this.darkBackground,
    this.lightCard,
    this.darkCard,
    this.accent,
  );
}

const List<SkinOption> kSkins = [
  SkinOption(
    'Classic',
    Color(0xFFF1F3F5),
    Color(0xFF202124),
    Colors.white,
    Color(0xFF303134),
    Color(0xFF3F51B5),
  ),
  SkinOption(
    'Pink Pantress',
    Color(0xFFFFF0F7),
    Color(0xFF321827),
    Color(0xFFFFF9FC),
    Color(0xFF4A2239),
    Color(0xFFE83E8C),
  ),
  SkinOption(
    'Black Steel',
    Color(0xFFE6EAEE),
    Color(0xFF101317),
    Color(0xFFF8FAFC),
    Color(0xFF1D232A),
    Color(0xFF607D8B),
  ),
];

ThemeData buildTheme(
  Brightness brightness,
  int accentIndex, [
  int skinIndex = 0,
]) {
  final dark = brightness == Brightness.dark;
  final a = kAccents[accentIndex.clamp(0, kAccents.length - 1)];
  final skin = kSkins[skinIndex.clamp(0, kSkins.length - 1)];
  final accent = dark ? a.dark : a.light;
  final bg = dark ? skin.darkBackground : skin.lightBackground;
  final surface = dark ? skin.darkCard : skin.lightCard;
  final onSurface = dark ? Colors.white : const Color(0xFF171B22);

  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Pinterest Sans',
    brightness: brightness,
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
    ).copyWith(primary: accent, surface: surface, onSurface: onSurface),
    splashFactory: InkRipple.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      foregroundColor: onSurface,
      systemOverlayStyle: dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
    ),
  );
}

class Sk {
  final BuildContext c;
  Sk(this.c);
  bool get dark => Theme.of(c).brightness == Brightness.dark;
  Color get accent => Theme.of(c).colorScheme.primary;
  Color get bg => Theme.of(c).scaffoldBackgroundColor;
  SkinOption get skin => kSkins[AppScope.of(c).settings.skin];
  Color get card => dark ? skin.darkCard : skin.lightCard;
  Color get cardAlt => dark
      ? Color.lerp(skin.darkCard, Colors.black, 0.18)!
      : Color.lerp(skin.lightCard, skin.lightBackground, 0.55)!;
  Color get ink => dark ? Colors.white : const Color(0xFF171B22);
  Color get muted => dark ? const Color(0xFFB0B7C0) : const Color(0xFF6B7280);
  Color get line =>
      dark ? Colors.white.withValues(alpha: 0.14) : const Color(0xFFE0E4E8);
  Color get up => dark ? const Color(0xFF34D399) : const Color(0xFF0E9F6E);
  Color get down => dark ? const Color(0xFFFB7185) : const Color(0xFFDC2626);
}

Sk sk(BuildContext c) => Sk(c);

class Settings extends ChangeNotifier {
  final SharedPreferences p;
  Settings(this.p);
  ThemeMode themeMode = ThemeMode.system;
  int accent = 0;
  int skin = 0;
  bool hideBalances = false;
  bool compact = false;
  int scanDepth = 2000;
  String? mainCurrency;
  Set<String> hiddenWallets = {};
  double? monthlyIncome;
  double? monthlyTarget;

  void load() {
    themeMode =
        ThemeMode.values[(p.getInt('themeMode') ?? 0).clamp(
          0,
          ThemeMode.values.length - 1,
        )];
    accent = p.getInt('accent') ?? 0;
    skin = (p.getInt('skin') ?? 0).clamp(0, kSkins.length - 1);
    hideBalances = p.getBool('hideBalances') ?? false;
    compact = p.getBool('compact') ?? false;
    scanDepth = (p.getInt('scanDepth') ?? 2000).clamp(100, 5000);
    mainCurrency = p.getString('mainCurrency');
    hiddenWallets = (p.getStringList('hiddenWallets') ?? []).toSet();
    monthlyIncome = p.getDouble('monthlyIncome');
    monthlyTarget = p.getDouble('monthlyTarget');
    notifyListeners();
  }

  void setTheme(ThemeMode m) {
    themeMode = m;
    p.setInt('themeMode', m.index);
    notifyListeners();
  }

  void setAccent(int i) {
    accent = i;
    p.setInt('accent', i);
    notifyListeners();
  }

  void setSkin(int i) {
    skin = i.clamp(0, kSkins.length - 1);
    p.setInt('skin', skin);
    notifyListeners();
  }

  void toggleHideBalances() {
    hideBalances = !hideBalances;
    p.setBool('hideBalances', hideBalances);
    notifyListeners();
  }

  void setCompact(bool v) {
    compact = v;
    p.setBool('compact', v);
    notifyListeners();
  }

  void setScanDepth(int v) {
    scanDepth = v.clamp(100, 5000);
    p.setInt('scanDepth', scanDepth);
    notifyListeners();
  }

  void setMainCurrency(String? c) {
    mainCurrency = c;
    c == null ? p.remove('mainCurrency') : p.setString('mainCurrency', c);
    notifyListeners();
  }

  void toggleWalletHidden(String name) {
    hiddenWallets.contains(name)
        ? hiddenWallets.remove(name)
        : hiddenWallets.add(name);
    p.setStringList('hiddenWallets', hiddenWallets.toList());
    notifyListeners();
  }

  void setMonthlyIncome(double? value) {
    monthlyIncome = value;
    value == null
        ? p.remove('monthlyIncome')
        : p.setDouble('monthlyIncome', value);
    notifyListeners();
  }

  void setMonthlyTarget(double? value) {
    monthlyTarget = value;
    value == null
        ? p.remove('monthlyTarget')
        : p.setDouble('monthlyTarget', value);
    notifyListeners();
  }
}

// =============================================================================
// MODELS
// =============================================================================

class Txn {
  final String wallet;
  final String? who;
  final double amount;
  final String currency;
  final DateTime date;
  final bool inflow;
  final String category;
  final double fee;
  final double? balanceAfter;
  final String raw;

  Txn({
    required this.wallet,
    required this.who,
    required this.amount,
    required this.currency,
    required this.date,
    required this.inflow,
    required this.category,
    required this.fee,
    required this.balanceAfter,
    required this.raw,
  });

  String get label => (who != null && who!.trim().isNotEmpty) ? who! : category;

  String get searchText => [
    label,
    who ?? '',
    wallet,
    category,
    raw,
    amount.toStringAsFixed(2),
    DateFormat('d MMM yyyy').format(date),
    DateFormat('d MMMM yyyy').format(date),
    DateFormat('yyyy-MM-dd').format(date),
    DateFormat('MMMM y').format(date),
  ].join(' ').toLowerCase();

  Map<String, dynamic> toJson() => {
    'w': wallet,
    'n': who,
    'a': amount,
    'c': currency,
    'd': date.millisecondsSinceEpoch,
    'i': inflow,
    'g': category,
    'f': fee,
    'b': balanceAfter,
    'r': raw,
  };

  static Txn fromJson(Map<String, dynamic> j) {
    final who = j['n'] as String?;
    final inflow = j['i'] as bool;
    final raw = (j['r'] as String?) ?? '';
    return Txn(
      wallet: j['w'] as String,
      who: who,
      amount: (j['a'] as num).toDouble(),
      currency: j['c'] as String,
      date: DateTime.fromMillisecondsSinceEpoch(j['d'] as int),
      inflow: inflow,
      category: _repairStoredCategory(j['g'] as String, raw, inflow, who),
      fee: (j['f'] as num?)?.toDouble() ?? 0,
      balanceAfter: (j['b'] as num?)?.toDouble(),
      raw: raw,
    );
  }
}

class Wallet {
  final String name;
  final Color color;
  final IconData icon;
  double? balance;
  String currency;
  DateTime? balanceAt;
  final List<Txn> txns = [];

  Wallet({
    required this.name,
    required this.color,
    required this.icon,
    this.balance,
    this.currency = 'GHS',
    this.balanceAt,
  });

  double get monthIn => _sum(true);
  double get monthOut => _sum(false);

  double _sum(bool inflow) {
    final now = DateTime.now();
    double t = 0;
    for (final x in txns) {
      if (x.inflow == inflow &&
          x.date.year == now.year &&
          x.date.month == now.month) {
        t += x.amount;
      }
    }
    return t;
  }
}

class BudgetItem {
  final String id;
  String name;
  double estimate;
  double? actual;
  bool purchased;

  BudgetItem({
    required this.id,
    required this.name,
    required this.estimate,
    this.actual,
    this.purchased = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'estimate': estimate,
    'actual': actual,
    'purchased': purchased,
  };

  static BudgetItem fromJson(Map<String, dynamic> json) => BudgetItem(
    id: json['id'] as String,
    name: json['name'] as String,
    estimate: (json['estimate'] as num).toDouble(),
    actual: (json['actual'] as num?)?.toDouble(),
    purchased: json['purchased'] as bool? ?? false,
  );
}

class BudgetPlan {
  final String id;
  String name;
  String currency;
  DateTime createdAt;
  bool archived;
  final List<BudgetItem> items;

  BudgetPlan({
    required this.id,
    required this.name,
    required this.currency,
    required this.createdAt,
    this.archived = false,
    List<BudgetItem>? items,
  }) : items = items ?? [];

  double get estimated => items.fold(0, (sum, item) => sum + item.estimate);
  double get actual => items.fold(0, (sum, item) => sum + (item.actual ?? 0));
  double get remaining => estimated - actual;
  int get completedItems => items.where((item) => item.purchased).length;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'currency': currency,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'archived': archived,
    'items': items.map((item) => item.toJson()).toList(),
  };

  static BudgetPlan fromJson(Map<String, dynamic> json) => BudgetPlan(
    id: json['id'] as String,
    name: json['name'] as String,
    currency: json['currency'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(json['createdAt'] as int),
    archived: json['archived'] as bool? ?? false,
    items: (json['items'] as List<dynamic>? ?? [])
        .map(
          (item) => BudgetItem.fromJson((item as Map).cast<String, dynamic>()),
        )
        .toList(),
  );
}

// =============================================================================
// CURRENCY HELPERS
// =============================================================================

const Map<String, String> kCurrencySymbols = {
  'GHS': '₵',
  'NGN': '₦',
  'KES': 'KSh ',
  'UGX': 'USh ',
  'TZS': 'TSh ',
  'RWF': 'RF ',
  'ZMW': 'K',
  'ZAR': 'R',
  'XOF': 'CFA ',
  'XAF': 'FCFA ',
  'EGP': 'E£',
  'MAD': 'MAD ',
  'USD': '\$',
  'EUR': '€',
  'GBP': '£',
  'CAD': 'C\$',
  'AUD': 'A\$',
  'INR': '₹',
  'JPY': '¥',
  'CNY': 'CN¥',
  'AED': 'AED ',
  'SAR': 'SAR ',
};

String currencySymbol(String code) => kCurrencySymbols[code] ?? '$code ';

String money(double v, String code) =>
    currencySymbol(code) + NumberFormat('#,##0.00').format(v);

String moneyShort(double v, String code) {
  final s = currencySymbol(code);
  if (v.abs() >= 100000) {
    return s + NumberFormat.compact().format(v);
  }
  return s + NumberFormat('#,##0').format(v);
}

// =============================================================================
// PROVIDER DIRECTORY
// =============================================================================
// Matched against the SMS sender ID. Add your own bank here if it is missed —
// the "tokens" are lowercase fragments, spaces and symbols are stripped first.

class ProviderDef {
  final String name;
  final List<String> tokens;
  final int color;
  final String icon; // 'momo' | 'bank' | 'wallet' | 'card'
  const ProviderDef(this.name, this.tokens, this.color, this.icon);
}

const List<ProviderDef> kProviders = [
  // --- Ghana mobile money ---
  ProviderDef('MTN MoMo', ['mtn', 'mobilemoney', 'momo'], 0xFFFFCC00, 'momo'),
  ProviderDef(
    'Telecel Cash',
    ['telecel', 'vodafone', 'vodafonecash', 'tcash'],
    0xFFE60000,
    'momo',
  ),
  ProviderDef(
    'AT Money',
    ['airteltigo', 'atmoney', 'airtel', 'tigo'],
    0xFF0057B8,
    'momo',
  ),
  ProviderDef('Zeepay', ['zeepay'], 0xFF00A499, 'wallet'),
  ProviderDef('Hubtel', ['hubtel'], 0xFF01AEEF, 'wallet'),
  ProviderDef('ExpressPay', ['expresspay'], 0xFF00539F, 'wallet'),
  // --- Ghana banks ---
  ProviderDef('GCB Bank', ['gcb', 'gcbbank'], 0xFF0075C9, 'bank'),
  ProviderDef('Stanbic', ['stanbic'], 0xFF0033A0, 'bank'),
  ProviderDef('Ecobank', ['ecobank'], 0xFF00587C, 'bank'),
  ProviderDef('Absa', ['absa', 'barclaysgh'], 0xFFDC0032, 'bank'),
  ProviderDef('Fidelity', ['fidelity'], 0xFF00539B, 'bank'),
  ProviderDef('CalBank', ['calbank', 'cal bank'], 0xFF9B1B30, 'bank'),
  ProviderDef('Zenith', ['zenith'], 0xFFC8102E, 'bank'),
  ProviderDef('UBA', ['ubagh', 'ubabank', 'uba'], 0xFFD5202E, 'bank'),
  ProviderDef('Access Bank', ['accessbank', 'accessgh'], 0xFFF57C00, 'bank'),
  ProviderDef('ADB', ['adbbank', 'agricbank'], 0xFF008C45, 'bank'),
  ProviderDef('Republic Bank', ['republic'], 0xFF00539F, 'bank'),
  ProviderDef('Prudential', ['prudential'], 0xFF7A1F3D, 'bank'),
  ProviderDef('CBG', ['consolidated', 'cbgbank'], 0xFF1B5E20, 'bank'),
  ProviderDef('GT Bank', ['gtbank', 'gtb'], 0xFFDD4814, 'bank'),
  ProviderDef(
    'Stanchart',
    ['standardchartered', 'stanchart', 'scbank'],
    0xFF0473EA,
    'bank',
  ),
  ProviderDef('OmniBSIC', ['omnibsic', 'omni'], 0xFF00539F, 'bank'),
  ProviderDef('First Atlantic', ['firstatlantic', 'fabl'], 0xFF12395B, 'bank'),
  // --- Nigeria ---
  ProviderDef('OPay', ['opay'], 0xFF1A73E8, 'wallet'),
  ProviderDef('PalmPay', ['palmpay'], 0xFF6C2BD9, 'wallet'),
  ProviderDef('Kuda', ['kuda'], 0xFF40196D, 'bank'),
  ProviderDef('Moniepoint', ['moniepoint'], 0xFF0357EE, 'bank'),
  ProviderDef('First Bank', ['firstbank', 'fbnmobile'], 0xFF00265C, 'bank'),
  ProviderDef('Sterling', ['sterling'], 0xFFDA291C, 'bank'),
  ProviderDef('FCMB', ['fcmb'], 0xFF5C2D91, 'bank'),
  ProviderDef('Wema', ['wema', 'alat'], 0xFF6B1E74, 'bank'),
  // --- East & Southern Africa ---
  ProviderDef('M-PESA', ['mpesa', 'safaricom'], 0xFF1CAA4B, 'momo'),
  ProviderDef('Equity', ['equitybank', 'equitel'], 0xFFB01E24, 'bank'),
  ProviderDef('KCB', ['kcb'], 0xFF00693E, 'bank'),
  ProviderDef(
    'Co-op Bank',
    ['coopbank', 'cooperativebank'],
    0xFF00693E,
    'bank',
  ),
  ProviderDef('NCBA', ['ncba'], 0xFF6A1B32, 'bank'),
  ProviderDef('Capitec', ['capitec'], 0xFF00447C, 'bank'),
  ProviderDef('FNB', ['fnb'], 0xFF008C4A, 'bank'),
  ProviderDef('TymeBank', ['tymebank', 'tyme'], 0xFFFFCC00, 'bank'),
  // --- Global ---
  ProviderDef('Revolut', ['revolut'], 0xFF191C1F, 'card'),
  ProviderDef('Monzo', ['monzo'], 0xFFFF4F64, 'card'),
  ProviderDef('Wise', ['wise', 'transferwise'], 0xFF9FE870, 'wallet'),
  ProviderDef('PayPal', ['paypal'], 0xFF003087, 'wallet'),
  ProviderDef('Chase', ['chase'], 0xFF117ACA, 'bank'),
  ProviderDef('HSBC', ['hsbc'], 0xFFDB0011, 'bank'),
  ProviderDef('Barclays', ['barclays'], 0xFF00AEEF, 'bank'),
  ProviderDef('NatWest', ['natwest'], 0xFF5A287F, 'bank'),
  ProviderDef('Lloyds', ['lloyds'], 0xFF006A4D, 'bank'),
  ProviderDef('Santander', ['santander'], 0xFFEC0000, 'bank'),
  ProviderDef('Citi', ['citibank', 'citi'], 0xFF003B70, 'bank'),
  ProviderDef('Cash App', ['cashapp', 'square'], 0xFF00D632, 'wallet'),
  ProviderDef('Venmo', ['venmo'], 0xFF3D95CE, 'wallet'),
  ProviderDef('N26', ['n26'], 0xFF36A18B, 'bank'),
  ProviderDef('HDFC', ['hdfc'], 0xFF004C8F, 'bank'),
  ProviderDef('ICICI', ['icici'], 0xFFF37E20, 'bank'),
  ProviderDef('SBI', ['sbiupi', 'sbibank', 'sbi'], 0xFF2D5DA9, 'bank'),
  ProviderDef('Paytm', ['paytm'], 0xFF00BAF2, 'wallet'),
  ProviderDef('PhonePe', ['phonepe'], 0xFF5F259F, 'wallet'),
];

IconData iconFor(String kind) {
  switch (kind) {
    case 'momo':
      return Icons.phone_android;
    case 'bank':
      return Icons.account_balance;
    case 'card':
      return Icons.credit_card;
    default:
      return Icons.account_balance_wallet;
  }
}

int colorFromName(String name) {
  int h = 0;
  for (final c in name.codeUnits) {
    h = (h * 31 + c) & 0x7FFFFFFF;
  }
  const palette = [
    0xFF2563EB,
    0xFF0E9F6E,
    0xFFD97706,
    0xFF9333EA,
    0xFFDB2777,
    0xFF0891B2,
    0xFF65A30D,
    0xFFDC2626,
  ];
  return palette[h % palette.length];
}

// =============================================================================
// CATEGORIES
// =============================================================================

const Map<String, List<String>> kCategoryRules = {
  'Airtime & Data': [
    'airtime',
    'data bundle',
    'bundle',
    'recharge',
    'top up',
    'topup',
    'top-up',
    'megabyte',
    'internet bundle',
  ],
  'Transport': [
    'uber',
    'bolt',
    'yango',
    'shaxi',
    'trotro',
    'fuel',
    'petrol',
    'goil',
    'shell',
    'total energies',
    'taxi',
    'transport',
    'fare',
    'ride',
  ],
  'Food & Drink': [
    'restaurant',
    'kfc',
    'pizza',
    'papaye',
    'chicken',
    'glovo',
    'jumia food',
    'bolt food',
    'eatery',
    'cafe',
    'coffee',
    'bar ',
    'food',
  ],
  'Shopping': [
    'jumia',
    'melcom',
    'shoprite',
    'amazon',
    'boutique',
    'store',
    'mall',
    'supermarket',
    'shop',
    'market',
  ],
  'Bills & Utilities': [
    'ecg',
    'electricity',
    'power',
    'water',
    'ghana water',
    'dstv',
    'gotv',
    'startimes',
    'netflix',
    'spotify',
    'subscription',
    'rent',
    'wifi',
    'broadband',
    'prepaid',
    'utility',
  ],
  'Health': ['pharmacy', 'hospital', 'clinic', 'medical', 'drug', 'nhis'],
  'Education': [
    'school',
    'tuition',
    'university',
    'college',
    'academy',
    'wassce',
    'exam',
  ],
  'Betting': [
    'betway',
    'betting',
    'sportybet',
    'sporty',
    'msport',
    '1xbet',
    'lotto',
    'premier bet',
    'stake',
  ],
  'Savings': [
    'susu',
    'fixed deposit',
    'investment',
    'mutual fund',
    'treasury',
    'savings',
  ],
  'Cash Out': ['cash out', 'cashout', 'withdraw', 'atm', 'agent'],
  'Charges': ['e-levy', 'elevy', 'levy', 'charge', 'fee', 'commission', 'tax'],
};

const Map<String, int> kCategoryColors = {
  'Airtime & Data': 0xFF3B82F6,
  'Transport': 0xFF14B8A6,
  'Food & Drink': 0xFFF97316,
  'Shopping': 0xFFA855F7,
  'Bills & Utilities': 0xFF0EA5E9,
  'Health': 0xFFEF4444,
  'Education': 0xFF6366F1,
  'Betting': 0xFFEC4899,
  'Savings': 0xFF22C55E,
  'Cash Out': 0xFFF59E0B,
  'Charges': 0xFF94A3B8,
  'Transfer': 0xFF64748B,
  'Income': 0xFF10B981,
  'Salary': 0xFF059669,
  'Other': 0xFF7C8698,
};

Color categoryColor(String c) => Color(kCategoryColors[c] ?? 0xFF7C8698);

IconData categoryIcon(String c) {
  switch (c) {
    case 'Airtime & Data':
      return Icons.wifi;
    case 'Transport':
      return Icons.directions_car;
    case 'Food & Drink':
      return Icons.restaurant;
    case 'Shopping':
      return Icons.shopping_bag;
    case 'Bills & Utilities':
      return Icons.receipt_long;
    case 'Health':
      return Icons.favorite;
    case 'Education':
      return Icons.school;
    case 'Betting':
      return Icons.casino;
    case 'Savings':
      return Icons.savings;
    case 'Cash Out':
      return Icons.atm;
    case 'Charges':
      return Icons.percent;
    case 'Salary':
    case 'Income':
      return Icons.trending_up;
    default:
      return Icons.swap_horiz;
  }
}

// =============================================================================
// SMS PARSER  (runs in a background isolate via compute)
// =============================================================================

const List<String> _curTokenList = [
  'gh₵',
  'gh¢',
  'ghs',
  'ghc',
  '₵',
  'cedis',
  'cedi',
  '₦',
  'ngn',
  'naira',
  'kes',
  'kshs',
  'ksh',
  'ugx',
  'ushs',
  'ush',
  'tzs',
  'tshs',
  'tsh',
  'rwf',
  'zmw',
  'zar',
  'rand',
  'xof',
  'fcfa',
  'cfa',
  'xaf',
  'egp',
  'mad',
  'dhs',
  'usd',
  'us\$',
  '\$',
  'eur',
  '€',
  'gbp',
  '£',
  'cad',
  'aud',
  'inr',
  '₹',
  'rs.',
  'jpy',
  '¥',
  'cny',
  'rmb',
  'aed',
  'sar',
];

const Map<String, String> _curCodeMap = {
  'gh₵': 'GHS',
  'gh¢': 'GHS',
  'ghs': 'GHS',
  'ghc': 'GHS',
  '₵': 'GHS',
  'cedis': 'GHS',
  'cedi': 'GHS',
  '₦': 'NGN',
  'ngn': 'NGN',
  'naira': 'NGN',
  'kes': 'KES',
  'ksh': 'KES',
  'kshs': 'KES',
  'ugx': 'UGX',
  'ush': 'UGX',
  'ushs': 'UGX',
  'tzs': 'TZS',
  'tsh': 'TZS',
  'tshs': 'TZS',
  'rwf': 'RWF',
  'zmw': 'ZMW',
  'zar': 'ZAR',
  'rand': 'ZAR',
  'xof': 'XOF',
  'fcfa': 'XAF',
  'cfa': 'XOF',
  'xaf': 'XAF',
  'egp': 'EGP',
  'mad': 'MAD',
  'dhs': 'MAD',
  'usd': 'USD',
  'us\$': 'USD',
  '\$': 'USD',
  'eur': 'EUR',
  '€': 'EUR',
  'gbp': 'GBP',
  '£': 'GBP',
  'cad': 'CAD',
  'aud': 'AUD',
  'inr': 'INR',
  '₹': 'INR',
  'rs.': 'INR',
  'jpy': 'JPY',
  '¥': 'JPY',
  'cny': 'CNY',
  'rmb': 'CNY',
  'aed': 'AED',
  'sar': 'SAR',
};

class _Money {
  final int start;
  final int end;
  final String code;
  final double value;
  _Money(this.start, this.end, this.code, this.value);
}

RegExp _buildMoneyRegex() {
  final tokens = [..._curTokenList]
    ..sort((a, b) => b.length.compareTo(a.length));
  final alt = tokens.map(RegExp.escape).join('|');
  const numPat = r'\d[\d.,]*\d|\d';
  return RegExp(
    '(?:(?<![a-z0-9])($alt)\\s{0,2}($numPat))'
    '|(?:($numPat)\\s{0,2}($alt)(?![a-z0-9]))',
    caseSensitive: false,
  );
}

final RegExp _moneyRe = _buildMoneyRegex();

double? _normalizeAmount(String s) {
  s = s.trim();
  if (s.isEmpty) return null;
  s = s.replaceAll(RegExp(r'[.,]+$'), '');
  final hasDot = s.contains('.');
  final hasComma = s.contains(',');
  String out;
  if (hasDot && hasComma) {
    // whichever separator is last is the decimal separator
    out = s.lastIndexOf(',') > s.lastIndexOf('.')
        ? s.replaceAll('.', '').replaceAll(',', '.')
        : s.replaceAll(',', '');
  } else if (hasComma) {
    final m = RegExp(r',(\d{1,2})$').firstMatch(s);
    out = m != null ? s.replaceAll(',', '.') : s.replaceAll(',', '');
  } else {
    out = s;
  }
  final v = double.tryParse(out);
  if (v == null || v <= 0 || v > 5000000000) return null;
  return v;
}

List<_Money> _findMoney(String body) {
  final found = <_Money>[];
  for (final m in _moneyRe.allMatches(body)) {
    final tokenA = m.group(1);
    final numA = m.group(2);
    final numB = m.group(3);
    final tokenB = m.group(4);
    final token = (tokenA ?? tokenB ?? '').toLowerCase();
    final numStr = numA ?? numB ?? '';
    final code = _curCodeMap[token];
    final val = _normalizeAmount(numStr);
    if (code == null || val == null) continue;
    if (found.isNotEmpty && m.start < found.last.end) continue;
    found.add(_Money(m.start, m.end, code, val));
  }
  return found;
}

const List<String> _inflowWords = [
  'has been credited',
  'you have received',
  'payment received',
  'money received',
  'received from',
  'incoming transfer',
  'transfer received',
  'you received',
  'credit alert',
  'credited',
  'credit of',
  'credit:',
  'received',
  'deposited',
  'deposit of',
  'cash in',
  'cash-in',
  'refund',
  'reversal',
  'reversed',
  'salary',
];

const List<String> _outflowWords = [
  'has been debited',
  'you have transferred',
  'you have sent',
  'transferred to',
  'transfer to',
  'transfer of',
  'card was used',
  'debit alert',
  'payment of',
  'payment to',
  'payment for',
  'withdrawal',
  'transferred',
  'debited',
  'debit of',
  'debit:',
  'cash out',
  'cash-out',
  'withdrawn',
  'withdrew',
  'purchase',
  'used for',
  'sent to',
  'you sent',
  'paid to',
  'you paid',
  'payment',
  'spent',
  'sent',
  'paid',
  'pos ',
];

const List<String> _spamWords = [
  'do not share',
  'otp',
  'one time password',
  'verification code',
  'promo',
  'congratulations',
  'you have won',
  'apply now',
  'loan offer',
  'borrow up to',
  'qualify for a loan',
  'click here',
  'unsubscribe',
  'dear customer, enjoy',
  'failed',
  'unsuccessful',
  'was not successful',
  'declined',
  'insufficient',
];

class _Hit {
  final int index;
  final int length;
  const _Hit(this.index, this.length);
}

/// Earliest keyword wins; on a tie the longer phrase wins, so
/// "payment received" beats "payment".
_Hit? _bestHit(String body, List<String> words) {
  _Hit? best;
  for (final w in words) {
    final i = body.indexOf(w);
    if (i < 0) continue;
    if (best == null ||
        i < best.index ||
        (i == best.index && w.length > best.length)) {
      best = _Hit(i, w.length);
    }
  }
  return best;
}

Map<String, dynamic>? _matchProvider(String sender) {
  final s = sender.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  if (s.isEmpty) return null;
  for (final p in kProviders) {
    for (final t in p.tokens) {
      final tt = t.replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (tt.length >= 3 && s.contains(tt)) {
        return {'name': p.name, 'color': p.color, 'icon': p.icon};
      }
    }
  }
  // Unknown alphabetic sender IDs still count (banks abroad, new fintechs).
  final looksLikeShortcode =
      RegExp(r'[a-z]{3,}').hasMatch(s) &&
      !RegExp(r'^\+?\d{6,}$').hasMatch(sender.replaceAll(' ', ''));
  if (looksLikeShortcode) {
    final pretty = _prettifySender(sender);
    return {'name': pretty, 'color': colorFromName(pretty), 'icon': 'wallet'};
  }
  return null;
}

String _prettifySender(String s) {
  var t = s.replaceAll(RegExp(r'[_\-.]+'), ' ').trim();
  if (t.length > 22) t = t.substring(0, 22);
  if (t == t.toUpperCase() && t.length > 4) {
    t = t
        .split(' ')
        .map(
          (w) =>
              w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase(),
        )
        .join(' ');
  }
  return t;
}

final RegExp _stopTail = RegExp(
  r'\s+(on|at|for|from|ref|reference|current|new|your|available|txn|trans|id|fee|'
  r'charge|balance|bal|was|is|has|have|and|via|using|dated|successful|'
  r'successfully|acct|account|wallet)\b',
  caseSensitive: false,
);

String? _extractName(String original, bool inflow) {
  final re = inflow
      ? RegExp(r'\bfrom\s+([A-Za-z][A-Za-z0-9&.\x27\- ]{2,34})')
      : RegExp(r'\b(?:to|at|from)\s+([A-Za-z][A-Za-z0-9&.\x27\- ]{2,34})');
  var m = re.firstMatch(original);
  if (m == null && !inflow) {
    m = RegExp(r'\bfor\s+([A-Za-z][A-Za-z0-9&.\x27\- ]{2,34})')
        .firstMatch(original);
  }
  if (m == null) return null;
  var name = m.group(1)!;
  final cut = _stopTail.firstMatch(name);
  if (cut != null) name = name.substring(0, cut.start);
  name = name.replaceAll(RegExp(r'[.,;:]+$'), '').trim();
  final parts = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (parts.isEmpty) return null;
  if (parts.length > 4) name = parts.take(4).join(' ');
  if (name.length < 3) return null;
  if (RegExp(r'^\d+$').hasMatch(name)) return null;
  if (name == name.toUpperCase() && name.length > 4) {
    name = name
        .split(' ')
        .map(
          (w) => w.length <= 3
              ? w
              : w[0].toUpperCase() + w.substring(1).toLowerCase(),
        )
        .join(' ');
  }
  return name;
}

String _classify(String body, bool inflow, String? who) {
  final hay = '$body ${who ?? ''}'.toLowerCase();
  for (final entry in kCategoryRules.entries) {
    for (final kw in entry.value) {
      if (hay.contains(kw)) {
        if (inflow && (entry.key == 'Cash Out' || entry.key == 'Charges')) {
          continue;
        }
        return entry.key;
      }
    }
  }
  if (inflow) {
    if (hay.contains('salary') || hay.contains('payroll')) return 'Salary';
    return 'Income';
  }
  return 'Transfer';
}

String _repairStoredCategory(
  String stored,
  String raw,
  bool inflow,
  String? who,
) {
  if (stored != 'Betting') return stored;
  final isActualBetting = RegExp(
    r'\b(betway|betting|sportybet|sporty|msport|1xbet|lotto|premier bet|stake)\b',
    caseSensitive: false,
  ).hasMatch(raw);
  return isActualBetting ? stored : _classify(raw, inflow, who);
}

/// Top-level so it can run inside an isolate. Takes and returns JSON strings.
String parseSmsPayload(String payload) {
  final data = jsonDecode(payload) as Map<String, dynamic>;
  final list = (data['messages'] as List).cast<Map<String, dynamic>>();

  list.sort((a, b) => (b['d'] as int).compareTo(a['d'] as int));

  final wallets = <String, Map<String, dynamic>>{};
  final txns = <Map<String, dynamic>>[];
  final seen = <String, List<int>>{};

  final balKw = RegExp(
    r'\b(bal(?:ance)?|avail(?:able)?|a/c bal|acc bal|current bal|new bal|wallet bal)',
    caseSensitive: false,
  );
  final feeKw = RegExp(
    r'(fee|charge|e-?levy|levy|tax|commission)',
    caseSensitive: false,
  );

  for (final m in list) {
    final sender = (m['a'] as String?) ?? '';
    final original = (m['b'] as String?) ?? '';
    if (original.length < 12) continue;
    final body = original.toLowerCase();
    final ms = m['d'] as int;

    final moneys = _findMoney(body);
    if (moneys.isEmpty) continue;

    final inHit = _bestHit(body, _inflowWords);
    final outHit = _bestHit(body, _outflowWords);
    bool? inflow;
    if (inHit != null && outHit != null) {
      inflow = inHit.index != outHit.index
          ? inHit.index < outHit.index
          : inHit.length >= outHit.length;
    } else if (inHit != null) {
      inflow = true;
    } else if (outHit != null) {
      inflow = false;
    }

    // balance
    _Money? balance;
    for (final k in balKw.allMatches(body)) {
      for (final mm in moneys) {
        if (mm.start >= k.end && mm.start - k.end <= 32) {
          balance = mm;
          break;
        }
      }
      if (balance != null) break;
    }

    final bal = balance;

    final isSpam = _spamWords.any(body.contains);
    if (isSpam && bal == null) continue;
    if (inflow == null && bal == null) continue;

    final prov = _matchProvider(sender);
    if (prov == null) continue;
    final wName = prov['name'] as String;

    // fees
    double fee = 0;
    for (final mm in moneys) {
      if (bal != null && mm.start == bal.start) continue;
      final from = math.max(0, mm.start - 28);
      final ctx = body.substring(from, mm.start);
      if (feeKw.hasMatch(ctx)) fee += mm.value;
    }

    // transaction amount = first money that is not the balance and not a fee
    _Money? amount;
    for (final mm in moneys) {
      if (bal != null && mm.start == bal.start) continue;
      final from = math.max(0, mm.start - 28);
      if (feeKw.hasMatch(body.substring(from, mm.start))) continue;
      amount = mm;
      break;
    }
    final amt =
        amount ??
        moneys.firstWhere(
          (x) => bal == null || x.start != bal.start,
          orElse: () => moneys.first,
        );

    if (amount == null && bal != null) continue;
    inflow ??= false;

    final w = wallets.putIfAbsent(
      wName,
      () => {
        'name': wName,
        'color': prov['color'],
        'icon': prov['icon'],
        'balance': null,
        'currency': amt.code,
        'balanceAt': null,
      },
    );

    if (bal != null && w['balance'] == null) {
      w['balance'] = bal.value;
      w['currency'] = bal.code;
      w['balanceAt'] = ms;
    }

    if (isSpam) continue;

    final who = _extractName(original, inflow);
    final category = _classify(body, inflow, who);

    final fingerprint = ledger.ledgerEngine.fingerprint(original);
    final seenKey = '${amt.value}|${amt.code}|$inflow|$fingerprint';
    final duplicate = (seen[seenKey] ?? const <int>[]).any(
      (date) => (ms - date).abs() <= 120000,
    );
    if (duplicate) continue;
    seen.putIfAbsent(seenKey, () => []).add(ms);

    txns.add({
      'w': wName,
      'n': who,
      'a': amt.value,
      'c': amt.code,
      'd': ms,
      'i': inflow,
      'g': category,
      'f': fee,
      'b': bal?.value,
      'r': original.length > 240 ? original.substring(0, 240) : original,
    });
  }

  // Drop wallets with nothing to show — no balance and no history.
  final used = txns.map((t) => t['w'] as String).toSet();
  wallets.removeWhere((k, v) => v['balance'] == null && !used.contains(k));

  return jsonEncode({'wallets': wallets, 'txns': txns});
}

// =============================================================================
// STORE
// =============================================================================

enum SyncState { idle, running, denied, error }

class FinanceStore extends ChangeNotifier {
  final SharedPreferences p;
  FinanceStore(this.p);

  final SmsQuery _query = SmsQuery();

  Map<String, Wallet> wallets = {};
  List<Txn> txns = [];
  List<BudgetPlan> budgets = [];
  DateTime? lastSync;
  SyncState state = SyncState.idle;
  String? message;
  DateTime? _lastSyncAttempt;

  bool get hasPendingSms {
    final raw = p.getString('pending_sms');
    if (raw == null) return false;
    try {
      return (jsonDecode(raw) as List).isNotEmpty;
    } catch (_) {
      return true;
    }
  }

  bool get needsBackgroundSync {
    if (hasPendingSms) return true;
    final last = lastSync;
    return last == null ||
        DateTime.now().difference(last) > const Duration(minutes: 15);
  }

  List<String> get currencies {
    final s = <String>{};
    for (final w in wallets.values) {
      if (w.balance != null) s.add(w.currency);
    }
    for (final t in txns) {
      s.add(t.currency);
    }
    final out = s.toList()..sort();
    return out;
  }

  void loadCache() {
    final raw = p.getString('cache_v2');
    final ts = p.getInt('lastSync');
    if (ts != null) lastSync = DateTime.fromMillisecondsSinceEpoch(ts);
    if (raw != null) {
      try {
        _apply(raw, persist: false);
      } catch (_) {
        // corrupt cache is not worth crashing over
      }
    }
    final budgetRaw = p.getString('budgets_v1');
    if (budgetRaw != null) {
      try {
        budgets = (jsonDecode(budgetRaw) as List<dynamic>)
            .map(
              (item) =>
                  BudgetPlan.fromJson((item as Map).cast<String, dynamic>()),
            )
            .toList();
      } catch (_) {
        budgets = [];
      }
    }
  }

  void saveBudgets() {
    p.setString(
      'budgets_v1',
      jsonEncode(budgets.map((budget) => budget.toJson()).toList()),
    );
    notifyListeners();
  }

  void addBudget(BudgetPlan budget) {
    budgets.insert(0, budget);
    saveBudgets();
  }

  void updateBudget(BudgetPlan budget) {
    final index = budgets.indexWhere((item) => item.id == budget.id);
    if (index < 0) {
      budgets.insert(0, budget);
    } else {
      budgets[index] = budget;
    }
    saveBudgets();
  }

  void deleteBudget(BudgetPlan budget) {
    budgets.removeWhere((item) => item.id == budget.id);
    saveBudgets();
  }

  Future<void> sync({int depth = 2000, bool force = false}) async {
    if (state == SyncState.running) return;
    final now = DateTime.now();
    if (!force &&
        _lastSyncAttempt != null &&
        now.difference(_lastSyncAttempt!) < const Duration(seconds: 10)) {
      return;
    }
    _lastSyncAttempt = now;
    state = SyncState.running;
    message = null;
    notifyListeners();

    try {
      final status = await Permission.sms.request();
      if (!status.isGranted) {
        state = SyncState.denied;
        message = status.isPermanentlyDenied
            ? 'SMS access is blocked. Turn it on in app settings to read your alerts.'
            : 'zApp needs SMS access to read your bank and mobile money alerts.';
        notifyListeners();
        return;
      }

      final msgs = await _query.querySms(
        kinds: const [SmsQueryKind.inbox],
        count: depth,
      );

      final pendingRaw = p.getString('pending_sms');
      final pending = pendingRaw == null
          ? <Map<String, dynamic>>[]
          : ((jsonDecode(pendingRaw) as List<dynamic>)
                .map((item) => (item as Map).cast<String, dynamic>())
                .toList());
      final allMessages = [
        ...pending,
        ...msgs.map(
          (m) => {
            'a': m.address ?? '',
            'b': m.body ?? '',
            'd': (m.date ?? DateTime.now()).millisecondsSinceEpoch,
          },
        ),
      ];

      final payload = jsonEncode({'messages': allMessages});

      final result = await compute(ledger.parseSmsPayload, payload);
      _apply(result, persist: true);
      p.remove('pending_sms');
      lastSync = DateTime.now();
      p.setInt('lastSync', lastSync!.millisecondsSinceEpoch);
      await _refreshHomeScreenWidget();
      state = SyncState.idle;
      message = wallets.isEmpty
          ? 'Scanned ${msgs.length} messages. No money alerts recognised yet.'
          : null;
    } catch (e) {
      state = SyncState.error;
      message = 'Could not read messages: $e';
    }
    notifyListeners();
  }

  void _apply(String json, {required bool persist}) {
    final data = jsonDecode(json) as Map<String, dynamic>;
    final wj = (data['wallets'] as Map).cast<String, dynamic>();
    final tj = (data['txns'] as List).cast<dynamic>();

    final newWallets = <String, Wallet>{};
    wj.forEach((name, v) {
      final map = (v as Map).cast<String, dynamic>();
      newWallets[name] = Wallet(
        name: name,
        color: Color(map['color'] as int),
        icon: iconFor(map['icon'] as String),
        balance: (map['balance'] as num?)?.toDouble(),
        currency: (map['currency'] as String?) ?? 'GHS',
        balanceAt: map['balanceAt'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(map['balanceAt'] as int),
      );
    });

    final parsedJson = tj
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final mergedJson = ledger.ledgerEngine.merge(
      txns.map((txn) => txn.toJson()),
      parsedJson,
    );
    final newTxns = mergedJson.map(Txn.fromJson).toList();

    for (final t in newTxns) {
      final wallet = newWallets.putIfAbsent(
        t.wallet,
        () => Wallet(
          name: t.wallet,
          color: Color(colorFromName(t.wallet)),
          icon: Icons.account_balance_wallet,
          currency: t.currency,
        ),
      );
      wallet.txns.add(t);
    }

    wallets = newWallets;
    txns = newTxns;
    if (persist) {
      p.setString(
        'cache_v2',
        jsonEncode({
          'wallets': {
            for (final entry in newWallets.entries)
              entry.key: {
                'name': entry.value.name,
                'color': entry.value.color.value,
                'icon': 'wallet',
                'balance': entry.value.balance,
                'currency': entry.value.currency,
                'balanceAt': entry.value.balanceAt?.millisecondsSinceEpoch,
              },
          },
          'txns': newTxns.map((txn) => txn.toJson()).toList(),
        }),
      );
    }
    notifyListeners();
  }

  void clear() {
    wallets = {};
    txns = [];
    lastSync = null;
    budgets = [];
    p.remove('cache_v2');
    p.remove('lastSync');
    p.remove('budgets_v1');
    p.remove('pending_sms');
    _refreshHomeScreenWidget();
    notifyListeners();
  }
}

// =============================================================================
// ANALYTICS
// =============================================================================

class DayPoint {
  final DateTime day;
  final double inflow;
  final double outflow;
  DayPoint(this.day, this.inflow, this.outflow);
}

class Insights {
  final List<Txn> txns;
  final String currency;
  Insights(List<Txn> all, this.currency, DateTime month)
    : txns = all
          .where(
            (t) =>
                t.currency == currency &&
                t.date.year == month.year &&
                t.date.month == month.month,
          )
          .toList();

  double get inflow =>
      txns.where((t) => t.inflow).fold(0.0, (s, t) => s + t.amount);
  double get outflow =>
      txns.where((t) => !t.inflow).fold(0.0, (s, t) => s + t.amount);
  double get net => inflow - outflow;
  double get fees => txns.fold(0.0, (s, t) => s + t.fee);

  Map<String, double> get byCategory {
    final m = <String, double>{};
    for (final t in txns.where((t) => !t.inflow)) {
      m[t.category] = (m[t.category] ?? 0) + t.amount;
    }
    final sorted = m.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return {for (final e in sorted) e.key: e.value};
  }

  Map<String, double> get byPayee {
    final m = <String, double>{};
    for (final t in txns.where((t) => !t.inflow)) {
      final k = t.who;
      if (k == null || k.isEmpty) continue;
      m[k] = (m[k] ?? 0) + t.amount;
    }
    final sorted = m.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return {for (final e in sorted.take(6)) e.key: e.value};
  }

  List<DayPoint> get daily {
    final days = DateUtils.getDaysInMonth(
      txns.isEmpty ? DateTime.now().year : txns.first.date.year,
      txns.isEmpty ? DateTime.now().month : txns.first.date.month,
    );
    final base = txns.isEmpty ? DateTime.now() : txns.first.date;
    final out = List.generate(
      days,
      (i) => DayPoint(DateTime(base.year, base.month, i + 1), 0, 0),
    );
    final ins = List<double>.filled(days, 0);
    final outs = List<double>.filled(days, 0);
    for (final t in txns) {
      final i = t.date.day - 1;
      if (i < 0 || i >= days) continue;
      if (t.inflow) {
        ins[i] += t.amount;
      } else {
        outs[i] += t.amount;
      }
    }
    return List.generate(days, (i) => DayPoint(out[i].day, ins[i], outs[i]));
  }

  double get avgDailySpend {
    final now = DateTime.now();
    final d = daily;
    final divisor =
        (d.isNotEmpty &&
            d.first.day.year == now.year &&
            d.first.day.month == now.month)
        ? now.day
        : d.length;
    if (divisor == 0) return 0;
    return outflow / divisor;
  }

  int get observedDays {
    if (txns.isEmpty) return 0;
    final now = DateTime.now();
    final first = txns.first.date;
    return first.year == now.year && first.month == now.month
        ? now.day
        : daily.length;
  }

  List<double> get observedDailySpend =>
      daily.take(observedDays).map((day) => day.outflow).toList();

  double get medianDailySpend {
    final values = [...observedDailySpend]..sort();
    if (values.isEmpty) return 0;
    final middle = values.length ~/ 2;
    return values.length.isOdd
        ? values[middle]
        : (values[middle - 1] + values[middle]) / 2;
  }

  int get activeSpendingDays =>
      observedDailySpend.where((value) => value > 0).length;

  double get spendingFrequency =>
      observedDays == 0 ? 0 : activeSpendingDays / observedDays;

  double get spendingVolatility {
    final values = observedDailySpend;
    if (values.length < 2 || medianDailySpend == 0) return 0;
    final mean = values.fold(0.0, (sum, value) => sum + value) / values.length;
    final variance =
        values.fold(0.0, (sum, value) => sum + math.pow(value - mean, 2)) /
        values.length;
    return math.sqrt(variance) / medianDailySpend;
  }

  double get halfMonthTrend {
    final values = observedDailySpend;
    if (values.length < 4) return 0;
    final midpoint = values.length ~/ 2;
    final firstHalf =
        values.take(midpoint).fold(0.0, (sum, value) => sum + value) / midpoint;
    final secondHalf =
        values.skip(midpoint).fold(0.0, (sum, value) => sum + value) /
        (values.length - midpoint);
    if (firstHalf == 0) return secondHalf == 0 ? 0 : 1;
    return (secondHalf - firstHalf) / firstHalf;
  }

  String get consumptionPattern {
    if (observedDays < 4) return 'Still learning your rhythm';
    if (spendingVolatility < 0.75 && spendingFrequency > 0.35) {
      return 'Steady and frequent';
    }
    if (spendingVolatility >= 1.5 || spendingFrequency < 0.2) {
      return 'Lumpy and occasional';
    }
    return 'Mixed rhythm';
  }

  double get cautiousSaveSuggestion {
    final margin = net;
    if (margin <= 0) return 0;
    // A deliberately modest heuristic: save a quarter of positive margin,
    // capped at three typical spending days so the goal stays usable.
    return math.min(margin * 0.25, medianDailySpend * 3);
  }

  Txn? get biggestExpense {
    final outs = txns.where((t) => !t.inflow).toList();
    if (outs.isEmpty) return null;
    outs.sort((a, b) => b.amount.compareTo(a.amount));
    return outs.first;
  }
}

List<double> lastNDaysSpend(List<Txn> all, String currency, int n) {
  final today = DateTime.now();
  final out = List<double>.filled(n, 0);
  for (final t in all) {
    if (t.currency != currency || t.inflow) continue;
    final diff = DateTime(
      today.year,
      today.month,
      today.day,
    ).difference(DateTime(t.date.year, t.date.month, t.date.day)).inDays;
    if (diff >= 0 && diff < n) out[n - 1 - diff] += t.amount;
  }
  return out;
}

// =============================================================================
// SHELL
// =============================================================================

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tab = 0;
  bool _navVisible = true;
  late final PageController _pageController;
  late final List<Widget> _pages = [
    _StorePage(builder: (_) => InsightsTab()),
    _StorePage(builder: (_) => HomeTab()),
    _StorePage(builder: (_) => CreateTab()),
    _StorePage(builder: (_) => BudgetsTab()),
    _StorePage(watchSettings: true, builder: (_) => SettingsTab()),
  ];

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 1);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncIfNeeded();
    });
  }

  void _syncIfNeeded() {
    if (!mounted) return;
    final scope = AppScope.of(context);
    if (scope.store.needsBackgroundSync) {
      scope.store.sync(depth: scope.settings.scanDepth);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _syncIfNeeded();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);

    return AnimatedBuilder(
      animation: scope.settings,
      builder: (context, _) {
        final s = sk(context);
        return Scaffold(
          body: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollUpdateNotification &&
                  notification.dragDetails != null &&
                  notification.scrollDelta != null &&
                  notification.scrollDelta! > 0 &&
                  _navVisible) {
                setState(() => _navVisible = false);
              } else if (notification is ScrollEndNotification &&
                  !_navVisible) {
                setState(() => _navVisible = true);
              }
              return false;
            },
            child: PageView(
              controller: _pageController,
              physics: const PageScrollPhysics(),
              onPageChanged: (index) {
                final tab = index - 1;
                if (_tab != tab) setState(() => _tab = tab);
              },
              children: _pages,
            ),
          ),
          bottomNavigationBar: AnimatedSlide(
            offset: _navVisible ? Offset.zero : const Offset(0, 1),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: _navVisible ? 1 : 0,
              duration: const Duration(milliseconds: 160),
              child: IgnorePointer(
                ignoring: !_navVisible,
                child: Container(
                  decoration: BoxDecoration(
                    color: s.card,
                    border: Border(top: BorderSide(color: s.line)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: SizedBox(
                      height: 62,
                      child: Row(
                        children: [
                          _navItem(0, Icons.home_outlined, 'Home'),
                          _navItem(1, Icons.add_box_outlined, 'Create'),
                          _navItem(2, Icons.list_alt_outlined, 'Plans'),
                          _navItem(3, Icons.settings_outlined, 'Settings'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _navItem(int i, IconData icon, String label) {
    final s = sk(context);
    final on = _tab == i;
    return Expanded(
      child: InkWell(
        onTap: () {
          if (_tab == i) return;
          HapticFeedback.selectionClick();
          setState(() => _tab = i);
          _pageController.animateToPage(
            i + 1,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          );
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.symmetric(
                horizontal: on ? 18 : 14,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: on
                    ? s.accent.withValues(alpha: 0.14)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
              ),
              child: AnimatedScale(
                scale: on ? 1 : 0.92,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutBack,
                child: Icon(icon, size: 22, color: on ? s.accent : s.muted),
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              height: on ? 17 : 14,
              alignment: Alignment.bottomCenter,
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                style: TextStyle(
                  fontSize: on ? 10.5 : 10,
                  fontWeight: on ? FontWeight.w800 : FontWeight.w500,
                  color: on ? s.accent : s.muted,
                ),
                child: Text(label),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// CREATE TAB
// =============================================================================

class CreateTab extends StatelessWidget {
  const CreateTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = sk(context);
    final scope = AppScope.of(context);
    return Scaffold(
      backgroundColor: s.bg,
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          18,
          MediaQuery.of(context).padding.top + 18,
          18,
          30,
        ),
        children: [
          Text(
            'Create',
            style: TextStyle(
              color: s.ink,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Turn an intention into something you can track.',
            style: TextStyle(color: s.muted, fontSize: 13),
          ),
          const SizedBox(height: 20),
          _createAction(
            context,
            Icons.playlist_add_rounded,
            'New spending plan',
            'Set a purpose, then add the things you expect to buy.',
            () => _newPlan(context),
          ),
          const SizedBox(height: 12),
          _createAction(
            context,
            Icons.receipt_long_outlined,
            'Browse activity',
            'Search your complete transaction ledger by person, sender, date, or amount.',
            () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => TransactionsScreen(
                  title: 'All activity',
                  txns: scope.store.txns,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _createAction(
    BuildContext context,
    IconData icon,
    String title,
    String detail,
    VoidCallback onTap,
  ) {
    final s = sk(context);
    return Material(
      color: s.card,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(icon, color: s.accent, size: 28),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: s.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      detail,
                      style: TextStyle(
                        color: s.muted,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: s.muted),
            ],
          ),
        ),
      ),
    );
  }

  void _newPlan(BuildContext context) {
    final name = TextEditingController();
    final s = sk(context);
    final scope = AppScope.of(context);
    final currency =
        scope.settings.mainCurrency ??
        (scope.store.currencies.isNotEmpty
            ? scope.store.currencies.first
            : 'GHS');
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: s.card,
        title: Text('New spending plan', style: TextStyle(color: s.ink)),
        content: TextField(
          controller: name,
          autofocus: true,
          style: TextStyle(color: s.ink),
          decoration: _budgetInput('Plan name', Icons.edit_outlined, s),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('Cancel', style: TextStyle(color: s.muted)),
          ),
          FilledButton(
            onPressed: () {
              final value = name.text.trim();
              if (value.isEmpty) return;
              final budget = BudgetPlan(
                id: '${DateTime.now().microsecondsSinceEpoch}',
                name: value,
                currency: currency,
                createdAt: DateTime.now(),
              );
              scope.store.addBudget(budget);
              Navigator.pop(dialogContext);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => BudgetDetailScreen(budget: budget),
                ),
              );
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// BUDGET PLANS TAB
// =============================================================================

class BudgetsTab extends StatelessWidget {
  const BudgetsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = sk(context);
    final scope = AppScope.of(context);
    final store = scope.store;
    final settings = scope.settings;
    final active = store.budgets.where((budget) => !budget.archived).toList();
    final archived = store.budgets.where((budget) => budget.archived).toList();

    return Scaffold(
      backgroundColor: s.bg,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _createBudget(context),
        backgroundColor: s.accent,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'New plan',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          18,
          MediaQuery.of(context).padding.top + 18,
          18,
          100,
        ),
        children: [
          Text(
            'Plans',
            style: TextStyle(
              color: s.ink,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Decide what your money is for before you spend it.',
            style: TextStyle(color: s.muted, fontSize: 13),
          ),
          const SizedBox(height: 18),
          _monthlyTargetCard(context, settings, store),
          const SizedBox(height: 18),
          if (active.isEmpty)
            _plansEmpty(context)
          else ...[
            _plansSummary(s, active),
            const SizedBox(height: 18),
            ...active.map((budget) => _BudgetCard(budget: budget)),
          ],
          if (archived.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              'Finished plans',
              style: TextStyle(
                color: s.ink,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            ...archived.map((budget) => _BudgetCard(budget: budget)),
          ],
        ],
      ),
    );
  }

  Widget _monthlyTargetCard(
    BuildContext context,
    Settings settings,
    FinanceStore store,
  ) {
    final s = sk(context);
    final currency =
        settings.mainCurrency ??
        (store.currencies.isNotEmpty ? store.currencies.first : 'GHS');
    final spent = store.txns
        .where(
          (txn) =>
              !txn.inflow &&
              txn.currency == currency &&
              txn.date.year == DateTime.now().year &&
              txn.date.month == DateTime.now().month,
        )
        .fold(0.0, (sum, txn) => sum + txn.amount);
    final target = settings.monthlyTarget;
    final ratio = target == null || target == 0
        ? 0.0
        : (spent / target).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: s.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Monthly spending target',
                      style: TextStyle(
                        color: s.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      target == null
                          ? 'Choose a limit that fits your real life.'
                          : '${moneyShort(spent, currency)} of ${moneyShort(target, currency)} used',
                      style: TextStyle(color: s.muted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Set monthly target',
                onPressed: () =>
                    _editMonthlyTarget(context, settings, currency),
                icon: Icon(Icons.tune_rounded, color: s.accent),
              ),
            ],
          ),
          if (target != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 8,
                backgroundColor: s.cardAlt,
                valueColor: AlwaysStoppedAnimation(
                  spent > target ? s.down : s.accent,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              spent > target
                  ? 'You are above this month\'s target. Review upcoming plans before adding more.'
                  : '${moneyShort(target - spent, currency)} remains for this month.',
              style: TextStyle(
                color: spent > target ? s.down : s.muted,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _editMonthlyTarget(
    BuildContext context,
    Settings settings,
    String currency,
  ) {
    final income = TextEditingController(
      text: settings.monthlyIncome?.toStringAsFixed(0) ?? '',
    );
    final target = TextEditingController(
      text: settings.monthlyTarget?.toStringAsFixed(0) ?? '',
    );
    final s = sk(context);
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: s.card,
        title: Text(
          'Set your monthly guide',
          style: TextStyle(color: s.ink, fontSize: 17),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Your income helps zApp flag targets that may be too ambitious.',
              style: TextStyle(color: s.muted, fontSize: 12.5, height: 1.4),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: income,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: TextStyle(color: s.ink),
              decoration: _budgetInput(
                'Monthly income ($currency)',
                Icons.payments_outlined,
                s,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: target,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: TextStyle(color: s.ink),
              decoration: _budgetInput(
                'Monthly spending target',
                Icons.track_changes_outlined,
                s,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('Cancel', style: TextStyle(color: s.muted)),
          ),
          FilledButton(
            onPressed: () {
              final incomeValue = double.tryParse(
                income.text.replaceAll(',', '').trim(),
              );
              final targetValue = double.tryParse(
                target.text.replaceAll(',', '').trim(),
              );
              if (target.text.trim().isEmpty) {
                settings.setMonthlyIncome(incomeValue);
                settings.setMonthlyTarget(null);
                Navigator.pop(dialogContext);
                return;
              }
              if (targetValue == null || targetValue <= 0) return;
              if (incomeValue != null &&
                  incomeValue > 0 &&
                  targetValue > incomeValue) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'That target is above your monthly earnings and may not work. Try a smaller guide.',
                    ),
                  ),
                );
                return;
              }
              settings.setMonthlyIncome(incomeValue);
              settings.setMonthlyTarget(targetValue);
              Navigator.pop(dialogContext);
            },
            child: const Text('Save guide'),
          ),
        ],
      ),
    );
  }

  Widget _plansEmpty(BuildContext context) {
    final s = sk(context);
    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: s.line),
      ),
      child: Column(
        children: [
          Icon(Icons.shopping_basket_rounded, color: s.accent, size: 32),
          const SizedBox(height: 12),
          Text(
            'Make your next spend intentional',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: s.ink,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Create a shopping plan, add rough prices, then update the actuals when your SMS arrives.',
            textAlign: TextAlign.center,
            style: TextStyle(color: s.muted, fontSize: 12.5, height: 1.45),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: () => _createBudget(context),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Create a plan'),
          ),
        ],
      ),
    );
  }

  Widget _plansSummary(Sk s, List<BudgetPlan> plans) {
    final estimated = plans.fold(0.0, (sum, plan) => sum + plan.estimated);
    final actual = plans.fold(0.0, (sum, plan) => sum + plan.actual);
    final currency = plans.first.currency;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: s.accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: s.accent.withValues(alpha: 0.18)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _planStat(s, 'Planned', moneyShort(estimated, currency)),
          ),
          Container(
            width: 1,
            height: 34,
            color: s.accent.withValues(alpha: 0.18),
          ),
          Expanded(
            child: _planStat(s, 'Spent so far', moneyShort(actual, currency)),
          ),
          Container(
            width: 1,
            height: 34,
            color: s.accent.withValues(alpha: 0.18),
          ),
          Expanded(child: _planStat(s, 'Plans', '${plans.length}')),
        ],
      ),
    );
  }

  Widget _planStat(Sk s, String label, String value) => Column(
    children: [
      Text(label, style: TextStyle(color: s.muted, fontSize: 10.5)),
      const SizedBox(height: 4),
      FittedBox(
        child: Text(
          value,
          style: TextStyle(
            color: s.ink,
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    ],
  );

  void _createBudget(BuildContext context) {
    final s = sk(context);
    final name = TextEditingController();
    final scope = AppScope.of(context);
    final currency =
        scope.settings.mainCurrency ??
        (scope.store.currencies.isNotEmpty
            ? scope.store.currencies.first
            : 'GHS');
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: s.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.of(sheetContext).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: s.line,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'New shopping plan',
              style: TextStyle(
                color: s.ink,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              'Keep it specific: groceries, outfit, weekend, or a quick errand.',
              style: TextStyle(color: s.muted, fontSize: 12.5),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: name,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(color: s.ink),
              decoration: _budgetInput('Plan name', Icons.edit_rounded, s),
              onSubmitted: (_) =>
                  _saveNewBudget(sheetContext, name.text, currency),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () =>
                    _saveNewBudget(sheetContext, name.text, currency),
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('Start adding items'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _saveNewBudget(BuildContext context, String rawName, String currency) {
    final name = rawName.trim();
    if (name.isEmpty) return;
    final budget = BudgetPlan(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      currency: currency,
      createdAt: DateTime.now(),
    );
    AppScope.of(context).store.addBudget(budget);
    Navigator.pop(context);
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => BudgetDetailScreen(budget: budget)),
    );
  }
}

class _BudgetCard extends StatelessWidget {
  final BudgetPlan budget;
  const _BudgetCard({required this.budget});

  @override
  Widget build(BuildContext context) {
    final s = sk(context);
    final ratio = budget.estimated == 0
        ? 0.0
        : (budget.actual / budget.estimated).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: s.card,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => BudgetDetailScreen(budget: budget),
            ),
          ),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: s.card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: s.line),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.035),
                  blurRadius: 16,
                  offset: const Offset(0, 7),
                ),
              ],
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: s.accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(
                        budget.archived
                            ? Icons.check_rounded
                            : Icons.shopping_basket_rounded,
                        color: s.accent,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            budget.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: s.ink,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${budget.completedItems}/${budget.items.length} items checked',
                            style: TextStyle(color: s.muted, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          moneyShort(budget.actual, budget.currency),
                          style: TextStyle(
                            color:
                                budget.actual > budget.estimated &&
                                    budget.estimated > 0
                                ? s.down
                                : s.ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'of ${moneyShort(budget.estimated, budget.currency)}',
                          style: TextStyle(color: s.muted, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ],
                ),
                if (budget.estimated > 0) ...[
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 7,
                      backgroundColor: s.cardAlt,
                      valueColor: AlwaysStoppedAnimation(
                        budget.actual > budget.estimated ? s.down : s.accent,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class BudgetDetailScreen extends StatelessWidget {
  final BudgetPlan budget;
  const BudgetDetailScreen({super.key, required this.budget});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).store;
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final s = sk(context);
    final store = AppScope.of(context).store;
    final remaining = budget.remaining;
    return Scaffold(
      backgroundColor: s.bg,
      appBar: AppBar(
        title: Text(
          budget.name,
          style: TextStyle(
            color: s.ink,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          PopupMenuButton<String>(
            icon: Icon(Icons.more_horiz_rounded, color: s.ink),
            onSelected: (value) {
              if (value == 'archive') {
                budget.archived = !budget.archived;
                store.updateBudget(budget);
                Navigator.pop(context);
              } else if (value == 'delete') {
                store.deleteBudget(budget);
                Navigator.pop(context);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'archive',
                child: Text(budget.archived ? 'Reopen plan' : 'Finish plan'),
              ),
              const PopupMenuItem(value: 'delete', child: Text('Delete plan')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addItem(context),
        backgroundColor: s.accent,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'Add item',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 100),
        children: [
          _detailSummary(s, remaining),
          const SizedBox(height: 18),
          if (budget.items.isEmpty)
            _detailEmpty(s)
          else ...[
            Text(
              'Shopping list',
              style: TextStyle(
                color: s.ink,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            ...budget.items.map(
              (item) => _BudgetItemTile(budget: budget, item: item),
            ),
          ],
          const SizedBox(height: 18),
          Text(
            'How it works',
            style: TextStyle(
              color: s.ink,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Add a rough price now. When zApp finds the payment alert, tap the item and replace the estimate with what you actually paid.',
            style: TextStyle(color: s.muted, fontSize: 12.5, height: 1.45),
          ),
        ],
      ),
    );
  }

  Widget _detailSummary(Sk s, double remaining) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [
          s.accent,
          HSLColor.fromColor(s.accent).withLightness(0.45).toColor(),
        ],
      ),
      borderRadius: BorderRadius.circular(24),
      boxShadow: [
        BoxShadow(
          color: s.accent.withValues(alpha: 0.24),
          blurRadius: 22,
          offset: const Offset(0, 10),
        ),
      ],
    ),
    child: Row(
      children: [
        Expanded(
          child: _whiteStat(
            'Estimated',
            moneyShort(budget.estimated, budget.currency),
          ),
        ),
        Expanded(
          child: _whiteStat(
            'Actual',
            moneyShort(budget.actual, budget.currency),
          ),
        ),
        Expanded(
          child: _whiteStat(
            remaining >= 0 ? 'Left' : 'Over',
            moneyShort(remaining.abs(), budget.currency),
          ),
        ),
      ],
    ),
  );

  Widget _whiteStat(String label, String value) => Column(
    children: [
      Text(
        label,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.75),
          fontSize: 10.5,
        ),
      ),
      const SizedBox(height: 4),
      FittedBox(
        child: Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    ],
  );

  Widget _detailEmpty(Sk s) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: s.card,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: s.line),
    ),
    child: Column(
      children: [
        Icon(Icons.playlist_add_rounded, color: s.accent, size: 30),
        const SizedBox(height: 10),
        Text(
          'Start with one item',
          style: TextStyle(color: s.ink, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Add what you expect to buy and a rough price.',
          textAlign: TextAlign.center,
          style: TextStyle(color: s.muted, fontSize: 12.5),
        ),
      ],
    ),
  );

  void _addItem(BuildContext context) {
    final s = sk(context);
    final name = TextEditingController();
    final amount = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: s.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.of(sheetContext).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: s.line,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Add to ${budget.name}',
              style: TextStyle(
                color: s.ink,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: name,
                    autofocus: true,
                    textCapitalization: TextCapitalization.sentences,
                    style: TextStyle(color: s.ink),
                    decoration: _budgetInput(
                      'What are you buying?',
                      Icons.shopping_bag_outlined,
                      s,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 112,
                  child: TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: TextStyle(color: s.ink),
                    decoration: _budgetInput('Estimate', null, s),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  final value = double.tryParse(
                    amount.text.replaceAll(',', '').trim(),
                  );
                  if (name.text.trim().isEmpty || value == null || value < 0) {
                    return;
                  }
                  budget.items.add(
                    BudgetItem(
                      id: '${DateTime.now().microsecondsSinceEpoch}',
                      name: name.text.trim(),
                      estimate: value,
                    ),
                  );
                  AppScope.of(context).store.updateBudget(budget);
                  Navigator.pop(sheetContext);
                },
                icon: const Icon(Icons.check_rounded),
                label: const Text('Add item'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BudgetItemTile extends StatelessWidget {
  final BudgetPlan budget;
  final BudgetItem item;
  const _BudgetItemTile({required this.budget, required this.item});

  @override
  Widget build(BuildContext context) {
    final s = sk(context);
    final actual = item.actual;
    final store = AppScope.of(context).store;
    final itemIndex = budget.items.indexOf(item);
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Dismissible(
        key: ValueKey(item.id),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 18),
          decoration: BoxDecoration(
            color: s.down,
            borderRadius: BorderRadius.circular(17),
          ),
          child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
        ),
        onDismissed: (_) => _deleteItem(context, store, itemIndex),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
          decoration: BoxDecoration(
            color: s.card,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: s.line),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(17),
            onTap: () => _editActual(context),
            child: Row(
              children: [
                Checkbox(
                  value: item.purchased,
                  activeColor: s.accent,
                  onChanged: (value) {
                    item.purchased = value ?? false;
                    store.updateBudget(budget);
                  },
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: TextStyle(
                          color: item.purchased ? s.muted : s.ink,
                          decoration: item.purchased
                              ? TextDecoration.lineThrough
                              : null,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        actual == null
                            ? 'Estimate ${money(item.estimate, budget.currency)}'
                            : 'Actual ${money(actual, budget.currency)} · Est. ${money(item.estimate, budget.currency)}',
                        style: TextStyle(color: s.muted, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Item actions',
                  padding: EdgeInsets.zero,
                  icon: Icon(Icons.more_vert_rounded, color: s.muted),
                  onSelected: (value) {
                    if (value == 'delete') {
                      _deleteItem(context, store, itemIndex);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'delete', child: Text('Delete item')),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _deleteItem(BuildContext context, FinanceStore store, int index) {
    if (index < 0 || index >= budget.items.length) return;
    final removed = budget.items.removeAt(index);
    store.updateBudget(budget);
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${removed.name} removed'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            budget.items.insert(index.clamp(0, budget.items.length), removed);
            store.updateBudget(budget);
          },
        ),
      ),
    );
  }

  void _editActual(BuildContext context) {
    final s = sk(context);
    final amount = TextEditingController(
      text: item.actual?.toStringAsFixed(2) ?? '',
    );
    final recent = AppScope.of(context).store.txns
        .where((txn) => !txn.inflow && txn.currency == budget.currency)
        .take(3)
        .toList();
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: s.card,
        title: Text(
          'Actual cost',
          style: TextStyle(color: s.ink, fontSize: 17),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: amount,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: TextStyle(color: s.ink),
              decoration: _budgetInput('What did it cost?', null, s),
            ),
            if (recent.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                'Recent SMS expenses',
                style: TextStyle(
                  color: s.muted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              ...recent.map(
                (txn) => InkWell(
                  onTap: () => amount.text = txn.amount.toStringAsFixed(2),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${txn.label} · ${_ago(txn.date)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: s.ink, fontSize: 12),
                          ),
                        ),
                        Text(
                          money(txn.amount, txn.currency),
                          style: TextStyle(
                            color: s.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('Cancel', style: TextStyle(color: s.muted)),
          ),
          FilledButton(
            onPressed: () {
              final value = double.tryParse(
                amount.text.replaceAll(',', '').trim(),
              );
              if (value == null || value < 0) return;
              item.actual = value;
              item.purchased = true;
              AppScope.of(context).store.updateBudget(budget);
              Navigator.pop(dialogContext);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

InputDecoration _budgetInput(String hint, IconData? icon, Sk s) =>
    InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: s.muted, fontSize: 13),
      prefixIcon: icon == null ? null : Icon(icon, color: s.muted, size: 19),
      filled: true,
      fillColor: s.cardAlt,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
    );

// =============================================================================
// HOME TAB
// =============================================================================

class HomeTab extends StatefulWidget {
  const HomeTab({super.key});
  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  String? _currency;

  @override
  Widget build(BuildContext context) {
    final s = sk(context);
    final scope = AppScope.of(context);
    final store = scope.store;
    final settings = scope.settings;

    final codes = store.currencies;
    final active =
        _currency ??
        settings.mainCurrency ??
        (codes.isNotEmpty ? codes.first : 'GHS');

    final visible =
        store.wallets.values
            .where((w) => !settings.hiddenWallets.contains(w.name))
            .toList()
          ..sort((a, b) => (b.balance ?? -1).compareTo(a.balance ?? -1));

    double total = 0;
    for (final w in visible) {
      if (w.currency == active && w.balance != null) total += w.balance!;
    }

    final recent = store.txns.take(6).toList(growable: false);
    final now = DateTime.now();
    var monthIn = 0.0;
    var monthOut = 0.0;
    for (final txn in store.txns) {
      if (txn.currency != active ||
          txn.date.month != now.month ||
          txn.date.year != now.year) {
        continue;
      }
      if (txn.inflow) {
        monthIn += txn.amount;
      } else {
        monthOut += txn.amount;
      }
    }

    return Scaffold(
      backgroundColor: s.bg,
      body: RefreshIndicator(
        color: s.accent,
        backgroundColor: s.card,
        onRefresh: () => store.sync(depth: settings.scanDepth, force: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            18,
            MediaQuery.of(context).padding.top + 14,
            18,
            28,
          ),
          children: [
            _header(store, settings),
            const SizedBox(height: 18),
            RepaintBoundary(
              child: _balanceCard(
                active,
                total,
                codes,
                monthIn,
                monthOut,
                store,
              ),
            ),
            const SizedBox(height: 14),
            MonthlySummaryWidget(
              income: monthIn,
              spending: monthOut,
              currency: active,
            ),
            if (store.state == SyncState.denied ||
                store.state == SyncState.error) ...[
              const SizedBox(height: 14),
              _notice(store),
            ],
            const SizedBox(height: 26),
            if (visible.isEmpty)
              _emptyState(store, settings)
            else ...[
              _sectionRow(
                'Accounts',
                'Show or hide',
                onTap: () => _manageWallets(context),
              ),
              const SizedBox(height: 12),
              ...visible.map(
                (w) => RepaintBoundary(child: WalletCard(wallet: w)),
              ),
            ],
            if (recent.isNotEmpty) ...[
              const SizedBox(height: 22),
              _sectionRow(
                'Recent activity',
                'See all',
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TransactionsScreen(
                        title: 'All activity',
                        txns: store.txns,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              ...recent.map((t) => RepaintBoundary(child: TxnTile(txn: t))),
            ],
          ],
        ),
      ),
    );
  }

  Widget _header(FinanceStore store, Settings settings) {
    final s = sk(context);
    final h = DateTime.now().hour;
    final greet = h < 12
        ? 'Good morning'
        : h < 17
        ? 'Good afternoon'
        : 'Good evening';
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Semantics(
                label: 'zApp logo',
                image: true,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SvgPicture.asset(
                    'assets/branding/zApp_logo.svg',
                    width: 42,
                    height: 42,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      greet,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: s.muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      DateFormat('EEEE, d MMMM').format(DateTime.now()),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: s.ink,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        _roundButton(
          icon: Icons.refresh_rounded,
          busy: store.state == SyncState.running,
          onTap: () => store.sync(depth: settings.scanDepth, force: true),
        ),
      ],
    );
  }

  Widget _roundButton({
    required IconData icon,
    required VoidCallback onTap,
    bool busy = false,
  }) {
    final s = sk(context);
    return Material(
      color: s.card,
      elevation: 0,
      shadowColor: s.accent.withValues(alpha: 0.12),
      shape: const CircleBorder(),
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          border: Border.all(color: s.line, width: 1),
          boxShadow: [
            BoxShadow(
              color: s.accent.withValues(alpha: 0.10),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
          ],
          borderRadius: BorderRadius.circular(999),
        ),
        child: busy
            ? Padding(
                padding: const EdgeInsets.all(13),
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: s.accent,
                ),
              )
            : IconButton(
                onPressed: onTap,
                tooltip: icon == Icons.refresh_rounded
                    ? 'Refresh balance'
                    : 'Show or hide balances',
                padding: EdgeInsets.zero,
                splashRadius: 23,
                icon: Icon(icon, size: 20, color: s.ink),
              ),
      ),
    );
  }

  Widget _balanceCard(
    String active,
    double total,
    List<String> codes,
    double monthIn,
    double monthOut,
    FinanceStore store,
  ) {
    final s = sk(context);
    final settings = AppScope.of(context).settings;
    final spark = lastNDaysSpend(store.txns, active, 14);

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            s.accent,
            HSLColor.fromColor(s.accent)
                .withLightness(
                  (HSLColor.fromColor(s.accent).lightness * 0.62).clamp(
                    0.12,
                    0.55,
                  ),
                )
                .toColor(),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: s.accent.withValues(alpha: s.dark ? 0.22 : 0.32),
            blurRadius: 30,
            offset: const Offset(0, 14),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          children: [
            Positioned(
              right: -18,
              top: -18,
              child: Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.10),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 0, 0, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '__Total balance',
                            maxLines: 1,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.82),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      if (codes.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: GestureDetector(
                            onTap: () => _pickCurrency(codes),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(30),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    active,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const Icon(
                                    Icons.expand_more_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween<double>(
                          begin: 0.94,
                          end: 1,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: Text(
                      settings.hideBalances ? '••••••' : money(total, active),
                      key: ValueKey('${settings.hideBalances}$total$active'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 36,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    store.lastSync == null
                        ? 'Not synced yet'
                        : 'Updated ${_ago(store.lastSync!)}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 16),
                  RepaintBoundary(
                    child: SizedBox(
                      height: 34,
                      child: Sparkline(
                        values: spark,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _flowChip(
                        Icons.south_west_rounded,
                        'In this month',
                        settings.hideBalances
                            ? '••••'
                            : moneyShort(monthIn, active),
                      ),
                      const SizedBox(width: 10),
                      _flowChip(
                        Icons.north_east_rounded,
                        'Out this month',
                        settings.hideBalances
                            ? '••••'
                            : moneyShort(monthOut, active),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _flowChip(IconData icon, String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.8),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _pickCurrency(List<String> codes) {
    final s = sk(context);
    showModalBottomSheet(
      context: context,
      backgroundColor: s.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: s.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 8),
            ...codes.map(
              (c) => ListTile(
                title: Text(
                  '$c  ${currencySymbol(c).trim()}',
                  style: TextStyle(color: s.ink, fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  setState(() => _currency = c);
                  Navigator.pop(context);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionRow(String title, String action, {VoidCallback? onTap}) {
    final s = sk(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: TextStyle(
            color: s.ink,
            fontSize: 16.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (onTap != null)
          GestureDetector(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: s.accent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: s.accent.withValues(alpha: 0.18)),
              ),
              child: Text(
                action,
                style: TextStyle(
                  color: s.accent,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          )
        else
          Text(action, style: TextStyle(color: s.muted, fontSize: 12.5)),
      ],
    );
  }

  Widget _notice(FinanceStore store) {
    final s = sk(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: s.down.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: s.down.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, color: s.down, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              store.message ?? 'Something went wrong.',
              style: TextStyle(color: s.ink, fontSize: 12.5, height: 1.35),
            ),
          ),
          if (store.state == SyncState.denied)
            TextButton(
              onPressed: openAppSettings,
              child: Text(
                'Open settings',
                style: TextStyle(color: s.accent, fontSize: 12.5),
              ),
            ),
        ],
      ),
    );
  }

  Widget _emptyState(FinanceStore store, Settings settings) {
    final s = sk(context);
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: s.line),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: s.accent.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.radar_rounded, color: s.accent, size: 28),
          ),
          const SizedBox(height: 16),
          Text(
            'No accounts yet',
            style: TextStyle(
              color: s.ink,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'zApp helps you keep tabs on everyday spending, plan shopping budgets, and see where your money is actually going without making money feel heavy.',
            textAlign: TextAlign.center,
            style: TextStyle(color: s.muted, fontSize: 13, height: 1.45),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: s.accent,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: store.state == SyncState.running
                  ? null
                  : () => store.sync(depth: settings.scanDepth, force: true),
              child: Text(
                store.state == SyncState.running
                    ? 'Scanning…'
                    : 'Scan my messages',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _manageWallets(BuildContext context) {
    final scope = AppScope.of(context);
    final s = sk(context);
    showModalBottomSheet(
      context: context,
      backgroundColor: s.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => StatefulBuilder(
        builder: (context, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: s.line,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Show or hide accounts',
                  style: TextStyle(
                    color: s.ink,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Hidden accounts stay out of your totals.',
                  style: TextStyle(color: s.muted, fontSize: 12.5),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: scope.store.wallets.values.map((w) {
                      final hidden = scope.settings.hiddenWallets.contains(
                        w.name,
                      );
                      return SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: s.accent,
                        value: !hidden,
                        title: Text(
                          w.name,
                          style: TextStyle(
                            color: s.ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '${w.txns.length} records',
                          style: TextStyle(color: s.muted, fontSize: 12),
                        ),
                        secondary: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: w.color.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(w.icon, color: w.color, size: 18),
                        ),
                        onChanged: (_) {
                          scope.settings.toggleWalletHidden(w.name);
                          setSheet(() {});
                        },
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MonthlySummaryWidget extends StatelessWidget {
  final double income;
  final double spending;
  final String currency;

  const MonthlySummaryWidget({
    super.key,
    required this.income,
    required this.spending,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final s = sk(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: s.line),
      ),
      child: Row(
        children: [
          Expanded(child: _value(context, 'Income', income, s.up)),
          Container(width: 1, height: 38, color: s.line),
          Expanded(child: _value(context, 'Spending', spending, s.down)),
        ],
      ),
    );
  }

  Widget _value(BuildContext context, String label, double value, Color color) {
    final s = sk(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: s.muted, fontSize: 12)),
          const SizedBox(height: 4),
          Text(
            moneyShort(value, currency),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

String _ago(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return DateFormat('d MMM').format(d);
}

// =============================================================================
// WALLET CARD + TXN TILE
// =============================================================================

class WalletCard extends StatelessWidget {
  final Wallet wallet;
  const WalletCard({super.key, required this.wallet});

  @override
  Widget build(BuildContext context) {
    final s = sk(context);
    final settings = AppScope.of(context).settings;
    final compact = settings.compact;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: s.card,
        elevation: 0,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TransactionsScreen(
                title: wallet.name,
                txns: wallet.txns,
                wallet: wallet,
              ),
            ),
          ),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: 16,
              vertical: compact ? 12 : 16,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: s.line, width: 1.1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: compact ? 38 : 46,
                  height: compact ? 38 : 46,
                  decoration: BoxDecoration(
                    color: wallet.color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    wallet.icon,
                    color: wallet.color,
                    size: compact ? 19 : 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        wallet.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: s.ink,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        wallet.balanceAt != null
                            ? 'Balance from ${_ago(wallet.balanceAt!)} · ${wallet.txns.length} records'
                            : '${wallet.txns.length} records',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: s.muted, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      settings.hideBalances
                          ? '••••'
                          : wallet.balance != null
                          ? money(wallet.balance!, wallet.currency)
                          : '—',
                      style: TextStyle(
                        color: s.ink,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (wallet.balance == null)
                      Text(
                        'no balance in alerts',
                        style: TextStyle(color: s.muted, fontSize: 10.5),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class TxnTile extends StatelessWidget {
  final Txn txn;
  const TxnTile({super.key, required this.txn});

  @override
  Widget build(BuildContext context) {
    final s = sk(context);
    final settings = AppScope.of(context).settings;
    final c = categoryColor(txn.category);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: s.card,
        elevation: 0,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => showTxnDetail(context, txn),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: s.line, width: 1.1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.025),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(categoryIcon(txn.category), size: 18, color: c),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        txn.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: s.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${txn.wallet} · ${DateFormat('d MMM, h:mm a').format(txn.date)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: s.muted, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  settings.hideBalances
                      ? '••••'
                      : '${txn.inflow ? '+' : '−'}${money(txn.amount, txn.currency)}',
                  style: TextStyle(
                    color: txn.inflow ? s.up : s.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void showTxnDetail(BuildContext context, Txn t) {
  final s = sk(context);
  showModalBottomSheet(
    context: context,
    backgroundColor: s.card,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: s.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              '${t.inflow ? '+' : '−'}${money(t.amount, t.currency)}',
              style: TextStyle(
                color: t.inflow ? s.up : s.ink,
                fontSize: 30,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              t.label,
              style: TextStyle(
                color: s.ink,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 18),
            _detailRow(s, 'Account', t.wallet),
            _detailRow(s, 'Category', t.category),
            _detailRow(
              s,
              'Date',
              DateFormat('EEE d MMM y, h:mm a').format(t.date),
            ),
            if (t.fee > 0) _detailRow(s, 'Fee', money(t.fee, t.currency)),
            if (t.balanceAfter != null)
              _detailRow(
                s,
                'Balance after',
                money(t.balanceAfter!, t.currency),
              ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: s.cardAlt,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                t.raw,
                style: TextStyle(color: s.muted, fontSize: 12, height: 1.45),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _detailRow(Sk s, String k, String v) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(k, style: TextStyle(color: s.muted, fontSize: 13)),
        Flexible(
          child: Text(
            v,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: s.ink,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

// =============================================================================
// TRANSACTIONS SCREEN
// =============================================================================

class TransactionsScreen extends StatefulWidget {
  final String title;
  final List<Txn> txns;
  final Wallet? wallet;
  const TransactionsScreen({
    super.key,
    required this.title,
    required this.txns,
    this.wallet,
  });

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  String _query = '';
  int _filter = 0; // 0 all, 1 in, 2 out
  FinanceStore? _store;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = AppScope.of(context).store;
    if (_store == store) return;
    _store?.removeListener(_onStoreChanged);
    _store = store..addListener(_onStoreChanged);
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _store?.removeListener(_onStoreChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = sk(context);
    final store = AppScope.of(context).store;
    final source = widget.wallet == null
        ? store.txns
        : (store.wallets[widget.wallet!.name]?.txns ?? const <Txn>[]);
    final q = _query.trim().toLowerCase();
    final list = source.where((t) {
      if (_filter == 1 && !t.inflow) return false;
      if (_filter == 2 && t.inflow) return false;
      if (q.isEmpty) return true;
      return q.split(RegExp(r'\s+')).every(t.searchText.contains);
    }).toList();

    final grouped = <String, List<Txn>>{};
    for (final t in list) {
      final k = DateFormat('MMMM y').format(t.date);
      grouped.putIfAbsent(k, () => []).add(t);
    }

    return Scaffold(
      backgroundColor: s.bg,
      appBar: AppBar(
        title: Text(
          widget.title,
          style: TextStyle(
            color: s.ink,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
            child: Column(
              children: [
                if (widget.wallet != null) ...[
                  _walletSummary(widget.wallet!),
                  const SizedBox(height: 14),
                ],
                Container(
                  decoration: BoxDecoration(
                    color: s.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: s.line),
                  ),
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(color: s.ink, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Search person, sender, date or amount',
                      hintStyle: TextStyle(color: s.muted, fontSize: 13.5),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: s.muted,
                        size: 20,
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _chip('All', 0),
                    const SizedBox(width: 8),
                    _chip('Money in', 1),
                    const SizedBox(width: 8),
                    _chip('Money out', 2),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: Text(
                      'Nothing matches that.',
                      style: TextStyle(color: s.muted),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 30),
                    children: grouped.entries.expand((e) {
                      final total = e.value
                          .where((t) => !t.inflow)
                          .fold(0.0, (a, t) => a + t.amount);
                      return [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                e.key,
                                style: TextStyle(
                                  color: s.ink,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'spent ${moneyShort(total, e.value.first.currency)}',
                                style: TextStyle(color: s.muted, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        ...e.value.map((t) => TxnTile(txn: t)),
                      ];
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _walletSummary(Wallet w) {
    final s = sk(context);
    final settings = AppScope.of(context).settings;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: s.line),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: w.color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(w.icon, color: w.color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Last known balance',
                  style: TextStyle(color: s.muted, fontSize: 11.5),
                ),
                Text(
                  settings.hideBalances
                      ? '••••'
                      : w.balance != null
                      ? money(w.balance!, w.currency)
                      : 'Not in your alerts',
                  style: TextStyle(
                    color: s.ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '+${moneyShort(w.monthIn, w.currency)}',
                style: TextStyle(
                  color: s.up,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '−${moneyShort(w.monthOut, w.currency)}',
                style: TextStyle(
                  color: s.down,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'this month',
                style: TextStyle(color: s.muted, fontSize: 10.5),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, int value) {
    final s = sk(context);
    final on = _filter == value;
    return GestureDetector(
      onTap: () => setState(() => _filter = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: on ? s.accent : s.card,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: on ? s.accent : s.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: on ? Colors.white : s.muted,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// INSIGHTS TAB
// =============================================================================

class InsightsTab extends StatefulWidget {
  const InsightsTab({super.key});
  @override
  State<InsightsTab> createState() => _InsightsTabState();
}

class _InsightsTabState extends State<InsightsTab> {
  late DateTime _month;
  String? _currency;
  int _series = 0; // 0 spending, 1 income

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
  }

  @override
  Widget build(BuildContext context) {
    final s = sk(context);
    final store = AppScope.of(context).store;
    final settings = AppScope.of(context).settings;
    final codes = store.currencies;
    final cur =
        _currency ??
        settings.mainCurrency ??
        (codes.isNotEmpty ? codes.first : 'GHS');

    final ins = Insights(store.txns, cur, _month);
    final prev = Insights(
      store.txns,
      cur,
      DateTime(_month.year, _month.month - 1),
    );

    final months = List.generate(6, (i) {
      final d = DateTime(DateTime.now().year, DateTime.now().month - i);
      return DateTime(d.year, d.month);
    });

    final categoryData = ins.byCategory.entries.toList();
    final topCategory = categoryData.isEmpty ? null : categoryData.first;
    final topShare = topCategory == null || ins.outflow == 0
        ? 0
        : (topCategory.value / ins.outflow * 100).round();
    final essentialCategories = {
      'Bills & Utilities',
      'Transport',
      'Health',
      'Education',
      'Airtime & Data',
    };
    final essentialSpend = ins.txns
        .where((t) => !t.inflow && essentialCategories.contains(t.category))
        .fold(0.0, (sum, t) => sum + t.amount);
    final flexibleSpend = (ins.outflow - essentialSpend).clamp(
      0.0,
      double.infinity,
    );
    final typicalDay = ins.medianDailySpend;
    final averageDay = ins.avgDailySpend;
    final rhythm = ins.consumptionPattern;
    final frequency = (ins.spendingFrequency * 100).round();
    final volatility = ins.spendingVolatility;
    final withinMonthTrend = ins.halfMonthTrend;
    final savingStart = ins.cautiousSaveSuggestion;

    return Scaffold(
      backgroundColor: s.dark ? s.bg : const Color(0xFFF8F6F1),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          18,
          MediaQuery.of(context).padding.top + 18,
          18,
          30,
        ),
        children: [
          Text(
            'Money story',
            style: TextStyle(
              color: s.ink,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'A visual diary of the choices behind your spending.',
            style: TextStyle(color: s.muted, fontSize: 13),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: months.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final m = months[i];
                final on = m.year == _month.year && m.month == _month.month;
                return GestureDetector(
                  onTap: () => setState(() => _month = m),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: on ? s.accent : s.card,
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: on ? s.accent : s.line),
                    ),
                    child: Text(
                      DateFormat('MMM').format(m),
                      style: TextStyle(
                        color: on ? Colors.white : s.muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (codes.length > 1) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: codes.map((c) {
                final on = c == cur;
                return GestureDetector(
                  onTap: () => setState(() => _currency = c),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: on ? s.accent.withValues(alpha: 0.15) : s.card,
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: on ? s.accent : s.line),
                    ),
                    child: Text(
                      c,
                      style: TextStyle(
                        color: on ? s.accent : s.muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 18),
          if (ins.txns.isEmpty)
            _noData(s)
          else ...[
            _storyLead(ins, prev, cur),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final tileWidth = (constraints.maxWidth - 12) / 2;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _storyTile(
                      width: tileWidth,
                      color: const Color(0xFFFFE7D6),
                      icon: Icons.speed_rounded,
                      eyebrow: 'Typical day',
                      title: moneyShort(typicalDay, cur),
                      body:
                          'Median day. Your average is ${moneyShort(averageDay, cur)}. When the two differ, a few large days may be pulling the average away from your usual rhythm.',
                      darkText: true,
                    ),
                    _storyTile(
                      width: tileWidth,
                      color: const Color(0xFFDDF4EA),
                      icon: Icons.pie_chart_outline_rounded,
                      eyebrow: 'Biggest slice',
                      title: topCategory == null
                          ? 'No category yet'
                          : '$topShare% ${topCategory.key}',
                      body: topCategory == null
                          ? 'Keep syncing to reveal your spending shape.'
                          : 'A concentration signal: this is where the biggest share of your month went.',
                      darkText: true,
                    ),
                    _storyTile(
                      width: tileWidth,
                      color: const Color(0xFFDCEBFA),
                      icon: Icons.event_repeat_rounded,
                      eyebrow: 'Frequency',
                      title: '$frequency% active days',
                      body:
                          'You spent on $frequency out of every 100 observed days. Frequency tells a different story from size.',
                      darkText: true,
                    ),
                    _storyTile(
                      width: tileWidth,
                      color: const Color(0xFFF4E2EC),
                      icon: Icons.waves_rounded,
                      eyebrow: 'Smooth or lumpy?',
                      title: rhythm,
                      body: volatility == 0
                          ? 'There is not enough variation to describe yet.'
                          : 'Variation is ${volatility.toStringAsFixed(1)}× your typical day. ${withinMonthTrend.abs() < 0.15
                                ? 'The month is fairly even from start to finish.'
                                : withinMonthTrend > 0
                                ? 'Spending is building toward the end of the month.'
                                : 'Spending is easing toward the end of the month.'}',
                      darkText: true,
                    ),
                    _storyTile(
                      width: constraints.maxWidth,
                      color: const Color(0xFFE7E0FA),
                      icon: Icons.compare_arrows_rounded,
                      eyebrow: 'The trade-off view',
                      title: 'Needs and wants can share the same wallet',
                      body:
                          '${moneyShort(essentialSpend, cur)} went to essentials and ${moneyShort(flexibleSpend, cur)} stayed flexible. This is opportunity cost in everyday language: every flexible spend is money that cannot do something else this month.',
                      darkText: true,
                    ),
                    _storyTile(
                      width: constraints.maxWidth,
                      color: const Color(0xFFFFF0B8),
                      icon: Icons.stacked_line_chart_rounded,
                      eyebrow: 'Your rhythm',
                      title: prev.outflow == 0
                          ? 'Your first chapter'
                          : _changeTitle(ins, prev),
                      body: prev.outflow == 0
                          ? 'Once there is another month, zApp can show whether your spending is speeding up or easing off.'
                          : _changeBody(ins, prev),
                      darkText: true,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            _storyTile(
              width: double.infinity,
              color: s.card,
              icon: Icons.graphic_eq_rounded,
              eyebrow: 'Daily pulse',
              title: 'Your spending has a shape',
              body: 'Tall marks are heavier spending days; empty space is breathing room.',
              child: _dailyPulse(ins, cur),
            ),
            const SizedBox(height: 12),
            _storyTile(
              width: double.infinity,
              color: s.card,
              icon: Icons.bar_chart_rounded,
              eyebrow: 'Day by day',
              title: 'See the rhythm, not just the total',
              body: 'Tap a bar to inspect a day. Peaks are moments to understand, not reasons to feel bad.',
              child: _flowChart(ins, cur),
            ),
            const SizedBox(height: 12),
            _storyTile(
              width: double.infinity,
              color: s.card,
              icon: Icons.category_outlined,
              eyebrow: 'Your categories',
              title: 'What keeps showing up?',
              body: 'A quick visual map of where your money is choosing to go.',
              child: _categoryCard(ins, cur),
            ),
            const SizedBox(height: 12),
            _storyTile(
              width: double.infinity,
              color: s.card,
              icon: Icons.storefront_outlined,
              eyebrow: 'Your regulars',
              title: 'The places that shape the month',
              body: 'Repeated small payments can matter as much as one big purchase.',
              child: _payeeCard(ins, cur),
            ),
            const SizedBox(height: 12),
            _storyTile(
              width: double.infinity,
              color: const Color(0xFFE2F0F5),
              icon: Icons.lightbulb_outline_rounded,
              eyebrow: 'A few clues',
              title: 'Small observations, useful choices',
              body: 'Use these as prompts for your next plan, not as a scorecard.',
              child: _factsCard(ins, cur),
              darkText: true,
            ),
            const SizedBox(height: 12),
            _storyTile(
              width: double.infinity,
              color: const Color(0xFFE5F2D8),
              icon: Icons.savings_outlined,
              eyebrow: 'A gentle next step',
              title: savingStart > 0
                  ? 'A possible save-now amount: ${moneyShort(savingStart, cur)}'
                  : 'Stabilise before setting a save target',
              body: savingStart > 0
                  ? 'This is a cautious starting point based on 25% of your positive margin, capped at three typical spending days. It is a prompt, not a rule: keep essentials and upcoming plans covered first.'
                  : 'Your recorded outflow is currently at or above inflow. Focus on smoothing essential spending and reviewing upcoming plans before forcing a savings target.',
              darkText: true,
            ),
          ],
        ],
      ),
    );
  }

  Widget _storyLead(Insights ins, Insights prev, String cur) {
    final s = sk(context);
    final hide = AppScope.of(context).settings.hideBalances;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            s.accent,
            HSLColor.fromColor(s.accent).withLightness(0.46).toColor(),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: s.accent.withValues(alpha: 0.22),
            blurRadius: 20,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'This month at a glance',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hide ? '••••' : moneyShort(ins.outflow, cur),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 31,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'went out this month',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.80),
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              _leadMetric('In', hide ? '••••' : moneyShort(ins.inflow, cur)),
              const SizedBox(width: 18),
              _leadMetric('Net', hide ? '••••' : moneyShort(ins.net, cur)),
              const Spacer(),
              Text(
                '${ins.txns.length} moves',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.76),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _leadMetric(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.68),
          fontSize: 10.5,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        value,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );

  Widget _storyTile({
    required double width,
    required Color color,
    required IconData icon,
    required String eyebrow,
    required String title,
    required String body,
    Widget? child,
    bool darkText = false,
  }) {
    final s = sk(context);
    final ink = darkText ? const Color(0xFF29251F) : s.ink;
    final muted = darkText ? const Color(0xFF625B51) : s.muted;
    return SizedBox(
      width: width == double.infinity ? double.infinity : width,
      child: Container(
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: darkText ? Colors.transparent : s.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: darkText
                        ? Colors.white.withValues(alpha: 0.42)
                        : s.cardAlt,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 18, color: darkText ? ink : s.accent),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    eyebrow.toUpperCase(),
                    style: TextStyle(
                      color: muted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              title,
              style: TextStyle(
                color: ink,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              body,
              style: TextStyle(color: muted, fontSize: 12.5, height: 1.45),
            ),
            if (child != null) ...[const SizedBox(height: 14), child],
          ],
        ),
      ),
    );
  }

  String _changeTitle(Insights current, Insights previous) {
    final change =
        ((current.outflow - previous.outflow) / previous.outflow) * 100;
    return change >= 0
        ? 'Spending is up ${change.abs().round()}%'
        : 'Spending is down ${change.abs().round()}%';
  }

  String _changeBody(Insights current, Insights previous) {
    final change =
        ((current.outflow - previous.outflow) / previous.outflow) * 100;
    return change >= 0
        ? 'A gentle nudge to ask: what changed, and was it worth the trade-off?'
        : 'That is useful momentum. Notice what helped, so you can repeat it without making life smaller.';
  }

  Widget _dailyPulse(Insights ins, String cur) {
    final s = sk(context);
    final values = ins.daily.map((day) => day.outflow).toList();
    final peak = values.isEmpty ? 0.0 : values.reduce(math.max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 54,
          child: Sparkline(values: values, color: s.accent),
        ),
        const SizedBox(height: 9),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '1 ${DateFormat('MMM').format(ins.txns.first.date)}',
              style: TextStyle(color: s.muted, fontSize: 10.5),
            ),
            Text(
              'Peak ${moneyShort(peak, cur)}',
              style: TextStyle(
                color: s.accent,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              '${ins.daily.length} days',
              style: TextStyle(color: s.muted, fontSize: 10.5),
            ),
          ],
        ),
      ],
    );
  }

  Widget _noData(Sk s) {
    return Container(
      padding: const EdgeInsets.all(30),
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: s.line),
      ),
      child: Column(
        children: [
          Icon(Icons.bar_chart_rounded, color: s.muted, size: 30),
          const SizedBox(height: 12),
          Text(
            'Nothing recorded for this month',
            style: TextStyle(color: s.ink, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'Pick another month, or sync from the Money tab.',
            textAlign: TextAlign.center,
            style: TextStyle(color: s.muted, fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Widget _flowChart(Insights ins, String cur) {
    final s = sk(context);
    final daily = ins.daily;
    final values = daily
        .map((d) => _series == 0 ? d.outflow : d.inflow)
        .toList();
    final labels = daily.map((d) => d.day.day.toString()).toList();

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: s.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Daily flow',
                  style: TextStyle(
                    color: s.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _miniToggle('Out', 0),
              const SizedBox(width: 6),
              _miniToggle('In', 1),
            ],
          ),
          const SizedBox(height: 14),
          BarChart(
            values: values,
            labels: labels,
            currency: cur,
            color: _series == 0 ? s.down : s.up,
            baseColor: s.cardAlt,
            textColor: s.muted,
            inkColor: s.ink,
          ),
        ],
      ),
    );
  }

  Widget _miniToggle(String label, int v) {
    final s = sk(context);
    final on = _series == v;
    return GestureDetector(
      onTap: () => setState(() => _series = v),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: on ? s.accent.withValues(alpha: 0.15) : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: on ? s.accent : s.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: on ? s.accent : s.muted,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _categoryCard(Insights ins, String cur) {
    final s = sk(context);
    final data = ins.byCategory;
    if (data.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: s.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Spending by category',
            style: TextStyle(
              color: s.ink,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Tap a slice to see the share.',
            style: TextStyle(color: s.muted, fontSize: 12),
          ),
          const SizedBox(height: 16),
          DonutChart(
            data: data,
            currency: cur,
            trackColor: s.cardAlt,
            inkColor: s.ink,
            mutedColor: s.muted,
          ),
        ],
      ),
    );
  }

  Widget _payeeCard(Insights ins, String cur) {
    final s = sk(context);
    final data = ins.byPayee;
    if (data.isEmpty) return const SizedBox.shrink();
    final max = data.values.first;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: s.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Who you paid most',
            style: TextStyle(
              color: s.ink,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          ...data.entries.map((e) {
            final frac = max == 0 ? 0.0 : e.value / max;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          e.key,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: s.ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        moneyShort(e.value, cur),
                        style: TextStyle(
                          color: s.muted,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: frac,
                      minHeight: 6,
                      backgroundColor: s.cardAlt,
                      valueColor: AlwaysStoppedAnimation(s.accent),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _factsCard(Insights ins, String cur) {
    final s = sk(context);
    final big = ins.biggestExpense;
    final top = ins.byCategory.isEmpty ? null : ins.byCategory.entries.first;
    final share = (top != null && ins.outflow > 0)
        ? (top.value / ins.outflow * 100).round()
        : 0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: s.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Worth knowing',
            style: TextStyle(
              color: s.ink,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          if (top != null)
            _fact(
              s,
              categoryIcon(top.key),
              categoryColor(top.key),
              '$share% of your spending went to ${top.key.toLowerCase()}',
            ),
          _fact(
            s,
            Icons.today_rounded,
            s.accent,
            'You spend about ${moneyShort(ins.avgDailySpend, cur)} a day',
          ),
          if (big != null)
            _fact(
              s,
              Icons.trending_down_rounded,
              s.down,
              'Biggest single payment: ${money(big.amount, cur)} to ${big.label.toLowerCase()}',
            ),
          if (ins.fees > 0)
            _fact(
              s,
              Icons.percent_rounded,
              s.muted,
              'Fees and charges cost you ${money(ins.fees, cur)}',
            ),
          _fact(
            s,
            Icons.receipt_long_rounded,
            s.muted,
            '${ins.txns.length} transactions recorded this month',
          ),
        ],
      ),
    );
  }

  Widget _fact(Sk s, IconData icon, Color c, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: c.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 15, color: c),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: s.ink, fontSize: 13, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// CHARTS (hand-painted, no dependencies)
// =============================================================================

class Sparkline extends StatelessWidget {
  final List<double> values;
  final Color color;
  const Sparkline({super.key, required this.values, required this.color});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: const Size(double.infinity, 34),
        painter: _SparkPainter(values, color),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  final List<double> values;
  final Color color;
  _SparkPainter(this.values, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxV = values.reduce(math.max);
    final maxY = maxV <= 0 ? 1.0 : maxV;
    final step = values.length == 1
        ? size.width
        : size.width / (values.length - 1);
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1 ? size.width / 2 : i * step;
      final y = size.height - (values[i] / maxY) * (size.height - 5);
      points.add(Offset(x, y.clamp(3.0, size.height - 2.0)));
    }

    final area = Path()
      ..moveTo(points.first.dx, size.height)
      ..lineTo(points.first.dx, points.first.dy);
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final previous = points[i - 1];
      final current = points[i];
      final midpoint = (previous.dx + current.dx) / 2;
      line.cubicTo(
        midpoint,
        previous.dy,
        midpoint,
        current.dy,
        current.dx,
        current.dy,
      );
      area.lineTo(current.dx, current.dy);
    }
    area
      ..lineTo(points.last.dx, size.height)
      ..close();

    canvas.drawPath(
      area,
      Paint()
        ..color = color.withValues(alpha: 0.12)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    for (final point in points) {
      canvas.drawCircle(point, 2.4, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) =>
      old.values != values || old.color != color;
}

class BarChart extends StatefulWidget {
  final List<double> values;
  final List<String> labels;
  final String currency;
  final Color color;
  final Color baseColor;
  final Color textColor;
  final Color inkColor;

  const BarChart({
    super.key,
    required this.values,
    required this.labels,
    required this.currency,
    required this.color,
    required this.baseColor,
    required this.textColor,
    required this.inkColor,
  });

  @override
  State<BarChart> createState() => _BarChartState();
}

class _BarChartState extends State<BarChart> {
  int? _sel;
  late final TransformationController _transform;

  @override
  void initState() {
    super.initState();
    _transform = TransformationController();
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxV = widget.values.isEmpty ? 0.0 : widget.values.reduce(math.max);
    final selVal = _sel != null && _sel! < widget.values.length
        ? widget.values[_sel!]
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 22,
          child: selVal == null
              ? Text(
                  'Peak ${moneyShort(maxV, widget.currency)}',
                  style: TextStyle(color: widget.textColor, fontSize: 12),
                )
              : Row(
                  children: [
                    Text(
                      money(selVal, widget.currency),
                      style: TextStyle(
                        color: widget.inkColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'on day ${widget.labels[_sel!]}',
                      style: TextStyle(color: widget.textColor, fontSize: 12),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                'Pinch to zoom · drag to move through the month',
                style: TextStyle(color: widget.textColor, fontSize: 10.5),
              ),
            ),
            if (_transform.value != Matrix4.identity())
              GestureDetector(
                onTap: _resetZoom,
                child: Text(
                  'Reset',
                  style: TextStyle(
                    color: widget.color,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 5),
        LayoutBuilder(
          builder: (context, c) {
            return InteractiveViewer(
              transformationController: _transform,
              minScale: 1,
              maxScale: 4,
              panEnabled: true,
              scaleEnabled: true,
              boundaryMargin: const EdgeInsets.symmetric(horizontal: 28),
              child: GestureDetector(
                onTapDown: (d) => _select(d.localPosition.dx, c.maxWidth),
                onHorizontalDragUpdate: (d) =>
                    _select(d.localPosition.dx, c.maxWidth),
                onHorizontalDragEnd: (_) => setState(() => _sel = null),
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size(c.maxWidth, 130),
                    painter: _BarPainter(
                      values: widget.values,
                      labels: widget.labels,
                      color: widget.color,
                      base: widget.baseColor,
                      text: widget.textColor,
                      selected: _sel,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  void _select(double dx, double width) {
    if (widget.values.isEmpty) return;
    final slot = width / widget.values.length;
    final i = (dx / slot).floor().clamp(0, widget.values.length - 1);
    if (i != _sel) {
      HapticFeedback.selectionClick();
      setState(() => _sel = i);
    }
  }

  void _resetZoom() {
    _transform.value = Matrix4.identity();
    setState(() => _sel = null);
  }
}

class _BarPainter extends CustomPainter {
  final List<double> values;
  final List<String> labels;
  final Color color;
  final Color base;
  final Color text;
  final int? selected;

  _BarPainter({
    required this.values,
    required this.labels,
    required this.color,
    required this.base,
    required this.text,
    required this.selected,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    const labelH = 18.0;
    final chartH = size.height - labelH;
    final maxV = values.reduce(math.max);
    final n = values.length;
    final slot = size.width / n;
    final barW = math.min(14.0, math.max(4.0, slot * 0.62));

    final basePaint = Paint()..color = base;
    final gridPaint = Paint()
      ..color = text.withValues(alpha: 0.12)
      ..strokeWidth = 1;

    for (var row = 0; row <= 3; row++) {
      final y = chartH * row / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    canvas.drawLine(Offset(0, chartH), Offset(size.width, chartH), gridPaint);

    for (int i = 0; i < n; i++) {
      final x = i * slot + (slot - barW) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 0, barW, chartH),
          const Radius.circular(4),
        ),
        basePaint,
      );
      final h = maxV <= 0 ? 0.0 : (values[i] / maxV) * chartH;
      if (h > 0) {
        final barRect = Rect.fromLTWH(x, chartH - h, barW, h);
        final barPaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color, color.withValues(alpha: 0.48)],
          ).createShader(barRect);
        canvas.drawRRect(
          RRect.fromRectAndRadius(barRect, const Radius.circular(4)),
          barPaint,
        );
      }
      if (selected == i) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - 1, 0, barW + 2, chartH),
            const Radius.circular(5),
          ),
          Paint()
            ..color = color.withValues(alpha: 0.11)
            ..style = PaintingStyle.fill,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BarPainter old) =>
      old.values != values || old.selected != selected || old.color != color;
}

class DonutChart extends StatefulWidget {
  final Map<String, double> data;
  final String currency;
  final Color trackColor;
  final Color inkColor;
  final Color mutedColor;

  const DonutChart({
    super.key,
    required this.data,
    required this.currency,
    required this.trackColor,
    required this.inkColor,
    required this.mutedColor,
  });

  @override
  State<DonutChart> createState() => _DonutChartState();
}

class _DonutChartState extends State<DonutChart> {
  int? _sel;

  @override
  Widget build(BuildContext context) {
    final entries = widget.data.entries.toList();
    final total = entries.fold(0.0, (a, e) => a + e.value);
    final selected = _sel != null && _sel! < entries.length
        ? entries[_sel!]
        : null;

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final size = math.min(constraints.maxWidth, 270.0);
            return SizedBox(
              height: size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  GestureDetector(
                    onTapDown: (d) => _hit(d.localPosition, size),
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: Size(size, size),
                        painter: _DonutPainter(
                          entries: entries,
                          total: total,
                          track: widget.trackColor,
                          selected: _sel,
                        ),
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        selected == null ? 'Total out' : selected.key,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: widget.mutedColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        moneyShort(
                          selected == null ? total : selected.value,
                          widget.currency,
                        ),
                        style: TextStyle(
                          color: widget.inkColor,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (selected != null && total > 0)
                        Text(
                          '${(selected.value / total * 100).toStringAsFixed(0)}% of spending',
                          style: TextStyle(
                            color: widget.mutedColor,
                            fontSize: 10.5,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: List.generate(entries.length, (i) {
            final e = entries[i];
            final on = _sel == i;
            return GestureDetector(
              onTap: () => setState(() => _sel = on ? null : i),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: categoryColor(e.key),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    e.key,
                    style: TextStyle(
                      color: on ? widget.inkColor : widget.mutedColor,
                      fontSize: 12,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            );
          }),
        ),
      ],
    );
  }

  void _hit(Offset p, double size) {
    final c = Offset(size / 2, size / 2);
    final v = p - c;
    final r = v.distance;
    if (r < size * 0.22 || r > size * 0.5) {
      setState(() => _sel = null);
      return;
    }
    var angle = math.atan2(v.dy, v.dx);
    angle = (angle + math.pi / 2) % (2 * math.pi);
    if (angle < 0) angle += 2 * math.pi;

    final entries = widget.data.entries.toList();
    final total = entries.fold(0.0, (a, e) => a + e.value);
    if (total <= 0) return;
    double acc = 0;
    for (int i = 0; i < entries.length; i++) {
      final sweep = entries[i].value / total * 2 * math.pi;
      if (angle >= acc && angle < acc + sweep) {
        HapticFeedback.selectionClick();
        setState(() => _sel = i);
        return;
      }
      acc += sweep;
    }
  }
}

class _DonutPainter extends CustomPainter {
  final List<MapEntry<String, double>> entries;
  final double total;
  final Color track;
  final int? selected;

  _DonutPainter({
    required this.entries,
    required this.total,
    required this.track,
    required this.selected,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.35;
    const stroke = 30.0;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );

    if (total <= 0) return;
    double start = -math.pi / 2;
    for (int i = 0; i < entries.length; i++) {
      final sweep = entries[i].value / total * 2 * math.pi;
      final isSel = selected == i;
      final paint = Paint()
        ..color = categoryColor(entries[i].key)
            .withValues(alpha: selected == null || isSel ? 1 : 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSel ? stroke + 8 : stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start + 0.025,
        math.max(0.015, sweep - 0.05),
        false,
        paint,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.entries != entries || old.selected != selected;
}

// =============================================================================
// SETTINGS TAB
// =============================================================================

class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = sk(context);
    final scope = AppScope.of(context);
    final settings = scope.settings;
    final store = scope.store;

    return Scaffold(
      backgroundColor: s.bg,
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          18,
          MediaQuery.of(context).padding.top + 18,
          18,
          30,
        ),
        children: [
          Text(
            'Settings',
            style: TextStyle(
              color: s.ink,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 18),
          _card(s, 'Appearance', [
            _label(s, 'Theme'),
            const SizedBox(height: 8),
            Row(
              children: [
                _themeBtn(context, 'Auto', ThemeMode.system),
                const SizedBox(width: 8),
                _themeBtn(context, 'Light', ThemeMode.light),
                const SizedBox(width: 8),
                _themeBtn(context, 'Dark', ThemeMode.dark),
              ],
            ),
            const SizedBox(height: 18),
            _label(s, 'Accent colour'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: List.generate(kAccents.length, (i) {
                final a = kAccents[i];
                final c = s.dark ? a.dark : a.light;
                final on = settings.accent == i;
                return GestureDetector(
                  onTap: () => settings.setAccent(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: on ? s.ink : Colors.transparent,
                        width: 2.4,
                      ),
                    ),
                    child: on
                        ? const Icon(
                            Icons.check_rounded,
                            color: Colors.white,
                            size: 18,
                          )
                        : null,
                  ),
                );
              }),
            ),
            const SizedBox(height: 18),
            _label(s, 'App skin'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(kSkins.length, (i) {
                final skin = kSkins[i];
                final on = settings.skin == i;
                return GestureDetector(
                  onTap: () => settings.setSkin(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: on ? skin.accent : s.cardAlt,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: on ? skin.accent : s.line),
                    ),
                    child: Text(
                      skin.name,
                      style: TextStyle(
                        color: on ? Colors.white : s.muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 6),
            Material(
              color: s.card,
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: s.accent,
                value: settings.compact,
                title: Text(
                  'Compact cards',
                  style: TextStyle(
                    color: s.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Fit more accounts on screen',
                  style: TextStyle(color: s.muted, fontSize: 12),
                ),
                onChanged: settings.setCompact,
              ),
            ),
            Material(
              color: s.card,
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: s.accent,
                value: settings.hideBalances,
                title: Text(
                  'Hide amounts',
                  style: TextStyle(
                    color: s.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Blur every figure until you tap the eye',
                  style: TextStyle(color: s.muted, fontSize: 12),
                ),
                onChanged: (_) => settings.toggleHideBalances(),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          _card(s, 'Reading your messages', [
            _label(s, 'How far back to scan'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [500, 1000, 2000, 5000].map((n) {
                final on = settings.scanDepth == n;
                return GestureDetector(
                  onTap: () => settings.setScanDepth(n),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: on ? s.accent : s.cardAlt,
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: Text(
                      '$n',
                      style: TextStyle(
                        color: on ? Colors.white : s.muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 6),
            Text(
              'Higher numbers give you more history and take a little longer to scan.',
              style: TextStyle(color: s.muted, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: s.accent,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    onPressed: () =>
                        store.sync(depth: settings.scanDepth, force: true),
                    child: const Text(
                      'Scan now',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: s.line),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                    onPressed: () => _confirmClear(context, store),
                    child: Text(
                      'Clear data',
                      style: TextStyle(
                        color: s.down,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ]),
          const SizedBox(height: 16),
          _card(s, 'Main currency', [
            Text(
              'Used for your headline total when you hold more than one currency.',
              style: TextStyle(color: s.muted, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _curChip(context, null, 'Auto'),
                ...store.currencies.map((c) => _curChip(context, c, c)),
              ],
            ),
          ]),
          const SizedBox(height: 16),
          _card(s, 'About', [
            Text(
              'zApp is built for real life: helping you track personal spending, understand your habits, and plan smarter shopping budgets. You can set an estimate for a trip or purchase, then update it later with the actual SMS-confirmed cost so you know exactly how much you spent and where your money went.',
              style: TextStyle(color: s.muted, fontSize: 12.5, height: 1.5),
            ),
            const SizedBox(height: 10),
            Text(
              store.lastSync == null
                  ? 'Never synced'
                  : 'Last sync ${DateFormat('d MMM y, h:mm a').format(store.lastSync!)} · ${store.txns.length} spending updates',
              style: TextStyle(color: s.muted, fontSize: 11.5),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _curChip(BuildContext context, String? code, String label) {
    final s = sk(context);
    final settings = AppScope.of(context).settings;
    final on = settings.mainCurrency == code;
    return GestureDetector(
      onTap: () => settings.setMainCurrency(code),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: on ? s.accent : s.cardAlt,
          borderRadius: BorderRadius.circular(30),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: on ? Colors.white : s.muted,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _themeBtn(BuildContext context, String label, ThemeMode mode) {
    final s = sk(context);
    final settings = AppScope.of(context).settings;
    final on = settings.themeMode == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () => settings.setTheme(mode),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 11),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? s.accent : s.cardAlt,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: on ? Colors.white : s.muted,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(Sk s, String text) => Text(
    text,
    style: TextStyle(color: s.muted, fontSize: 12, fontWeight: FontWeight.w600),
  );

  Widget _card(Sk s, String title, List<Widget> children) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: s.line, width: 1.1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: s.ink,
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  void _confirmClear(BuildContext context, FinanceStore store) {
    final s = sk(context);
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: s.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Clear stored data?',
          style: TextStyle(color: s.ink, fontSize: 17),
        ),
        content: Text(
          'This removes the accounts and history zApp built. Your SMS messages are untouched, so a new scan brings everything back.',
          style: TextStyle(color: s.muted, fontSize: 13, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Keep it', style: TextStyle(color: s.muted)),
          ),
          TextButton(
            onPressed: () {
              store.clear();
              Navigator.pop(context);
            },
            child: Text('Clear', style: TextStyle(color: s.down)),
          ),
        ],
      ),
    );
  }
}

class _StorePage extends StatelessWidget {
  final WidgetBuilder builder;
  final bool watchSettings;

  const _StorePage({required this.builder, this.watchSettings = false});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final animation = watchSettings
        ? Listenable.merge([scope.store, scope.settings])
        : scope.store;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) => builder(context),
    );
  }
}
