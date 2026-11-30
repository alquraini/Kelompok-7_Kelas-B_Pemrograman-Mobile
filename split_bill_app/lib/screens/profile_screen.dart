import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../core/constants/app_assets.dart';
import '../core/theme/app_theme.dart';
import '../providers/app_routes.dart';
import '../providers/auth_provider.dart';
import '../services/preferences_service.dart';

/// Satu metode pembayaran (e-wallet atau rekening bank).
class _Account {
  const _Account({
    this.id = '',
    required this.type,
    required this.number,
    required this.owner,
    this.isDefault = false,
  });

  final String id;
  final String type; // contoh: OVO, DANA, BCA
  final String number;
  final String owner;
  final bool isDefault;

  _Account copyWith({
    String? id,
    String? type,
    String? number,
    String? owner,
    bool? isDefault,
  }) =>
      _Account(
        id: id ?? this.id,
        type: type ?? this.type,
        number: number ?? this.number,
        owner: owner ?? this.owner,
        isDefault: isDefault ?? this.isDefault,
      );
}

bool _isBank(String name) {
  final n = name.toLowerCase();
  const banks = [
    'bca',
    'bri',
    'bni',
    'mandiri',
    'bsi',
    'cimb',
    'permata',
    'btn',
    'danamon',
    'ocbc',
    'jago',
  ];
  return n.contains('bank') || banks.any((b) => n.contains(b));
}

OutlineInputBorder _noBorder(double r) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(r),
      borderSide: BorderSide.none,
    );

