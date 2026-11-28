import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/bill_model.dart';
import '../providers/app_routes.dart';
import '../providers/auth_provider.dart';
import '../providers/split_bill_provider.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Future<void> _refreshBills() async {
    await context.read<SplitBillProvider>().loadBillsWithSync(
          fromMap: BillModel.fromJson,
        );
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      _refreshBills();
    });
  }

  Future<void> _logout() async {
    final auth = context.read<AuthProvider>();
    final navigator = Navigator.of(context);
    await auth.logout();
    if (!mounted) return;
    navigator.pushReplacementNamed(AppRoutes.login);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final billProvider = context.watch<SplitBillProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Home - Daftar Tagihan'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refreshBills,
          ),
          IconButton(
            icon: const Icon(Icons.person),
            onPressed: () => Navigator.pushNamed(context, AppRoutes.profile),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: _logout,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Text(
              'Akun aktif: ${auth.userEmail ?? '-'} (UID: ${auth.user?.uid ?? '-'})',
              style: const TextStyle(fontSize: 12),
            ),
          ),
          Expanded(
            child: billProvider.isLoading
                ? const Center(child: CircularProgressIndicator())
                : billProvider.bills.isEmpty
                    ? const Center(child: Text('Belum ada tagihan untuk akun ini'))
                    : ListView.builder(
                        itemCount: billProvider.bills.length,
                        itemBuilder: (context, index) {
                          final bill = billProvider.bills[index];
                          return ListTile(
                            title: Text(bill.judul),
                            subtitle: Text('userId: ${bill.userId}'),
                            trailing: Text('Rp ${bill.total.toStringAsFixed(0)}'),
                            onTap: () => Navigator.pushNamed(
                              context,
                              AppRoutes.billDetail,
                              arguments: bill,
                            ),
                          );
                        },
                      ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  await navigator.pushNamed(AppRoutes.createBill);
                  if (!mounted) return;
                  await _refreshBills();
                },
                child: const Text('Buat Tagihan Baru'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}