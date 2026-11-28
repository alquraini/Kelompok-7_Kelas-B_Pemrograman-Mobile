import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../providers/app_routes.dart';
import '../services/preferences_service.dart';
import '../services/sync_service.dart';
import '../widgets/exchange_rate_card.dart';

class CreateBillScreen extends StatefulWidget {
  const CreateBillScreen({super.key});

  @override
  State<CreateBillScreen> createState() => _CreateBillScreenState();
}

class _CreateBillScreenState extends State<CreateBillScreen> {
  String _baseCurrency = 'USD';
  String _targetCurrency = 'IDR';
  bool _isLoadingPrefs = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadCurrencies();
  }

  Future<void> _loadCurrencies() async {
    final base = await PreferencesService.instance.getBaseCurrency();
    final target = await PreferencesService.instance.getTargetCurrency();
    if (!mounted) return;
    setState(() {
      _baseCurrency = base;
      _targetCurrency = target;
      _isLoadingPrefs = false;
    });
  }

  Future<void> _saveAndOpenDetail() async {
    if (_isSaving) return;

    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null || currentUser.uid.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Silakan login terlebih dahulu sebelum membuat tagihan.'),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    final uid = currentUser.uid;
    final billId = DateTime.now().millisecondsSinceEpoch.toString();
    final nowIso = DateTime.now().toIso8601String();
    final activeBase = await PreferencesService.instance.getBaseCurrency();
    final activeTarget = await PreferencesService.instance.getTargetCurrency();

    final billData = <String, dynamic>{
      'id': billId,
      'userId': uid,
      'title': 'Tagihan #${billId.substring(billId.length - 4)}',
      'baseCurrency': activeBase,
      'targetCurrency': activeTarget,
      'amount': 100.0,
      'createdAt': nowIso,
      'updatedAt': nowIso,
    };

    try {
      await SyncService().saveBillLocalFirst(billData, userId: uid);

      if (!mounted) return;
      Navigator.pushReplacementNamed(
        context,
        AppRoutes.billDetail,
        arguments: billId,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menyimpan tagihan: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Buat Tagihan Baru')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: _isLoadingPrefs
            ? const Center(child: CircularProgressIndicator())
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ExchangeRateCard(
                    key: ValueKey('$_baseCurrency-$_targetCurrency'),
                    initialBaseCurrency: _baseCurrency,
                    targetCurrency: _targetCurrency,
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: _isSaving ? null : _saveAndOpenDetail,
                    child: Text(
                      _isSaving ? 'Menyimpan...' : 'Simpan & Lihat Detail',
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}