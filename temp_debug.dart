import 'package:flutter/foundation.dart';
import 'package:zapp/ask_zapp_service.dart';

Future<void> debugAskZapp() async {
  final now = DateTime.now();
  final transactions = [
    AskZappTransaction(
      amount: 40.00,
      inflow: false,
      description: 'Groceries',
      date: now,
      category: 'Food',
    ),
    AskZappTransaction(
      amount: 25.00,
      inflow: false,
      description: 'Groceries',
      date: now.add(const Duration(days: -30)),
      category: 'Food',
    ),
    AskZappTransaction(
      amount: 80.00,
      inflow: false,
      description: 'Dinner',
      date: now,
      category: 'Food',
    ),
  ];

  final response = await const AskZappService().ask(
    'compare my spending this month to last month',
    transactions: transactions,
  );

  debugPrint(response.answer);
  debugPrint(response.intent.toString());
}
