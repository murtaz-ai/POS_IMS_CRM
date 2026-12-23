import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/auth_service.dart';
import '../../domain/services/expense_service.dart';
import '../../domain/services/settings_service.dart';

class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  Future<void> _openAddExpenseDialog() async {
    final svc = ref.read(expenseServiceProvider);
    final categories = svc.listCategories();
    var catId = categories.first.id;
    var method = 'cash';
    final descCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Record Business Expense'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(error!, style: const TextStyle(color: AppTheme.danger)),
                  ),
                DropdownButtonFormField<int>(
                  initialValue: catId,
                  decoration: const InputDecoration(labelText: 'Expense Category'),
                  items: categories
                      .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                      .toList(),
                  onChanged: (v) => setDlg(() => catId = v ?? catId),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: 'Description *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  decoration: const InputDecoration(labelText: 'Amount *'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(labelText: 'Payment Method'),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    DropdownMenuItem(value: 'bank', child: Text('Bank')),
                    DropdownMenuItem(value: 'card', child: Text('Card')),
                    DropdownMenuItem(value: 'wallet', child: Text('Wallet')),
                  ],
                  onChanged: (v) => setDlg(() => method = v ?? 'cash'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: refCtrl,
                  decoration: const InputDecoration(labelText: 'Reference #'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                try {
                  svc.addExpense(
                    categoryId: catId,
                    description: descCtrl.text,
                    amount: Money.parse(amountCtrl.text),
                    expenseDate: DateTime.now(),
                    paymentMethod: method,
                    referenceNo: refCtrl.text,
                    userId: ref.read(authControllerProvider)?.id,
                  );
                  Navigator.of(ctx).pop();
                  setState(() {});
                } on AppException catch (e) {
                  setDlg(() => error = e.message);
                } on FormatException catch (e) {
                  setDlg(() => error = e.message);
                }
              },
              child: const Text('Save Expense'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final expenses = ref.watch(expenseServiceProvider).listExpenses();
    final sym = ref.watch(settingsServiceProvider).currencySymbol;
    final total = expenses.fold(Money.zero, (s, e) => s + e.amount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Expenses Management',
          subtitle: 'Total Recorded Expenses: ${total.format(symbol: sym)}',
          actions: [
            ElevatedButton.icon(
              onPressed: _openAddExpenseDialog,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Expense'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Card(
            child: expenses.isEmpty
                ? const EmptyStateCard(
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'No Expenses Recorded',
                    message: 'Track rent, utilities, salaries, and operating costs here.',
                  )
                : SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Expense #')),
                        DataColumn(label: Text('Category')),
                        DataColumn(label: Text('Description')),
                        DataColumn(label: Text('Amount')),
                        DataColumn(label: Text('Method')),
                        DataColumn(label: Text('Date')),
                      ],
                      rows: expenses
                          .map(
                            (e) => DataRow(
                              cells: [
                                DataCell(Text(e.expenseNumber)),
                                DataCell(Text(e.categoryName)),
                                DataCell(Text(e.description)),
                                DataCell(Text(e.amount.format(symbol: sym))),
                                DataCell(Text(e.paymentMethod.toUpperCase())),
                                DataCell(Text(e.expenseDate.substring(0, 10))),
                              ],
                            ),
                          )
                          .toList(),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
