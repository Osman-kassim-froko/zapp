// zApp — everything that turns SMS alerts into a ledger, in one file.
//
// Sections:
//   1. Money formatting, provider directory, categories
//   2. The SMS parser (one message in, one transaction out)
//   3. The ledger engine (what is a duplicate, what is new)
//   4. The SMS service (inbox reads, live listener, background handler)
//
// main.dart needs exactly one import for all of this:
//   import 'ledger_engine.dart';
//
// pubspec dependencies:
//   another_telephony, permission_handler, intl, shared_preferences

import 'dart:convert';
import 'dart:math' as math;

import 'package:another_telephony/telephony.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  ProviderDef('Telecel Cash',
      ['telecel', 'vodafone', 'vodafonecash', 'tcash'], 0xFFE60000, 'momo'),
  ProviderDef('AT Money', ['airteltigo', 'atmoney', 'airtel', 'tigo'],
      0xFF0057B8, 'momo'),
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
  ProviderDef('Stanchart', ['standardchartered', 'stanchart', 'scbank'],
      0xFF0473EA, 'bank'),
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
  ProviderDef('Co-op Bank', ['coopbank', 'cooperativebank'], 0xFF00693E, 'bank'),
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
      return Icons.smartphone_rounded;
    case 'bank':
      return Icons.account_balance_rounded;
    case 'card':
      return Icons.credit_card_rounded;
    default:
      return Icons.account_balance_wallet_rounded;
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
    'internet bundle'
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
    'ride'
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
    'food'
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
    'market'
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
    'utility'
  ],
  'Health': ['pharmacy', 'hospital', 'clinic', 'medical', 'drug', 'nhis'],
  'Education': [
    'school',
    'tuition',
    'university',
    'college',
    'academy',
    'wassce',
    'exam'
  ],
  'Betting': [
    'bet',
    'betway',
    'sporty',
    'msport',
    '1xbet',
    'lotto',
    'premier bet',
    'stake'
  ],
  'Savings': [
    'susu',
    'fixed deposit',
    'investment',
    'mutual fund',
    'treasury',
    'savings'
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
      return Icons.wifi_rounded;
    case 'Transport':
      return Icons.directions_car_rounded;
    case 'Food & Drink':
      return Icons.restaurant_rounded;
    case 'Shopping':
      return Icons.shopping_bag_rounded;
    case 'Bills & Utilities':
      return Icons.receipt_long_rounded;
    case 'Health':
      return Icons.favorite_rounded;
    case 'Education':
      return Icons.school_rounded;
    case 'Betting':
      return Icons.casino_rounded;
    case 'Savings':
      return Icons.savings_rounded;
    case 'Cash Out':
      return Icons.atm_rounded;
    case 'Charges':
      return Icons.percent_rounded;
    case 'Salary':
    case 'Income':
      return Icons.trending_up_rounded;
    default:
      return Icons.swap_horiz_rounded;
  }
}

// =============================================================================
// SMS PARSER  (runs in a background isolate via compute)
// =============================================================================

const List<String> _curTokenList = [
  'gh₵', 'gh¢', 'ghs', 'ghc', '₵', 'cedis', 'cedi',
  '₦', 'ngn', 'naira',
  'kes', 'kshs', 'ksh',
  'ugx', 'ushs', 'ush',
  'tzs', 'tshs', 'tsh',
  'rwf',
  'zmw',
  'zar', 'rand',
  'xof', 'fcfa', 'cfa', 'xaf',
  'egp',
  'mad', 'dhs',
  'usd', 'us\$', '\$',
  'eur', '€',
  'gbp', '£',
  'cad', 'aud',
  'inr', '₹', 'rs.',
  'jpy', '¥',
  'cny', 'rmb',
  'aed', 'sar',
];

const Map<String, String> _curCodeMap = {
  'gh₵': 'GHS', 'gh¢': 'GHS', 'ghs': 'GHS', 'ghc': 'GHS', '₵': 'GHS',
  'cedis': 'GHS', 'cedi': 'GHS',
  '₦': 'NGN', 'ngn': 'NGN', 'naira': 'NGN',
  'kes': 'KES', 'ksh': 'KES', 'kshs': 'KES',
  'ugx': 'UGX', 'ush': 'UGX', 'ushs': 'UGX',
  'tzs': 'TZS', 'tsh': 'TZS', 'tshs': 'TZS',
  'rwf': 'RWF',
  'zmw': 'ZMW',
  'zar': 'ZAR', 'rand': 'ZAR',
  'xof': 'XOF', 'fcfa': 'XAF', 'cfa': 'XOF', 'xaf': 'XAF',
  'egp': 'EGP',
  'mad': 'MAD', 'dhs': 'MAD',
  'usd': 'USD', 'us\$': 'USD', '\$': 'USD',
  'eur': 'EUR', '€': 'EUR',
  'gbp': 'GBP', '£': 'GBP',
  'cad': 'CAD', 'aud': 'AUD',
  'inr': 'INR', '₹': 'INR', 'rs.': 'INR',
  'jpy': 'JPY', '¥': 'JPY',
  'cny': 'CNY', 'rmb': 'CNY',
  'aed': 'AED', 'sar': 'SAR',
};