InputDecoration _fieldDec({
  required Color fill,
  String? hint,
  IconData? icon,
}) =>
    InputDecoration(
      hintText: hint,
      prefixIcon: icon == null ? null : Icon(icon, size: 20),
      filled: true,
      fillColor: fill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: _noBorder(16),
      enabledBorder: _noBorder(16),
      focusedBorder: _noBorder(16),
    );

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  int? _editing;
  static const List<String> _currencies = ['USD', 'SGD', 'EUR', 'JPY'];
  String _selectedCurrency = 'USD';

  final _editType = TextEditingController();
  final _editNumber = TextEditingController();
  final _editOwner = TextEditingController();
  bool _editDefault = false;

  @override
  void initState() {
    super.initState();
    _loadCurrency();
    Future.microtask(() {
      if (!mounted) return;
      context.read<AuthProvider>().loadPaymentAccounts();
    });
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

  List<_Account> _mapAccounts(AuthProvider auth) {
    return auth.paymentAccounts
        .map(
          (map) => _Account(
            id: (map['id'] ?? '').toString(),
            type: (map['label'] ?? '').toString(),
            number: (map['nomorAkun'] ?? '').toString(),
            owner: (map['atasNama'] ?? '').toString(),
            isDefault: map['isDefault'] == true,
          ),
        )
        .toList();
  }

  ImageProvider? get _qrImage => null;

  @override
  void dispose() {
    _editType.dispose();
    _editNumber.dispose();
    _editOwner.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _openEditProfileDialog(AuthProvider auth) async {
    final result = await showDialog(
      context: context,
      builder: (_) => _EditProfileDialog(
        initialName: auth.userName ?? '',
        initialPhone: auth.phoneNumber ?? '',
      ),
    );
    if (result == null || !mounted) return;

    final ok = await auth.updateProfile(
      nama: result['nama'] ?? '',
      nomorHp: result['nomorHp'] ?? '',
    );
    if (!mounted) return;
    _toast(
      ok
          ? 'Profil berhasil diperbarui'
          : (auth.errorMessage ?? 'Gagal memperbarui profil'),
    );
  }

  // ---- Aksi rekening ----
  Future<void> _addAccount(AuthProvider auth) async {
    final result = await showDialog<_Account>(
      context: context,
      builder: (_) => const _AddAccountDialog(),
    );
    if (result == null || !mounted) return;

    final ok = await auth.addPaymentAccount(
      label: result.type,
      nomorAkun: result.number,
      atasNama: result.owner,
      isDefault: auth.paymentAccounts.isEmpty,
    );
    if (!mounted) return;
    if (ok) {
      setState(() => _editing = null);
      _toast('Rekening / e-wallet ditambahkan');
    } else {
      _toast(auth.errorMessage ?? 'Gagal menambahkan rekening');
    }
  }

  void _startEdit(int i, List<_Account> accounts) {
    final a = accounts[i];
    setState(() {
      _editing = i;
      _editType.text = a.type;
      _editNumber.text = a.number;
      _editOwner.text = a.owner;
      _editDefault = a.isDefault;
    });
  }

  void _cancelEdit() => setState(() => _editing = null);

  bool get _editValid =>
      _editType.text.trim().isNotEmpty &&
      _editNumber.text.trim().isNotEmpty &&
      _editOwner.text.trim().isNotEmpty;

  Future<void> _saveEdit(AuthProvider auth, List<_Account> accounts) async {
    final i = _editing;
    if (i == null || !_editValid || i >= accounts.length) return;

    final target = accounts[i];
    final ok = await auth.updatePaymentAccount(
      id: target.id,
      label: _editType.text.trim(),
      nomorAkun: _editNumber.text.trim(),
      atasNama: _editOwner.text.trim(),
      isDefault: _editDefault,
    );

    if (!mounted) return;
    if (ok) {
      setState(() => _editing = null);
      _toast('Perubahan rekening disimpan');
    } else {
      _toast(auth.errorMessage ?? 'Gagal menyimpan perubahan rekening');
    }
  }

  Future<void> _removeAccount(AuthProvider auth, List<_Account> accounts, int i) async {
    if (i < 0 || i >= accounts.length) return;
    final target = accounts[i];
    final ok = await auth.deletePaymentAccount(target.id);
    if (!mounted) return;
    if (ok) {
      setState(() => _editing = null);
      _toast('Rekening dihapus');
    } else {
      _toast(auth.errorMessage ?? 'Gagal menghapus rekening');
    }
  }

  Future<void> _copy(String number) async {
    await Clipboard.setData(ClipboardData(text: number));
    if (!mounted) return;
    _toast('Nomor disalin');
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keluar dari akun?'),
        content: const Text('Kamu perlu masuk lagi untuk memakai aplikasi.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );

    if (ok != true || !mounted) return;
    final auth = context.read<AuthProvider>();
    final navigator = Navigator.of(context);
    await auth.logout();
    if (!mounted) return;
    navigator.pushNamedAndRemoveUntil(AppRoutes.login, (r) => false);
  }

  // ---- Tampilan ----
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final isDark = theme.brightness == Brightness.dark;
    final muted = cs.onSurface.withValues(alpha: 0.65);

    final auth = context.watch<AuthProvider>();
    final accounts = _mapAccounts(auth);

    return Scaffold(
      backgroundColor: isDark ? cs.surface : const Color(0xFFFAFAFF),
      bottomNavigationBar: _BottomNav(
        onHome: () => Navigator.maybePop(context),
        onHistory: () =>
            Navigator.pushReplacementNamed(context, AppRoutes.history),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Text('Profil & Pembayaran', style: text.headlineSmall),
            const SizedBox(height: 20),
            _buildProfileCard(auth),
            const SizedBox(height: 20),
            _buildQrisCard(),
            const SizedBox(height: 20),
            _buildCurrencyCard(),
            const SizedBox(height: 28),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'E-Wallet & Rekening Bank',
                  style: text.titleMedium?.copyWith(fontSize: 20),
                ),
                Text(
                  '${accounts.length} Terhubung',
                  style: text.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (accounts.isEmpty)
              _EmptyAccounts(onAdd: () => _addAccount(auth))
            else ...[
              for (var i = 0; i < accounts.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildAccountCard(auth, accounts, i),
                ),
              _AddButton(onTap: () => _addAccount(auth)),
            ],
            const SizedBox(height: 28),
            _LogoutButton(onTap: _logout),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileCard(AuthProvider auth) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final muted = cs.onSurface.withValues(alpha: 0.65);

    final name = auth.userName;
    final phone = auth.phoneNumber;
    final email = auth.userEmail;
    final subtitleParts = <String>[
      if (phone != null && phone.trim().isNotEmpty) phone.trim(),
      if (email != null && email.trim().isNotEmpty) email.trim(),
    ];

    return _CardShell(
      padding: 20,
      radius: 32,
      child: Row(
        children: [
          GestureDetector(
            onTap: () => _toast('Fitur unggah foto profil segera hadir.'),
            child: Stack(
              children: [
                CircleAvatar(
                  radius: 38,
                  backgroundColor: extra.inputFill,
                  child: Icon(
                    Icons.person_outline,
                    size: 36,
                    color: cs.onSurface,
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: cs.secondary,
                      shape: BoxShape.circle,
                      border: Border.all(color: cs.surface, width: 2),
                    ),
                    child: Icon(
                      Icons.camera_alt,
                      size: 12,
                      color: cs.onSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name != null && name.trim().isNotEmpty
                      ? name.trim()
                      : 'Nama belum diisi',
                  overflow: TextOverflow.ellipsis,
                  style: text.titleMedium?.copyWith(fontSize: 20),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitleParts.isNotEmpty
                      ? subtitleParts.join(' • ')
                      : 'Nomor HP belum diisi',
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _RoundButton(
            icon: Icons.edit_outlined,
            size: 48,
            onTap: () => _openEditProfileDialog(auth),
          ),
        ],
      ),
    );
  }

  Widget _buildQrisCard() {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final isDark = theme.brightness == Brightness.dark;
    final muted = cs.onSurface.withValues(alpha: 0.65);
    final image = _qrImage;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: extra.mint,
        borderRadius: BorderRadius.circular(32),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: cs.surface,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.qr_code_2, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'QRIS Instan Split Bill',
                  style: text.titleMedium?.copyWith(fontSize: 20),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E232C) : Colors.white,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Column(
              children: [
                Stack(
                  children: [
                    Container(
                      width: 200,
                      height: 200,
                      decoration: BoxDecoration(
                        color: extra.inputFill,
                        borderRadius: BorderRadius.circular(8),
                        image: image == null
                            ? null
                            : DecorationImage(image: image, fit: BoxFit.contain),
                      ),
                      child: image == null
                          ? Icon(
                              Icons.qr_code_2,
                              size: 96,
                              color: muted.withValues(alpha: 0.5),
                            )
                          : null,
                    ),
                    if (image != null)
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: cs.surface,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check, size: 14, color: cs.secondary),
                              const SizedBox(width: 4),
                              Text('Aktif', style: text.labelSmall),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  image == null ? 'Belum Ada QRIS' : 'Foto QRIS Pribadi',
                  style: text.titleMedium?.copyWith(fontSize: 16),
                ),
                const SizedBox(height: 2),
                Text(
                  'Format PNG, JPG atau screenshot QRIS statis',
                  textAlign: TextAlign.center,
                  style: text.bodySmall?.copyWith(color: muted),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () {
                    _toast(
                      'Unggah QRIS memerlukan paket image_picker & Firebase Storage.',
                    );
                  },
                  icon: const Icon(Icons.camera_alt_outlined, size: 20),
                  label: const Text('Unggah / Ganti Foto QR'),
                  style: FilledButton.styleFrom(
                    backgroundColor: cs.secondary,
                    foregroundColor: cs.onSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCurrencyCard() {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.65);

    return _CardShell(
      padding: 20,
      radius: 28,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: extra.inputFill,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.currency_exchange, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mata Uang Dasar',
                      style: text.titleMedium?.copyWith(fontSize: 18),
                    ),
                    Text(
                      'Mata uang acuan aplikasi',
                      style: text.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: extra.inputFill,
              borderRadius: BorderRadius.circular(16),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: _selectedCurrency,
                borderRadius: BorderRadius.circular(16),
                items: [
                  for (final c in _currencies)
                    DropdownMenuItem(value: c, child: Text(c)),
                ],
                onChanged: _onCurrencyChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountCard(
    AuthProvider auth,
    List<_Account> accounts,
    int i,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final muted = cs.onSurface.withValues(alpha: 0.65);
    final a = accounts[i];
    final editing = _editing == i;
    final tints = [extra.beige, extra.sky, extra.mint];

    return _CardShell(
      padding: 16,
      radius: 28,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tints[i % tints.length],
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _isBank(a.type)
                      ? Icons.account_balance_outlined
                      : Icons.account_balance_wallet_outlined,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            a.type,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleMedium?.copyWith(fontSize: 18),
                          ),
                        ),
                        if (a.isDefault) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: extra.mint,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text('Default', style: text.labelSmall),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      a.number,
                      style: text.bodyMedium?.copyWith(fontSize: 17),
                    ),
                    Text(
                      'a.n. ${a.owner}',
                      style: text.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
              if (!editing) ...[
                _RoundButton(
                  icon: Icons.copy_outlined,
                  tooltip: 'Salin nomor',
                  onTap: () => _copy(a.number),
                ),
                const SizedBox(width: 8),
              ],
              _RoundButton(
                icon: Icons.edit_outlined,
                tooltip: 'Ubah',
                dark: editing,
                onTap: () =>
                    editing ? _cancelEdit() : _startEdit(i, accounts),
              ),
            ],
          ),
          if (editing) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: cs.onSurface.withValues(alpha: 0.1)),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _LabeledField(
                    label: 'E-WALLET / BANK',
                    controller: _editType,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _LabeledField(
                    label: 'NOMOR AKUN',
                    controller: _editNumber,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9\- ]')),
                    ],
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _LabeledField(
              label: 'ATAS NAMA',
              controller: _editOwner,
              capitalize: true,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              decoration: BoxDecoration(
                color: extra.inputFill,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Jadikan pembayaran default',
                          style: text.bodySmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          'Metode otomatis saat buat split bill baru',
                          style: text.labelSmall?.copyWith(color: muted),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _editDefault,
                    onChanged: (v) => setState(() => _editDefault = v),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                TextButton(
                  onPressed: () => _removeAccount(auth, accounts, i),
                  style: TextButton.styleFrom(foregroundColor: cs.error),
                  child: const Text('Hapus'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _cancelEdit,
                  child: const Text('Batal'),
                ),
                const SizedBox(width: 4),
                FilledButton.icon(
                  onPressed:
                      _editValid ? () => _saveEdit(auth, accounts) : null,
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('Simpan'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ------------------------
// Modal Ubah Profil
// ------------------------

class _EditProfileDialog extends StatefulWidget {
  const _EditProfileDialog({
    required this.initialName,
    required this.initialPhone,
  });

  final String initialName;
  final String initialPhone;

  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
    _phoneCtrl = TextEditingController(text: widget.initialPhone);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  bool get _valid => _nameCtrl.text.trim().isNotEmpty;

  void _submit() {
    if (!_valid) return;
    Navigator.pop(context, {
      'nama': _nameCtrl.text.trim(),
      'nomorHp': _phoneCtrl.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final isDark = theme.brightness == Brightness.dark;
    final label = text.bodySmall?.copyWith(fontWeight: FontWeight.w600);

    return Dialog(
      backgroundColor: isDark ? const Color(0xFF1E232C) : Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Ubah Profil',
                    style: text.titleMedium?.copyWith(fontSize: 22),
                  ),
                ),
                _RoundButton(
                  icon: Icons.close,
                  size: 40,
                  onTap: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text('Nama Pengguna / Lengkap', style: label),
            const SizedBox(height: 8),
            TextField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
              decoration: _fieldDec(
                fill: extra.inputFill,
                hint: 'cth. Raka Aditya',
                icon: Icons.person_outline,
              ),
            ),
            const SizedBox(height: 16),
            Text('Nomor HP', style: label),
            const SizedBox(height: 8),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9+\- ]')),
              ],
              onSubmitted: (_) => _submit(),
              decoration: _fieldDec(
                fill: extra.inputFill,
                hint: 'cth. 081234567890',
                icon: Icons.phone_outlined,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _valid ? _submit : null,
              icon: const Icon(Icons.check, size: 18),
              label: const Text('Simpan Profil'),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------
// Potongan tampilan
// ------------------------

class _CardShell extends StatelessWidget {
  const _CardShell({
    required this.child,
    this.padding = 24,
    this.radius = 32,
  });

  final Widget child;
  final double padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E232C) : Colors.white,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.onTap,
    this.dark = false,
    this.size = 44,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool dark;
  final double size;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final extra = theme.extension<SplitInColors>()!;

    return Tooltip(
      message: tooltip ?? '',
      child: Material(
        color: dark ? cs.primary : extra.inputFill,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              icon,
              size: 20,
              color: dark ? cs.onPrimary : cs.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({
    required this.label,
    required this.controller,
    required this.onChanged,
    this.keyboardType,
    this.inputFormatters,
    this.capitalize = false,
  });

  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final bool capitalize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final extra = theme.extension<SplitInColors>()!;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall
              ?.copyWith(color: muted, letterSpacing: 0.6),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          onChanged: onChanged,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          textCapitalization:
              capitalize ? TextCapitalization.words : TextCapitalization.none,
          style: theme.textTheme.bodyMedium
              ?.copyWith(fontWeight: FontWeight.w600),
          decoration: _fieldDec(fill: extra.inputFill),
        ),
      ],
    );
  }
}

class _EmptyAccounts extends StatelessWidget {
  const _EmptyAccounts({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.65);

    return _CardShell(
      child: Column(
        children: [
          Image.asset(AppAssets.emptyWallet, height: 88),
          const SizedBox(height: 16),
          Text(
            'Belum Ada Rekening Terhubung',
            textAlign: TextAlign.center,
            style: text.titleMedium?.copyWith(fontSize: 20),
          ),
          const SizedBox(height: 8),
          Text(
            'Daftarkan nomor e-wallet atau rekening bank agar teman patungan bisa bayar langsung ke kamu.',
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: muted),
          ),
          const SizedBox(height: 20),
          _AddButton(onTap: onAdd),
        ],
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final extra = theme.extension<SplitInColors>()!;

    return Material(
      color: extra.inputFill,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: SizedBox(
          height: 56,
          width: double.infinity,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.add_circle_outline, size: 22),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Tambah E-Wallet / Rekening Baru',
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LogoutButton extends StatelessWidget {
  const _LogoutButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Material(
      color: cs.errorContainer,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: SizedBox(
          height: 56,
          width: double.infinity,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.logout, size: 20, color: cs.error),
              const SizedBox(width: 8),
              Text(
                'Keluar dari Akun',
                style: theme.textTheme.titleSmall?.copyWith(color: cs.error),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------
// Modal "Tambah E-Wallet / Bank"
// ---------------------------------

class _AddAccountDialog extends StatefulWidget {
  const _AddAccountDialog();

  @override
  State<_AddAccountDialog> createState() => _AddAccountDialogState();
}

class _AddAccountDialogState extends State<_AddAccountDialog> {
  final _type = TextEditingController();
  final _number = TextEditingController();
  final _owner = TextEditingController();

  @override
  void dispose() {
    _type.dispose();
    _number.dispose();
    _owner.dispose();
    super.dispose();
  }

  bool get _valid =>
      _type.text.trim().isNotEmpty &&
      _number.text.trim().isNotEmpty &&
      _owner.text.trim().isNotEmpty;

  void _submit() {
    if (!_valid) return;
    Navigator.pop(
      context,
      _Account(
        type: _type.text.trim(),
        number: _number.text.trim(),
        owner: _owner.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final isDark = theme.brightness == Brightness.dark;
    final label = text.bodySmall?.copyWith(fontWeight: FontWeight.w600);

    return Dialog(
      backgroundColor: isDark ? const Color(0xFF1E232C) : Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Tambah E-Wallet / Bank',
                    style: text.titleMedium?.copyWith(fontSize: 22),
                  ),
                ),
                _RoundButton(
                  icon: Icons.close,
                  size: 40,
                  onTap: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text('E-Wallet / Bank', style: label),
            const SizedBox(height: 8),
            TextField(
              controller: _type,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
              decoration: _fieldDec(
                fill: extra.inputFill,
                hint: 'cth. GoPay, OVO, BCA',
                icon: Icons.account_balance_wallet_outlined,
              ),
            ),
            const SizedBox(height: 16),
            Text('Nomor / ID Akun', style: label),
            const SizedBox(height: 8),
            TextField(
              controller: _number,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9\- ]')),
              ],
              onChanged: (_) => setState(() {}),
              decoration: _fieldDec(
                fill: extra.inputFill,
                hint: '812-3456-7890',
                icon: Icons.tag,
              ),
            ),
            const SizedBox(height: 16),
            Text('Nama Pemilik Akun (Sesuai Aplikasi)', style: label),
            const SizedBox(height: 8),
            TextField(
              controller: _owner,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
              decoration: _fieldDec(
                fill: extra.inputFill,
                hint: 'cth. Raka Aditya',
                icon: Icons.badge_outlined,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: extra.mint.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    size: 18,
                    color: cs.secondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Pastikan nama dan nomor sesuai akun aplikasi Anda agar notifikasi dan verifikasi pembayaran berjalan otomatis.',
                      style: text.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _valid ? _submit : null,
              icon: const Icon(Icons.add_circle_outline, size: 20),
              label: const Text('Tambah Metode Pembayaran'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal'),
            ),
          ],
        ),
      ),
    );
  }
}

// --------------
// Bottom nav
// --------------

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.onHome, required this.onHistory});

  final VoidCallback onHome;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _NavItem(
                icon: Icons.home_outlined,
                label: 'Beranda',
                onTap: onHome,
              ),
              _NavItem(
                icon: Icons.receipt_long_outlined,
                label: 'Riwayat',
                onTap: onHistory,
              ),
              _NavItem(
                icon: Icons.account_circle_outlined,
                label: 'Profil',
                selected: true,
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final extra = theme.extension<SplitInColors>()!;

    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? extra.mint : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22),
            const SizedBox(width: 6),
            Text(label, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}