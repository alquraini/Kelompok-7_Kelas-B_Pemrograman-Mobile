import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_routes.dart';
import '../providers/auth_provider.dart';
import '../services/preferences_service.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const List<String> _currencies = ['USD', 'SGD', 'EUR', 'JPY'];
  String _selectedCurrency = 'USD';

  @override
  void initState() {
    super.initState();
    _loadCurrency();
  }

  Future<void> _loadCurrency() async {
    final saved = await PreferencesService.instance.getBaseCurrency();
    if (!mounted) return;
    setState(() {
      _selectedCurrency = _currencies.contains(saved) ? saved : 'USD';
    });
  }

  Future<void> _onCurrencyChanged(String? value) async {
    if (value == null) return;
    setState(() => _selectedCurrency = value);
    await PreferencesService.instance.setBaseCurrency(value);
  }

  Future<void> _logout() async {
    final auth = context.read<AuthProvider>();
    final navigator = Navigator.of(context);
    await auth.logout();
    if (!mounted) return;
    navigator.pushNamedAndRemoveUntil(AppRoutes.login, (route) => false);
  }

  @override
  Widget build(BuildContext context) {
    final email = context.watch<AuthProvider>().userEmail ?? '-';

    return Scaffold(
      appBar: AppBar(title: const Text('Profil Pengguna')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Email: $email'),
            const SizedBox(height: 20),
            DropdownButtonFormField<String>(
              initialValue: _selectedCurrency,
              decoration: const InputDecoration(
                labelText: 'Base Currency',
                border: OutlineInputBorder(),
              ),
              items: _currencies
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: _onCurrencyChanged,
            ),
            const Spacer(),
            ElevatedButton(
              onPressed: _logout,
              child: const Text('Logout'),
            ),
          ],
        ),
      ),
    );
  }
}