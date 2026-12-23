import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/auth_service.dart';
import '../../domain/services/settings_service.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final TextEditingController _bizNameCtrl;
  late final TextEditingController _bizAddrCtrl;
  late final TextEditingController _bizPhoneCtrl;
  late final TextEditingController _currencySymCtrl;
  late final TextEditingController _invPrefixCtrl;
  late final TextEditingController _footerCtrl;
  late final TextEditingController _timeoutCtrl;

  String _costingMethod = 'wac';
  bool _allowNegStock = false;
  String _creditMode = 'warn';

  final _curPassCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final cfg = ref.read(settingsServiceProvider).getAll();
    _bizNameCtrl = TextEditingController(text: cfg['business_name'] ?? '');
    _bizAddrCtrl = TextEditingController(text: cfg['business_address'] ?? '');
    _bizPhoneCtrl = TextEditingController(text: cfg['business_phone'] ?? '');
    _currencySymCtrl = TextEditingController(text: cfg['currency_symbol'] ?? 'Rs.');
    _invPrefixCtrl = TextEditingController(text: cfg['invoice_prefix'] ?? 'INV-');
    _footerCtrl = TextEditingController(text: cfg['receipt_footer'] ?? '');
    _timeoutCtrl = TextEditingController(text: cfg['session_timeout_minutes'] ?? '30');
    _costingMethod = cfg['costing_method'] ?? 'wac';
    _allowNegStock = (cfg['allow_negative_stock'] ?? 'false') == 'true';
    _creditMode = cfg['credit_limit_mode'] ?? 'warn';
  }

  @override
  void dispose() {
    _bizNameCtrl.dispose();
    _bizAddrCtrl.dispose();
    _bizPhoneCtrl.dispose();
    _currencySymCtrl.dispose();
    _invPrefixCtrl.dispose();
    _footerCtrl.dispose();
    _timeoutCtrl.dispose();
    _curPassCtrl.dispose();
    _newPassCtrl.dispose();
    super.dispose();
  }

  void _saveSettings() {
    final user = ref.read(authControllerProvider);
    ref.read(settingsServiceProvider).updateMany({
      'business_name': _bizNameCtrl.text.trim(),
      'business_address': _bizAddrCtrl.text.trim(),
      'business_phone': _bizPhoneCtrl.text.trim(),
      'currency_symbol': _currencySymCtrl.text.trim(),
      'invoice_prefix': _invPrefixCtrl.text.trim(),
      'receipt_footer': _footerCtrl.text.trim(),
      'session_timeout_minutes': _timeoutCtrl.text.trim(),
      'costing_method': _costingMethod,
      'allow_negative_stock': _allowNegStock ? 'true' : 'false',
      'credit_limit_mode': _creditMode,
    }, userId: user?.id);
    showAppSnack(context, 'System settings saved.');
  }

  void _changePassword() {
    final user = ref.read(authControllerProvider);
    if (user == null) return;
    try {
      ref.read(authServiceProvider).changePassword(
            userId: user.id,
            currentPassword: _curPassCtrl.text,
            newPassword: _newPassCtrl.text,
          );
      _curPassCtrl.clear();
      _newPassCtrl.clear();
      showAppSnack(context, 'Administrator password updated.');
    } on AppException catch (e) {
      showAppSnack(context, e.message, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: 'System Settings & Security',
            subtitle: 'Configure business profile, currency, costing, and administrator credentials',
            actions: [
              ElevatedButton.icon(
                onPressed: _saveSettings,
                icon: const Icon(Icons.save_rounded, size: 17),
                label: const Text('Save Settings'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Business & POS Configuration',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _bizNameCtrl,
                          decoration: const InputDecoration(labelText: 'Business Name'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _bizAddrCtrl,
                          decoration: const InputDecoration(labelText: 'Address'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _bizPhoneCtrl,
                          decoration: const InputDecoration(labelText: 'Phone'),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _currencySymCtrl,
                                decoration: const InputDecoration(labelText: 'Currency Symbol'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: _invPrefixCtrl,
                                decoration: const InputDecoration(labelText: 'Invoice Prefix'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          initialValue: _costingMethod,
                          decoration: const InputDecoration(labelText: 'Inventory Costing Method'),
                          items: const [
                            DropdownMenuItem(value: 'wac', child: Text('Weighted Average Cost (WAC)')),
                            DropdownMenuItem(value: 'last', child: Text('Last Purchase Cost')),
                          ],
                          onChanged: (v) => setState(() => _costingMethod = v ?? 'wac'),
                        ),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          initialValue: _creditMode,
                          decoration: const InputDecoration(labelText: 'Credit Limit Enforcement'),
                          items: const [
                            DropdownMenuItem(value: 'warn', child: Text('Warn & Allow Override')),
                            DropdownMenuItem(value: 'block', child: Text('Hard Block')),
                          ],
                          onChanged: (v) => setState(() => _creditMode = v ?? 'warn'),
                        ),
                        const SizedBox(height: 8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Allow Negative Stock at POS'),
                          value: _allowNegStock,
                          onChanged: (v) => setState(() => _allowNegStock = v),
                        ),
                        TextField(
                          controller: _footerCtrl,
                          decoration: const InputDecoration(labelText: 'Receipt Footer Message'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _timeoutCtrl,
                          decoration: const InputDecoration(labelText: 'Session Idle Timeout (minutes)'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'User Profile & Security',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _curPassCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(labelText: 'Current Password'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _newPassCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(labelText: 'New Password (min 6 chars)'),
                        ),
                        const SizedBox(height: 14),
                        ElevatedButton.icon(
                          onPressed: _changePassword,
                          icon: const Icon(Icons.lock_reset_rounded, size: 18),
                          label: const Text('Update Password'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
