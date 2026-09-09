// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:zapp/main.dart';
import 'package:zapp/ledger/ledger_engine.dart'
  show LedgerEngine, ledgerEngine;
import 'package:zapp/ledger/ledger_engine.dart' as ledger;

void main() {
  test('budgets load without an SMS cache', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final original = FinanceStore(prefs);
    final budget = BudgetPlan(
      id: 'plan-1',
      name: 'Weekend groceries',
      currency: 'GHS',
      createdAt: DateTime(2026, 1, 1),
    );
    original.addBudget(budget);

    final restored = FinanceStore(prefs)..loadCache();
    expect(restored.budgets.single.name, 'Weekend groceries');
  });

  test('transaction search text includes payee and date formats', () {
    final txn = Txn(
      wallet: 'MTN MoMo',
      who: 'Acme Data Vendor',
      amount: 25,
      currency: 'GHS',
      date: DateTime(2026, 9, 9),
      inflow: false,
      category: 'Airtime & Data',
      fee: 0,
      balanceAfter: null,
      raw: 'Payment for data to Acme Data Vendor',
    );

    expect(txn.searchText, contains('acme data vendor'));
    expect(txn.searchText, contains('2026-09-09'));
    expect(txn.searchText, contains('september 2026'));
  });

  test('balance-changing alert without direction still enters ledger', () {
    final parsed = parseSmsPayload(
      jsonEncode({
        'messages': [
          {
            'a': 'MTN',
            'b': 'Transaction of GHS 25.00. New balance GHS 100.00.',
            'd': DateTime(2026, 9, 9).millisecondsSinceEpoch,
          },
        ],
      }),
    );

    final data = jsonDecode(parsed) as Map<String, dynamic>;
    final txns = data['txns'] as List<dynamic>;
    expect(txns, hasLength(1));
    expect((txns.single as Map<String, dynamic>)['a'], 25.0);
  });

  test('specialized parser records an unmarked debit amount', () {
    final parsed = ledger.parseSmsPayload(
      jsonEncode({
        'messages': [
          {
            'a': 'MTN',
            'b': 'Your account was debited with 15.00. New balance GHS 85.00. Transaction ID TXN12345.',
            'd': DateTime(2026, 9, 9).millisecondsSinceEpoch,
          },
        ],
      }),
    );

    final data = jsonDecode(parsed) as Map<String, dynamic>;
    expect(data['txns'] as List<dynamic>, hasLength(1));
  });

  test('same payment across account alerts is recorded once', () {
    final parsed = parseSmsPayload(
      jsonEncode({
        'messages': [
          {
            'a': 'MTN',
            'b': 'Payment of GHS 25.00 to Acme Data. New balance GHS 100.00.',
            'd': DateTime(2026, 9, 9, 10).millisecondsSinceEpoch,
          },
          {
            'a': 'MTN',
            'b': 'Payment of GHS 25.00 to Acme Data. New balance GHS 200.00.',
            'd': DateTime(2026, 9, 9, 10, 1).millisecondsSinceEpoch,
          },
        ],
      }),
    );

    final data = jsonDecode(parsed) as Map<String, dynamic>;
    expect(data['txns'] as List<dynamic>, hasLength(1));
  });

  test('ledger engine preserves distinct same-value payments', () {
    final first = {
      'a': 25.0,
      'c': 'GHS',
      'i': false,
      'd': DateTime(2026, 9, 9, 10).millisecondsSinceEpoch,
      'n': 'Acme Data',
      'g': 'Airtime & Data',
      'r': 'Payment of GHS 25.00 to Acme Data',
    };
    final second = {
      ...first,
      'd': DateTime(2026, 9, 9, 14).millisecondsSinceEpoch,
      'r': 'Payment of GHS 25.00 to Acme Data later',
    };

    expect(ledgerEngine.merge(const [], [first, second]), hasLength(2));
    expect(ledgerEngine.confidence(first), closeTo(0.5, 0.0000001));
  });

  testWidgets('app builds with the finance home shell', (tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = Settings(prefs)..load();
    final store = FinanceStore(prefs)..loadCache();

    await tester.pumpWidget(ZApp(settings: settings, store: store));

    expect(find.byType(MaterialApp), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('money tab shows the zApp logo in the header', (tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = Settings(prefs)..load();
    final store = FinanceStore(prefs)..loadCache();

    await tester.pumpWidget(ZApp(settings: settings, store: store));
    await tester.pump();

    expect(find.bySemanticsLabel('zApp logo'), findsOneWidget);
  });
}