class _Money {
  final int start;
  final int end;
  final String code;
  final double value;
  _Money(this.start, this.end, this.code, this.value);
}

RegExp _buildMoneyRegex() {
  final tokens = [..._curTokenList]..sort((a, b) => b.length.compareTo(a.length));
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

// -----------------------------------------------------------------------------
// DIRECTION
// -----------------------------------------------------------------------------

const List<String> _inflowWords = [
  'has been credited',
  'you have received',
  'payment received',
  'money received',
  'transfer received',
  'incoming transfer',
  'received from',
  'you received',
  'credit alert',
  'credited with',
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
  'inflow',
];

const List<String> _outflowWords = [
  'has been debited',
  'you have transferred',
  'you have sent',
  'has been sent',
  'bill payment',
  'airtime purchase',
  'transferred to',
  'card was used',
  'transfer to',
  'transfer of',
  'topped up',
  'top up of',
  'debit alert',
  'debited with',
  'payment of',
  'payment to',
  'payment for',
  'withdrawal',
  'transferred',
  'was sent',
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
  'bought',
  'spent',
  'sent',
  'paid',
  'trf',
  'pos ',
];

/// Short banking shorthand that must not match inside other words.
final RegExp _crShort = RegExp(r'\b(cr|credit)\b');
final RegExp _drShort = RegExp(r'\b(dr|debit)\b');

const List<String> _spamWords = [
  'do not share',
  'one time password',
  'verification code',
  'your otp',
  'otp is',
  'promo',
  'congratulations',
  'you have won',
  'apply now',
  'loan offer',
  'borrow up to',
  'qualify for a loan',
  'click here',
  'unsubscribe',
  'failed',
  'unsuccessful',
  'was not successful',
  'declined',
  'insufficient',
  'could not be completed',
];

class _Hit {
  final int index;
  final int length;
  const _Hit(this.index, this.length);
}

/// Earliest keyword wins; on a tie the longer phrase wins, so
/// "payment received" beats "payment".
_Hit? _bestHit(String body, List<String> words, RegExp? shorthand) {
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
  if (shorthand != null) {
    final m = shorthand.firstMatch(body);
    if (m != null && (best == null || m.start < best.index)) {
      best = _Hit(m.start, m.end - m.start);
    }
  }
  return best;
}

// -----------------------------------------------------------------------------
// PROVIDER MATCHING
// -----------------------------------------------------------------------------

class ProviderMatch {
  final String name;
  final int color;
  final String icon;
  final bool known;
  const ProviderMatch(this.name, this.color, this.icon, this.known);
}

ProviderMatch? matchProvider(String sender) {
  final s = sender.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  if (s.isEmpty) return null;
  for (final p in kProviders) {
    for (final t in p.tokens) {
      final tt = t.replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (tt.length >= 3 && s.contains(tt)) {
        return ProviderMatch(p.name, p.color, p.icon, true);
      }
    }
  }
  // Unknown alphabetic sender IDs still count — banks abroad, new fintechs.
  final isPhoneNumber = RegExp(r'^\+?\d{6,}$').hasMatch(sender.replaceAll(' ', ''));
  if (!isPhoneNumber && RegExp(r'[a-z]{3,}').hasMatch(s)) {
    final pretty = _prettifySender(sender);
    return ProviderMatch(pretty, colorFromName(pretty), 'wallet', false);
  }
  return null;
}

String _prettifySender(String s) {
  var t = s.replaceAll(RegExp(r'[_\-.]+'), ' ').trim();
  if (t.length > 22) t = t.substring(0, 22);
  if (t == t.toUpperCase() && t.length > 4) {
    t = t
        .split(' ')
        .map((w) => w.length <= 3
            ? w
            : w[0].toUpperCase() + w.substring(1).toLowerCase())
        .join(' ');
  }
  return t;
}

// -----------------------------------------------------------------------------
// WHO PAID WHO
// -----------------------------------------------------------------------------

const String _namePat = r"[A-Za-z][A-Za-z0-9&.,'\-/ ]{1,40}";

final RegExp _stopTail = RegExp(
  r'\s+(on|at|for|ref|reference|current|new|your|available|txn|trans|id|fee|'
  r'charge|balance|bal|avail|was|is|has|have|and|via|using|dated|successful|'
  r'successfully|acct|account|wallet|amount|amt|from|to|with|by|no|number)\b',
  caseSensitive: false,
);

const List<String> _nameNoise = [
  'you',
  'your',
  'my',
  'our',
  'your wallet',
  'your momo',
  'your mobile money',
  'your account',
  'account',
  'a/c',
  'the',
  'me',
  'us',
  'this',
  'be',
  'wallet',
  'mobile money',
  'momo',
  'complete',
  'confirm',
];

/// Labelled fields such as "Beneficiary: AMA SERWAA" or "Merchant - SHOPRITE".
String? _labelled(String text, List<String> labels) {
  for (final l in labels) {
    final re = RegExp(
      '(?:^|[.;|,\\n\\s])${RegExp.escape(l)}\\s*[:\\-]\\s*($_namePat)',
      caseSensitive: false,
    );
    final m = re.firstMatch(text);
    final v = _cleanName(m?.group(1));
    if (v != null) return v;
  }
  return null;
}

String? _firstMatch(String text, List<String> patterns) {
  for (final p in patterns) {
    final m = RegExp(p, caseSensitive: false).firstMatch(text);
    final v = _cleanName(m?.group(1));
    if (v != null) return v;
  }
  return null;
}

final RegExp _sentenceEnd = RegExp(r'[.;|]\s|\s[|]');
final RegExp _leadingRole = RegExp(
  r"^(agent|merchant|till|paybill|vendor|biller|mr|mrs|ms|the)\s+",
  caseSensitive: false,
);

String? _cleanName(String? input) {
  if (input == null) return null;
  var name = input;
  // drop a trailing phone number but keep the name in front of it
  name = name.replaceAll(RegExp(r'\+?\d[\d\s\-]{6,}\d'), ' ');
  // a full stop followed by a space ends the name, but NETFLIX.COM survives
  final period = _sentenceEnd.firstMatch(name);
  if (period != null) name = name.substring(0, period.start);
  name = name.replaceFirst(_leadingRole, '');
  final cut = _stopTail.firstMatch(name);
  if (cut != null) name = name.substring(0, cut.start);
  name = name.replaceAll(RegExp(r'[.,;:\-/]+$'), '').trim();
  name = name.replaceAll(RegExp(r'\s{2,}'), ' ');
  if (name.length < 3) return null;
  if (RegExp(r'^[\d\s\-+]+$').hasMatch(name)) return null;
  final parts = name.split(' ').where((w) => w.isNotEmpty).toList();
  if (parts.isEmpty) return null;
  if (parts.length > 5) name = parts.take(5).join(' ');
  if (_nameNoise.contains(name.toLowerCase())) return null;
  if (name == name.toUpperCase() && name.length > 4) {
    name = name
        .split(' ')
        .map((w) => w.length <= 3
            ? w
            : w[0].toUpperCase() + w.substring(1).toLowerCase())
        .join(' ');
  }
  return name;
}

class Parties {
  final String? from;
  final String? to;
  final String? phone;
  const Parties(this.from, this.to, this.phone);
}

/// Pulls both sides of the transfer out of the message when they are there,
/// so a record can say "Kwame Mensah → Ama Serwaa" rather than just one name.
Parties extractParties(String text) {
  String? from = _labelled(text, [
    'from',
    'sender',
    'sender name',
    'payer',
    'remitter',
    'received from',
    'depositor',
    'source',
  ]);
  String? to = _labelled(text, [
    'to',
    'recipient',
    'receiver',
    'beneficiary',
    'payee',
    'merchant',
    'vendor',
    'biller',
    'agent',
    'agent name',
    'till',
    'till number',
    'paybill',
    'business name',
    'destination',
    'desc',
    'description',
    'narration',
    'details',
  ]);

  from ??= _firstMatch(text, [
    'received\\s+from\\s+($_namePat)',
    'credited\\s+by\\s+($_namePat)',
    'transfer\\s+from\\s+($_namePat)',
    'payment\\s+from\\s+($_namePat)',
    '\\bfrom\\s+($_namePat)',
  ]);

  to ??= _firstMatch(text, [
    'sent\\s+to\\s+($_namePat)',
    'paid\\s+to\\s+($_namePat)',
    'payment\\s+to\\s+($_namePat)',
    'transferred\\s+to\\s+($_namePat)',
    'transfer\\s+to\\s+($_namePat)',
    'in\\s+favou?r\\s+of\\s+($_namePat)',
    '\\bto\\s+($_namePat)',
    '\\bat\\s+($_namePat)',
  ]);

  final phone = RegExp(r'(\+?\d[\d\s\-]{7,15}\d)').firstMatch(text)?.group(1);
  return Parties(from, to, phone?.replaceAll(RegExp(r'[\s\-]'), ''));
}

/// Bank and wallet reference numbers. The best duplicate-killer there is:
/// the same transaction always carries the same reference.
final List<RegExp> _refPatterns = [
  RegExp(
    r'(?:financial\s+transaction\s+id|transaction\s*(?:id|no|number|ref)|'
    r'txn\s*(?:id|no|ref)|trans\.?\s*id|receipt\s*(?:no|id)|'
    r'ref(?:erence)?(?:\s*(?:no|number|id))?)\s*[:.#\-]?\s*([A-Za-z0-9\-/]{4,24})',
    caseSensitive: false,
  ),
  RegExp(r'^([A-Z0-9]{8,12})\s+confirmed', caseSensitive: false),
];

String? extractReference(String text) {
  for (final re in _refPatterns) {
    final m = re.firstMatch(text);
    final v = m?.group(1)?.trim();
    if (v != null && v.length >= 4 && !RegExp(r'^[.\-/]+$').hasMatch(v)) {
      return v.toUpperCase();
    }
  }
  return null;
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

// -----------------------------------------------------------------------------
// SINGLE MESSAGE PARSE
// -----------------------------------------------------------------------------

/// Amounts written without any currency marker, e.g. "debited with 250.00".
final RegExp _bareAmount = RegExp(
  r'(?:amount|amt|with|of|for|by)\s*[:.]?\s*(\d[\d,]*(?:\.\d{1,2})?)',
  caseSensitive: false,
);

class ParsedSms {
  final String walletName;
  final int walletColor;
  final String walletIcon;
  final double? balance;
  final String? balanceCurrency;
  final Map<String, dynamic>? txn;

  const ParsedSms({
    required this.walletName,
    required this.walletColor,
    required this.walletIcon,
    this.balance,
    this.balanceCurrency,
    this.txn,
  });
}

final RegExp _balKw = RegExp(
  r'\b(bal(?:ance)?|avail(?:able)?|a/c bal|acc bal|current bal|new bal|wallet bal)',
  caseSensitive: false,
);

final RegExp _feeKw =
    RegExp(r'(fee|charge|e-?levy|levy|tax|commission|cost)', caseSensitive: false);

/// Reads one SMS. Returns null when the message is not about money.
/// Used both by the full inbox scan and by the live listener.
ParsedSms? parseMessage(
  String sender,
  String original,
  int ms, {
  String fallbackCurrency = 'GHS',
}) {
  if (original.trim().length < 10) return null;
  final body = original.toLowerCase();

  final prov = matchProvider(sender);
  if (prov == null) return null;

  var moneys = _findMoney(body);

  final inHit = _bestHit(body, _inflowWords, _crShort);
  final outHit = _bestHit(body, _outflowWords, _drShort);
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

  // Known bank, clear verb, but the amount carries no currency mark.
  if (moneys.isEmpty && prov.known && inflow != null) {
    final m = _bareAmount.firstMatch(body);
    if (m != null) {
      final v = _normalizeAmount(m.group(1)!);
      if (v != null) {
        moneys = [_Money(m.start, m.end, fallbackCurrency, v)];
      }
    }
  }
  if (moneys.isEmpty) return null;

  _Money? balance;
  for (final k in _balKw.allMatches(body)) {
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
  if (isSpam && bal == null) return null;
  if (inflow == null && bal == null) return null;

  double fee = 0;
  for (final mm in moneys) {
    if (bal != null && mm.start == bal.start) continue;
    final from = math.max(0, mm.start - 30);
    if (_feeKw.hasMatch(body.substring(from, mm.start))) fee += mm.value;
  }

  _Money? amount;
  for (final mm in moneys) {
    if (bal != null && mm.start == bal.start) continue;
    final from = math.max(0, mm.start - 30);
    if (_feeKw.hasMatch(body.substring(from, mm.start))) continue;
    amount = mm;
    break;
  }
  final amt = amount ??
      moneys.firstWhere(
        (x) => bal == null || x.start != bal.start,
        orElse: () => moneys.first,
      );

  if (inflow == null || isSpam) {
    return ParsedSms(
      walletName: prov.name,
      walletColor: prov.color,
      walletIcon: prov.icon,
      balance: bal?.value,
      balanceCurrency: bal?.code,
    );
  }

  final parties = extractParties(original);
  final who = inflow ? (parties.from ?? parties.to) : (parties.to ?? parties.from);
  final category = _classify(body, inflow, who ?? parties.to);
  final ref = extractReference(original);

  return ParsedSms(
    walletName: prov.name,
    walletColor: prov.color,
    walletIcon: prov.icon,
    balance: bal?.value,
    balanceCurrency: bal?.code,
    txn: {
      'w': prov.name,
      'n': who,
      'p': parties.from,
      'q': parties.to,
      'h': parties.phone,
      'x': ref,
      'a': amt.value,
      'c': amt.code,
      'd': ms,
      'i': inflow,
      'g': category,
      'f': fee,
      'b': bal?.value,
      'r': original.length > 300 ? original.substring(0, 300) : original,
    },
  );
}

// -----------------------------------------------------------------------------
// BULK PARSE (runs in a background isolate via compute)
// -----------------------------------------------------------------------------

/// Top-level so it can run inside an isolate. Takes and returns JSON strings.
String parseSmsPayload(String payload) {
  final data = jsonDecode(payload) as Map<String, dynamic>;
  final list = (data['messages'] as List).cast<Map<String, dynamic>>();
  final fallback = (data['currency'] as String?) ?? 'GHS';

  list.sort((a, b) => (b['d'] as int).compareTo(a['d'] as int));

  final wallets = <String, Map<String, dynamic>>{};
  final txns = <Map<String, dynamic>>[];

  for (final m in list) {
    final parsed = parseMessage(
      (m['a'] as String?) ?? '',
      (m['b'] as String?) ?? '',
      m['d'] as int,
      fallbackCurrency: fallback,
    );
    if (parsed == null) continue;

    final w = wallets.putIfAbsent(
      parsed.walletName,
      () => {
        'name': parsed.walletName,
        'color': parsed.walletColor,
        'icon': parsed.walletIcon,
        'balance': null,
        'currency': parsed.balanceCurrency ??
            (parsed.txn?['c'] as String?) ??
            fallback,
        'balanceAt': null,
      },
    );

    // messages arrive newest first, so the first balance we meet is the latest
    if (parsed.balance != null && w['balance'] == null) {
      w['balance'] = parsed.balance;
      w['currency'] = parsed.balanceCurrency;
      w['balanceAt'] = m['d'];
    }

    if (parsed.txn != null) txns.add(parsed.txn!);
  }

  final used = txns.map((t) => t['w'] as String).toSet();
  wallets.removeWhere((k, v) => v['balance'] == null && !used.contains(k));

  return jsonEncode({'wallets': wallets, 'txns': txns});
}

// =============================================================================
// LEDGER ENGINE
// =============================================================================

/// Pure ledger reconciliation logic. No Flutter or platform dependencies, so it
/// can be tested quickly and reused by the SMS scan, the live listener, and any
/// manual entry flow.
///
/// Record shape (all optional except amount, currency, direction and date):
///   w  wallet name          a  amount            c  currency code
///   d  epoch millis         i  inflow (bool)     g  category
///   n  counterparty         p  payer            q  payee
///   h  phone number         x  bank reference    f  fee
///   b  balance after        r  raw message text
class LedgerEngine {
  const LedgerEngine();

  /// Two records this far apart in time can still be the same transaction.
  /// Broadcast time and inbox time drift by a second or two; a bank sending a
  /// confirmation after the alert can drift by a minute.
  static const int matchWindowMs = 90 * 1000;

  // ---------------------------------------------------------------------------
  // MERGING
  // ---------------------------------------------------------------------------

  /// Folds [incoming] into [existing], combining duplicates rather than
  /// discarding them, and returns a fresh list sorted newest first.
  List<Map<String, dynamic>> merge(
    Iterable<Map<String, dynamic>> existing,
    Iterable<Map<String, dynamic>> incoming,
  ) {
    final records = <Map<String, dynamic>>[];
    final index = _Index();

    for (final source in [existing, incoming]) {
      for (final raw in source) {
        final record = Map<String, dynamic>.from(raw);
        if (!_isUsable(record)) continue;
        final twin = index.findDuplicate(record);
        if (twin != null) {
          _absorb(twin, record);
          continue;
        }
        records.add(record);
        index.add(record);
      }
    }

    records.sort((a, b) => _date(b).compareTo(_date(a)));
    return records;
  }

  /// Inserts one record into an already sorted (newest first) ledger.
  /// Only the records inside the match window are inspected, so this stays
  /// cheap enough to run on every incoming SMS.
  ///
  /// Returns true when the ledger actually gained a new row.
  bool insert(List<Map<String, dynamic>> ledger, Map<String, dynamic> incoming) {
    final record = Map<String, dynamic>.from(incoming);
    if (!_isUsable(record)) return false;
    final at = _date(record);

    var i = _firstIndexAtOrBelow(ledger, at + matchWindowMs);
    while (i < ledger.length && _date(ledger[i]) >= at - matchWindowMs) {
      if (isSameTransaction(ledger[i], record)) {
        _absorb(ledger[i], record);
        return false;
      }
      i++;
    }

    // A reference number is authoritative, so check the whole ledger for one.
    final ref = _ref(record);
    if (ref != null) {
      for (final other in ledger) {
        if (_ref(other) == ref && _wallet(other) == _wallet(record)) {
          _absorb(other, record);
          return false;
        }
      }
    }

    ledger.insert(_firstIndexAtOrBelow(ledger, at), record);
    return true;
  }

  /// Binary search over a date-descending list.
  int _firstIndexAtOrBelow(List<Map<String, dynamic>> ledger, int target) {
    var low = 0;
    var high = ledger.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (_date(ledger[mid]) > target) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  // ---------------------------------------------------------------------------
  // IDENTITY
  // ---------------------------------------------------------------------------

  /// Deliberately conservative: when the evidence is thin the two records are
  /// treated as different transactions, because dropping a real payment is a
  /// worse failure than showing a duplicate.
  static bool isSameTransaction(
    Map<String, dynamic> first,
    Map<String, dynamic> second,
  ) {
    if (first['i'] != second['i']) return false;
    if (first['c'] != second['c']) return false;
    if (_cents(first) != _cents(second)) return false;

    final walletA = _wallet(first);
    final walletB = _wallet(second);
    if (walletA != null && walletB != null && walletA != walletB) return false;

    // Bank references settle it either way.
    final refA = _ref(first);
    final refB = _ref(second);
    if (refA != null && refB != null) return refA == refB;

    if ((_date(first) - _date(second)).abs() > matchWindowMs) return false;

    final textA = _raw(first);
    final textB = _raw(second);
    if (textA.isNotEmpty && _fingerprint(textA) == _fingerprint(textB)) {
      return true;
    }

    final payeeA = _party(first);
    final payeeB = _party(second);
    if (payeeA != null && payeeA == payeeB && first['g'] == second['g']) {
      return true;
    }
    return false;
  }

  /// A key that survives re-scans, so the UI can hold on to a row.
  String stableId(Map<String, dynamic> record) {
    final ref = _ref(record);
    final wallet = _wallet(record) ?? '?';
    if (ref != null) return '$wallet#$ref';
    final seed = '${_cents(record)}|${record['c']}|${record['i']}'
        '|${_date(record) ~/ 1000}|${_fingerprint(_raw(record))}';
    return '$wallet#${_hash(seed)}';
  }

  String fingerprint(String text) => _fingerprint(text);

  // ---------------------------------------------------------------------------
  // QUALITY
  // ---------------------------------------------------------------------------

  String? explainAmbiguity(Map<String, dynamic> record) {
    final raw = (record['r'] as String?)?.trim() ?? '';
    final amount = (record['a'] as num?)?.toDouble();
    final direction = record['i'];
    if (raw.isEmpty) return 'Missing source message';
    if (amount == null || amount <= 0) return 'Invalid transaction amount';
    if (direction is! bool) return 'Unknown transaction direction';
    if (_party(record) == null && _ref(record) == null) {
      return 'No name or reference in the alert';
    }
    return null;
  }

  /// Rough measure of how much of the message was understood, 0 to 1.
  double confidence(Map<String, dynamic> record) {
    var score = 0.0;
    if ((record['r'] as String?)?.trim().isNotEmpty ?? false) score += 0.15;
    if (_ref(record) != null) score += 0.25;
    if (_party(record) != null) score += 0.2;
    if (_text(record['p']) != null && _text(record['q']) != null) score += 0.1;
    if (record['b'] is num) score += 0.15;
    if (record['g'] is String &&
        record['g'] != 'Transfer' &&
        record['g'] != 'Other') {
      score += 0.1;
    }
    if (record['i'] is bool) score += 0.05;
    return math.min(score, 1.0);
  }

  // ---------------------------------------------------------------------------
  // INTERNALS
  // ---------------------------------------------------------------------------

  static bool _isUsable(Map<String, dynamic> record) {
    final amount = (record['a'] as num?)?.toDouble();
    return amount != null && amount > 0 && record['i'] is bool;
  }

  /// Keeps whichever version of each field carries more information.
  static void _absorb(Map<String, dynamic> keep, Map<String, dynamic> other) {
    for (final key in const ['n', 'p', 'q', 'h', 'x', 'w', 'c']) {
      if (_text(keep[key]) == null && _text(other[key]) != null) {
        keep[key] = other[key];
      }
    }
    final keepRaw = _raw(keep);
    final otherRaw = _raw(other);
    if (otherRaw.length > keepRaw.length) keep['r'] = otherRaw;

    if (keep['b'] is! num && other['b'] is num) keep['b'] = other['b'];

    final keepFee = (keep['f'] as num?)?.toDouble() ?? 0;
    final otherFee = (other['f'] as num?)?.toDouble() ?? 0;
    if (otherFee > keepFee) keep['f'] = otherFee;

    final vague = keep['g'] == null || keep['g'] == 'Transfer' || keep['g'] == 'Other';
    final otherIsSpecific =
        other['g'] is String && other['g'] != 'Transfer' && other['g'] != 'Other';
    if (vague && otherIsSpecific) keep['g'] = other['g'];

    // the earlier timestamp is the one the bank actually stamped
    if (_date(other) > 0 && _date(other) < _date(keep)) keep['d'] = other['d'];
  }

  static String? _wallet(Map<String, dynamic> record) => _text(record['w']);

  static String? _ref(Map<String, dynamic> record) {
    final v = _text(record['x']);
    return v?.toUpperCase();
  }

  /// The counterparty, whichever field it landed in.
  static String? _party(Map<String, dynamic> record) {
    final v = _text(record['n']) ?? _text(record['q']) ?? _text(record['p']);
    return v?.toLowerCase();
  }

  static String? _text(Object? value) {
    if (value is! String) return null;
    final t = value.trim();
    return t.isEmpty ? null : t;
  }

  static String _raw(Map<String, dynamic> record) =>
      (record['r'] as String?)?.trim() ?? '';

  static int _date(Map<String, dynamic> record) => record['d'] as int? ?? 0;

  /// Compared in whole cents so 10.0 and 10.001 never disagree.
  static int? _cents(Map<String, dynamic> record) {
    final v = (record['a'] as num?)?.toDouble();
    return v == null ? null : (v * 100).round();
  }

  static String _fingerprint(String text) {
    return text
        .toLowerCase()
        .replaceAll(RegExp(r'\d+'), '#')
        .replaceAll(RegExp(r'[^a-z#]+'), ' ')
        .trim();
  }

  static String _hash(String text) {
    var h = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      h ^= unit;
      h = (h * 0x01000193) & 0x7FFFFFFF;
    }
    return h.toRadixString(36);
  }
}

/// Multi-key lookup so a duplicate is found without scanning the whole ledger.
class _Index {
  final Map<String, List<Map<String, dynamic>>> _buckets = {};

  void add(Map<String, dynamic> record) {
    for (final key in _keysFor(record)) {
      _buckets.putIfAbsent(key, () => []).add(record);
    }
  }

  Map<String, dynamic>? findDuplicate(Map<String, dynamic> record) {
    final checked = <Map<String, dynamic>>{};
    for (final key in _keysFor(record)) {
      for (final candidate in _buckets[key] ?? const <Map<String, dynamic>>[]) {
        if (!checked.add(candidate)) continue;
        if (LedgerEngine.isSameTransaction(candidate, record)) return candidate;
      }
    }
    return null;
  }

  List<String> _keysFor(Map<String, dynamic> record) {
    final wallet = LedgerEngine._wallet(record) ?? '?';
    final money =
        '${LedgerEngine._cents(record)}|${record['c']}|${record['i']}';
    final keys = <String>[
      'text|$wallet|$money|${LedgerEngine._fingerprint(LedgerEngine._raw(record))}',
    ];
    final ref = LedgerEngine._ref(record);
    if (ref != null) keys.add('ref|$wallet|$ref');
    final party = LedgerEngine._party(record);
    if (party != null) keys.add('party|$wallet|$money|$party|${record['g']}');
    return keys;
  }
}

const ledgerEngine = LedgerEngine();

// =============================================================================
// SMS SERVICE
// =============================================================================

const String kPendingSmsKey = 'pending_sms_v1';

/// A message stripped down to the three things the parser needs.
class RawSms {
  final String address;
  final String body;
  final int date;
  const RawSms(this.address, this.body, this.date);

  Map<String, dynamic> toJson() => {'a': address, 'b': body, 'd': date};

  static RawSms fromJson(Map<String, dynamic> j) => RawSms(
        (j['a'] as String?) ?? '',
        (j['b'] as String?) ?? '',
        (j['d'] as int?) ?? DateTime.now().millisecondsSinceEpoch,
      );

  static RawSms fromMessage(SmsMessage m) => RawSms(
        m.address ?? '',
        m.body ?? '',
        m.date ?? DateTime.now().millisecondsSinceEpoch,
      );
}

/// Runs in its own isolate when a message lands while the app is closed.
/// Keep it tiny: Android kills slow background work. All it does is park the
/// message where the app can pick it up the moment it opens.
@pragma('vm:entry-point')
Future<void> zappBackgroundSms(SmsMessage message) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final queue = prefs.getStringList(kPendingSmsKey) ?? <String>[];
    queue.add(jsonEncode(RawSms.fromMessage(message).toJson()));
    if (queue.length > 300) {
      queue.removeRange(0, queue.length - 300);
    }
    await prefs.setStringList(kPendingSmsKey, queue);
  } catch (_) {
    // Never let a background failure crash the receiver.
  }
}

class SmsService {
  final Telephony _telephony = Telephony.instance;
  bool _listening = false;

  bool get listening => _listening;

  Future<bool> hasPermission() async =>
      (await Permission.sms.status).isGranted;

  Future<bool> requestPermission() async {
    final status = await Permission.sms.request();
    return status.isGranted;
  }

  Future<bool> permanentlyDenied() async =>
      (await Permission.sms.status).isPermanentlyDenied;

  /// Reads the inbox. With [sinceMs] the query is pushed down to the SMS
  /// database, so a routine refresh touches a handful of rows instead of
  /// thousands — this is what makes the resume-time sync feel instant.
  Future<List<RawSms>> inbox({int? sinceMs, int limit = 5000}) async {
    List<SmsMessage> messages;
    try {
      messages = await _telephony.getInboxSms(
        columns: const [SmsColumn.ADDRESS, SmsColumn.BODY, SmsColumn.DATE],
        filter: sinceMs == null || sinceMs <= 0
            ? null
            : SmsFilter.where(SmsColumn.DATE).greaterThan('$sinceMs'),
        sortOrder: [OrderBy(SmsColumn.DATE, sort: Sort.DESC)],
      );
    } catch (_) {
      // If the filtered query is rejected by the device, fall back to a plain
      // read and filter in Dart.
      messages = await _telephony.getInboxSms(
        columns: const [SmsColumn.ADDRESS, SmsColumn.BODY, SmsColumn.DATE],
        sortOrder: [OrderBy(SmsColumn.DATE, sort: Sort.DESC)],
      );
      if (sinceMs != null && sinceMs > 0) {
        messages =
            messages.where((m) => (m.date ?? 0) > sinceMs).toList(growable: false);
      }
    }

    final out = <RawSms>[];
    for (final m in messages) {
      if (out.length >= limit) break;
      final body = m.body;
      if (body == null || body.isEmpty) continue;
      out.add(RawSms.fromMessage(m));
    }
    return out;
  }

  /// Starts the broadcast receiver. [onMessage] fires the instant a message
  /// arrives while the app is open.
  void listen(void Function(RawSms) onMessage) {
    if (_listening) return;
    void handle(SmsMessage m) {
      if ((m.body ?? '').isEmpty) return;
      onMessage(RawSms.fromMessage(m));
    }

    try {
      _telephony.listenIncomingSms(
        onNewMessage: handle,
        onBackgroundMessage: zappBackgroundSms,
      );
      _listening = true;
    } catch (_) {
      // Background registration can fail on some ROMs. Foreground still works.
      try {
        _telephony.listenIncomingSms(
          onNewMessage: handle,
          listenInBackground: false,
        );
        _listening = true;
      } catch (_) {
        _listening = false;
      }
    }
  }

  /// Picks up anything the background handler parked while the app was closed.
  Future<List<RawSms>> drainPending(SharedPreferences prefs) async {
    await prefs.reload();
    final queue = prefs.getStringList(kPendingSmsKey) ?? const <String>[];
    if (queue.isEmpty) return const [];
    await prefs.remove(kPendingSmsKey);
    final out = <RawSms>[];
    for (final entry in queue) {
      try {
        out.add(RawSms.fromJson(jsonDecode(entry) as Map<String, dynamic>));
      } catch (_) {
        // skip anything malformed
      }
    }
    return out;
  }
}