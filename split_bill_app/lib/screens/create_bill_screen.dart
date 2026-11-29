import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/constants/app_assets.dart';
import '../core/theme/app_theme.dart';
import '../models/bill_model.dart';
import '../models/participant_model.dart';
import '../providers/app_routes.dart';
import '../services/sync_service.dart';

// Nilai awal dari mockup. Ubah kalau kebijakan tim beda.
const _defaultTaxPct = 10; // Pajak Resto (PB1)
const _defaultServicePct = 5; // Service Charge

String _rp(int v) {
  final s = v
      .toString()
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return 'Rp $s';
}

String _zone(DateTime d) {
  switch (d.timeZoneOffset.inHours) {
    case 7:
      return 'WIB';
    case 8:
      return 'WITA';
    case 9:
      return 'WIT';
    default:
      return 'UTC${d.timeZoneOffset.inHours >= 0 ? '+' : ''}${d.timeZoneOffset.inHours}';
  }
}

String _stamp(DateTime d) {
  const m = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '${d.day} ${m[d.month - 1]} ${d.year} • $hh:$mm ${_zone(d)}';
}

OutlineInputBorder _noBorder(double r) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(r),
      borderSide: BorderSide.none,
    );

InputDecoration _fieldDec({
  required Color fill,
  String? hint,
  String? prefix,
}) =>
    InputDecoration(
      hintText: hint,
      prefixIcon: prefix == null
          ? null
          : Padding(
              padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  prefix.trim(),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                ),
              ),
            ),
      prefixIconConstraints: prefix == null
          ? null
          : const BoxConstraints(minWidth: 0, minHeight: 0),
      filled: true,
      fillColor: fill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: _noBorder(16),
      enabledBorder: _noBorder(16),
      focusedBorder: _noBorder(16),
    );

const _bare = InputDecoration(
  isDense: true,
  filled: false,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  contentPadding: EdgeInsets.symmetric(vertical: 8),
);

/// Satu baris menu yang dipesan seseorang.
class _Item {
  const _Item({
    required this.person,
    required this.name,
    required this.qty,
    required this.price,
  });

  final String person; // boleh "Dimas & Sarah" untuk menu patungan
  final String name;
  final int qty;
  final int price; // harga satuan

  int get total => qty * price;
}

class CreateBillScreen extends StatefulWidget {
  const CreateBillScreen({super.key});

  @override
  State<CreateBillScreen> createState() => _CreateBillScreenState();
}

class _CreateBillScreenState extends State<CreateBillScreen> {
  final _placeCtrl = TextEditingController();
  final _placeFocus = FocusNode();
  final _taxPctCtrl = TextEditingController(text: '$_defaultTaxPct');
  final _svcPctCtrl = TextEditingController(text: '$_defaultServicePct');
  DateTime _when = DateTime.now();

  final List<_Item> _items = [];
  int? _taxOverride;
  int? _svcOverride;
  int _voucher = 0;
  bool _roundAuto = true;
  int _roundManual = 0;
  bool _isSaving = false;

  @override
  void dispose() {
    _placeCtrl.dispose();
    _placeFocus.dispose();
    _taxPctCtrl.dispose();
    _svcPctCtrl.dispose();
    super.dispose();
  }

  // ---- Perhitungan ----
  int _pct(TextEditingController c) =>
      (int.tryParse(c.text.trim()) ?? 0).clamp(0, 100).toInt();

  int get _subtotal => _items.fold<int>(0, (s, i) => s + i.total);
  int get _tax =>
      _taxOverride ?? (_subtotal * _pct(_taxPctCtrl) / 100).round();
  int get _service =>
      _svcOverride ?? (_subtotal * _pct(_svcPctCtrl) / 100).round();
  int get _beforeRound => _subtotal + _tax + _service - _voucher;

  /// Auto: bulatkan ke kelipatan 500 terdekat (seri dibulatkan ke atas).
  int get _rounding => _roundAuto
      ? ((_beforeRound + 250) ~/ 500) * 500 - _beforeRound
      : _roundManual;
  int get _grandTotal => _beforeRound + _rounding;

  Map<String, List<int>> _groups() {
    final map = <String, List<int>>{};
    for (var i = 0; i < _items.length; i++) {
      map
          .putIfAbsent(_items[i].person.trim().toLowerCase(), () => [])
          .add(i);
    }
    return map;
  }

  // ---- Aksi ----
  Future<void> _addItems() async {
    final result = await showModalBottomSheet<List<_Item>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _ItemSheet(),
    );
    if (result == null || result.isEmpty || !mounted) return;
    setState(() => _items.addAll(result));
  }

  Future<void> _editItem(int index) async {
    final result = await showModalBottomSheet<List<_Item>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ItemSheet(editing: _items[index]),
    );
    if (result == null || result.isEmpty || !mounted) return;
    setState(() => _items[index] = result.first);
  }

  void _removeItem(int index) => setState(() => _items.removeAt(index));

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _when,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_when),
    );
    if (time == null || !mounted) return;

    setState(() {
      _when = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  Future<void> _editAmount(
    String title,
    int current,
    void Function(int) apply,
  ) async {
    final v = await showDialog<int>(
      context: context,
      builder: (_) => _AmountDialog(title: title, initial: current),
    );
    if (v == null || !mounted) return;
    setState(() => apply(v));
  }

  List<String> _splitPersonNames(String rawPerson) {
    final parts = rawPerson
        .split(RegExp(r'\s*(?:&|,|\bdan\b)\s*', caseSensitive: false))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return parts.isEmpty ? [rawPerson.trim()] : parts;
  }

  List<ParticipantModel> _buildParticipantsWithExactTotal() {
    final subtotalByPerson = <String, double>{};
    final displayNameByKey = <String, String>{};

    for (final item in _items) {
      final names = _splitPersonNames(item.person);
      final shares = BillModel.distributeExact(
        targetTotal: item.total.toDouble(),
        weights: List<double>.filled(names.length, 1.0),
        decimals: 0,
      );

      for (var i = 0; i < names.length; i++) {
        final displayName = names[i];
        final key = displayName.toLowerCase();
        displayNameByKey.putIfAbsent(key, () => displayName);
        subtotalByPerson[key] = (subtotalByPerson[key] ?? 0.0) + shares[i];
      }
    }

    final keys = subtotalByPerson.keys.toList();
    if (keys.isEmpty) return const [];

    final weights = keys.map((k) => subtotalByPerson[k] ?? 0.0).toList();
    final exactParticipantTotals = BillModel.distributeExact(
      targetTotal: _grandTotal.toDouble(),
      weights: weights,
      decimals: 0,
    );

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return List<ParticipantModel>.generate(keys.length, (index) {
      final key = keys[index];
      return ParticipantModel(
        id: '${nowMs}_p$index',
        nama: displayNameByKey[key] ?? key,
        nominal: exactParticipantTotals[index],
        isPaid: false,
      );
    });
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    final place = _placeCtrl.text.trim();
    if (place.isEmpty || _items.isEmpty) return;

    setState(() => _isSaving = true);

    try {
      final billId = DateTime.now().millisecondsSinceEpoch.toString();
      final effectiveTaxPct = _subtotal > 0
          ? (_tax / _subtotal) * 100
          : _pct(_taxPctCtrl).toDouble();
      final effectiveSvcPct = _subtotal > 0
          ? (_service / _subtotal) * 100
          : _pct(_svcPctCtrl).toDouble();

      final itemsJson = _items
          .map(
            (item) => <String, dynamic>{
              'person': item.person.trim(),
              'name': item.name.trim(),
              'qty': item.qty,
              'price': item.price,
              'total': item.total,
            },
          )
          .toList();

      final participants = _buildParticipantsWithExactTotal();

      final bill = BillModel(
        id: billId,
        judul: place,
        tanggal: _when,
        total: _grandTotal.toDouble(),
        persentasePajak: effectiveTaxPct,
        persentaseLayanan: effectiveSvcPct,
        voucher: _voucher.toDouble(),
        pembulatanKasir: _rounding.toDouble(),
        items: itemsJson,
        peserta: participants,
        isLunas: false,
        userId: '', // Diisi & divalidasi oleh SyncService.saveBillLocalFirst
      );

      await SyncService().saveBillLocalFirst(bill.toJson());

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tagihan berhasil disimpan')),
      );

      if (Navigator.canPop(context)) {
        Navigator.pop(context, billId);
      } else {
        Navigator.pushReplacementNamed(context, AppRoutes.home);
      }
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

  // ---- Tampilan ----
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final isDark = theme.brightness == Brightness.dark;
    final muted = cs.onSurface.withValues(alpha: 0.65);
    final bg = isDark ? cs.surface : const Color(0xFFFAFAFF);

    final groups = _groups();
    final keys = groups.keys.toList();
    final canSave = _items.isNotEmpty && _placeCtrl.text.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        title: Text('Input Split Bill',
            style: text.titleMedium?.copyWith(fontSize: 20)),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        decoration: BoxDecoration(
          color: bg,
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
          child: FilledButton.icon(
            onPressed: (canSave && !_isSaving) ? _submit : null,
            iconAlignment: IconAlignment.end,
            icon: _isSaving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.arrow_forward, size: 20),
            label: Text(
              _isSaving ? 'Menyimpan...' : 'Simpan & Lanjut Bagi Tagihan',
            ),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          // Header tempat & waktu
          _CardShell(
            padding: 16,
            radius: 28,
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: extra.beige,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.storefront_outlined, size: 26),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _placeCtrl,
                        focusNode: _placeFocus,
                        textCapitalization: TextCapitalization.words,
                        onChanged: (_) => setState(() {}),
                        style: text.titleMedium?.copyWith(fontSize: 18),
                        decoration:
                            _bare.copyWith(hintText: 'Nama tempat / restoran'),
                      ),
                      InkWell(
                        onTap: _pickDateTime,
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  _stamp(_when),
                                  style: text.bodySmall?.copyWith(color: muted),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(Icons.edit_calendar_outlined,
                                  size: 16, color: muted),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => _placeFocus.requestFocus(),
                  icon: Icon(Icons.edit_outlined, size: 18, color: muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Judul daftar + badge
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Daftar Item & Rincian',
                        style: text.titleMedium?.copyWith(fontSize: 22)),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(Icons.touch_app_outlined, size: 16, color: muted),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Ketuk item untuk ubah nama atau harga',
                            style: text.bodySmall?.copyWith(color: muted),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _CountBadge('${_items.length} Pesanan'),
            ],
          ),
          const SizedBox(height: 14),

          if (_items.isEmpty)
            const _EmptyItems()
          else
            for (var g = 0; g < keys.length; g++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _GroupCard(
                  person: _items[groups[keys[g]]!.first].person,
                  tintIndex: g,
                  indices: groups[keys[g]]!,
                  items: _items,
                  onEdit: _editItem,
                  onDelete: _removeItem,
                ),
              ),

          const SizedBox(height: 4),
          _AddItemButton(onTap: _addItems),
          const SizedBox(height: 24),
          _buildCosts(),
        ],
      ),
    );
  }

  Widget _buildCosts() {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final muted = cs.onSurface.withValues(alpha: 0.65);
    final label = text.bodyMedium?.copyWith(fontSize: 15);
    final r = _rounding;

    Widget divider() =>
        Divider(height: 1, color: cs.onSurface.withValues(alpha: 0.1));

    return _CardShell(
      padding: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Biaya Layanan & Diskon',
              style: text.titleMedium?.copyWith(fontSize: 22)),
          const SizedBox(height: 8),
          _CostRow(
            left: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Subtotal Pesanan', style: label),
                Text('Total dari ${_items.length} item di atas',
                    style: text.bodySmall?.copyWith(color: muted)),
              ],
            ),
            trailing: _ValuePill(amount: _subtotal),
          ),
          divider(),
          _CostRow(
            left: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text('Pajak Resto (PB1)', style: label),
                _PercentField(
                  controller: _taxPctCtrl,
                  onChanged: (_) => setState(() => _taxOverride = null),
                ),
              ],
            ),
            trailing: _ValuePill(
              amount: _tax,
              onEdit: () => _editAmount(
                  'Pajak Resto (PB1)', _tax, (v) => _taxOverride = v),
            ),
          ),
          divider(),
          _CostRow(
            left: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text('Service Charge', style: label),
                _PercentField(
                  controller: _svcPctCtrl,
                  onChanged: (_) => setState(() => _svcOverride = null),
                ),
              ],
            ),
            trailing: _ValuePill(
              amount: _service,
              onEdit: () => _editAmount(
                  'Service Charge', _service, (v) => _svcOverride = v),
            ),
          ),
          divider(),
          _CostRow(
            left: Row(
              children: [
                Icon(Icons.local_offer_outlined, size: 18, color: muted),
                const SizedBox(width: 8),
                Flexible(child: Text('Voucher / Diskon', style: label)),
              ],
            ),
            trailing: _ValuePill(
              sign: '-',
              amount: _voucher,
              onEdit: () => _editAmount(
                  'Voucher / Diskon', _voucher, (v) => _voucher = v),
            ),
          ),
          divider(),
          _CostRow(
            left: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text('Pembulatan Kasir', style: label),
                _ModeToggle(
                  auto: _roundAuto,
                  onChanged: (v) => setState(() => _roundAuto = v),
                ),
              ],
            ),
            trailing: _ValuePill(
              sign: r >= 0 ? '+' : '-',
              amount: r.abs(),
              onEdit: _roundAuto
                  ? null
                  : () => _editAmount('Pembulatan Kasir', _roundManual,
                      (v) => _roundManual = v),
            ),
          ),
          divider(),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Total Akhir Struk',
                        style: text.titleMedium?.copyWith(fontSize: 18)),
                    Text('Sesuai struk fisik kasir',
                        style: text.bodySmall?.copyWith(color: muted)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _rp(_grandTotal),
                    style: text.headlineMedium?.copyWith(
                      fontSize: 28,
                      color: cs.secondary,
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

// ---------------------------------------------------------------------------
// Kartu dan potongan tampilan
// ---------------------------------------------------------------------------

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

class _CountBadge extends StatelessWidget {
  const _CountBadge(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final extra = theme.extension<SplitInColors>()!;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: extra.inputFill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: theme.textTheme.labelSmall),
    );
  }
}

class _EmptyItems extends StatelessWidget {
  const _EmptyItems();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.65);

    return _CardShell(
      radius: 28,
      child: Column(
        children: [
          Image.asset(AppAssets.emptyDashboard, height: 80),
          const SizedBox(height: 12),
          Text('Belum ada item pesanan',
              style: text.titleMedium?.copyWith(fontSize: 18)),
          const SizedBox(height: 4),
          Text(
            'Ketuk "Tambah Item Baru" untuk mulai mencatat pesanan.',
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.person,
    required this.tintIndex,
    required this.indices,
    required this.items,
    required this.onEdit,
    required this.onDelete,
  });

  final String person;
  final int tintIndex;
  final List<int> indices;
  final List<_Item> items;
  final ValueChanged<int> onEdit;
  final ValueChanged<int> onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;

    final tints = [extra.mint, extra.beige, extra.sky];
    final shared = person.contains('&') || person.contains(',');

    return _CardShell(
      padding: 16,
      radius: 28,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: tints[tintIndex % tints.length],
                child: Icon(
                  shared ? Icons.group_outlined : Icons.person_outline,
                  size: 18,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  person,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleMedium?.copyWith(fontSize: 16),
                ),
              ),
              _CountBadge('${indices.length} Item'),
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: cs.onSurface.withValues(alpha: 0.1)),
          for (var k = 0; k < indices.length; k++) ...[
            if (k > 0)
              Divider(height: 1, color: cs.onSurface.withValues(alpha: 0.1)),
            _ItemRow(
              item: items[indices[k]],
              onEdit: () => onEdit(indices[k]),
              onDelete: () => onDelete(indices[k]),
            ),
          ],
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.onEdit,
    required this.onDelete,
  });

  final _Item item;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.65);

    return InkWell(
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name,
                      style: text.titleMedium?.copyWith(fontSize: 16)),
                  Text('${item.qty}× • ${_rp(item.price)}',
                      style: text.bodySmall?.copyWith(color: muted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(_rp(item.total),
                style: text.titleMedium?.copyWith(fontSize: 16)),
            IconButton(
              onPressed: onEdit,
              tooltip: 'Ubah',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.edit_outlined, size: 18),
            ),
            IconButton(
              onPressed: onDelete,
              tooltip: 'Hapus',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddItemButton extends StatelessWidget {
  const _AddItemButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final extra = theme.extension<SplitInColors>()!;

    return Material(
      color: extra.inputFill,
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: SizedBox(
          height: 56,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.add_circle_outline, size: 22),
              const SizedBox(width: 8),
              Text('Tambah Item Baru', style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
      ),
    );
  }
}

class _CostRow extends StatelessWidget {
  const _CostRow({required this.left, required this.trailing});

  final Widget left;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(child: left),
          const SizedBox(width: 12),
          trailing,
        ],
      ),
    );
  }
}

/// Pill nilai rupiah. Ada pensil kalau bisa diubah.
class _ValuePill extends StatelessWidget {
  const _ValuePill({required this.amount, this.sign = '', this.onEdit});

  final int amount;
  final String sign;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final extra = theme.extension<SplitInColors>()!;
    final muted = cs.onSurface.withValues(alpha: 0.6);
    final base = theme.textTheme.bodyMedium;

    return Material(
      color: extra.inputFill,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text.rich(
                TextSpan(
                  style: base?.copyWith(color: muted),
                  children: [
                    if (sign.isNotEmpty) TextSpan(text: '$sign '),
                    const TextSpan(text: 'Rp '),
                    TextSpan(
                      text: _rp(amount).substring(3),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              if (onEdit != null) ...[
                const SizedBox(width: 8),
                Icon(Icons.edit_outlined, size: 16, color: muted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PercentField extends StatelessWidget {
  const _PercentField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final extra = theme.extension<SplitInColors>()!;

    return Container(
      width: 72,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: extra.inputFill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(3),
        ],
        style: theme.textTheme.bodyMedium
            ?.copyWith(fontWeight: FontWeight.w700),
        decoration: _bare.copyWith(suffixText: '%'),
      ),
    );
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.auto, required this.onChanged});

  final bool auto;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final extra = theme.extension<SplitInColors>()!;

    Widget seg(String label, bool selected, bool value) => GestureDetector(
          onTap: () => onChanged(value),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: selected ? cs.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: selected ? cs.onPrimary : cs.onSurface,
              ),
            ),
          ),
        );

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: extra.inputFill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          seg('Manual', !auto, false),
          seg('Auto', auto, true),
        ],
      ),
    );
  }
}

/// Dialog kecil untuk mengetik nominal rupiah.
class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.title, required this.initial});

  final String title;
  final int initial;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initial == 0 ? '' : '${widget.initial}',
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _ok() => Navigator.pop(context, int.tryParse(_ctrl.text.trim()) ?? 0);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onSubmitted: (_) => _ok(),
        decoration: const InputDecoration(
          hintText: '0',
          prefixIcon: Padding(
            padding: EdgeInsetsDirectional.only(start: 16, end: 8),
            child: Center(widthFactor: 1, heightFactor: 1, child: Text('Rp')),
          ),
          prefixIconConstraints: BoxConstraints(minWidth: 0, minHeight: 0),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _ok,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Modal "Tambah Item Baru" 
// ---------------------------------------------------------------------------

class _RowDraft {
  _RowDraft({String name = '', this.qty = 1, int price = 0})
      : name = TextEditingController(text: name),
        price = TextEditingController(text: price == 0 ? '' : '$price');

  final TextEditingController name;
  final TextEditingController price;
  int qty;

  int get priceValue => int.tryParse(price.text.trim()) ?? 0;
  bool get valid => name.text.trim().isNotEmpty && priceValue > 0 && qty >= 1;

  void dispose() {
    name.dispose();
    price.dispose();
  }
}

class _ItemSheet extends StatefulWidget {
  const _ItemSheet({this.editing});

  final _Item? editing;

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  late final TextEditingController _person;
  late final List<_RowDraft> _rows;

  bool get _isEdit => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _person = TextEditingController(text: e?.person ?? '');
    _rows = [
      e == null
          ? _RowDraft()
          : _RowDraft(name: e.name, qty: e.qty, price: e.price),
    ];
  }

  @override
  void dispose() {
    _person.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  int get _portions => _rows.fold<int>(0, (s, r) => s + r.qty);
  int get _total => _rows.fold<int>(0, (s, r) => s + r.qty * r.priceValue);
  bool get _valid =>
      _person.text.trim().isNotEmpty && _rows.every((r) => r.valid);

  void _submit() {
    Navigator.pop(context, [
      for (final r in _rows)
        _Item(
          person: _person.text.trim(),
          name: r.name.text.trim(),
          qty: r.qty,
          price: r.priceValue,
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final isDark = theme.brightness == Brightness.dark;
    final muted = cs.onSurface.withValues(alpha: 0.65);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        margin: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E232C) : Colors.white,
          borderRadius: BorderRadius.circular(32),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: extra.mint,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _isEdit ? Icons.edit_outlined : Icons.add_circle_outline,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _isEdit ? 'Ubah Item' : 'Tambah Item Baru',
                      style: text.titleMedium?.copyWith(fontSize: 22),
                    ),
                  ),
                  Material(
                    color: extra.inputFill,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.pop(context),
                      child: const SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(Icons.close, size: 20),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Icon(Icons.person_outline, size: 18, color: muted),
                  const SizedBox(width: 6),
                  Text('Nama Pemesan / Anggota',
                      style: text.bodySmall
                          ?.copyWith(fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _person,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() {}),
                decoration: _fieldDec(
                  fill: extra.inputFill,
                  hint: 'Masukkan nama',
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(Icons.restaurant, size: 18, color: muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text('Daftar Menu & Porsi',
                        style: text.bodySmall
                            ?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                  Text('${_rows.length} Menu',
                      style: text.bodySmall?.copyWith(color: muted)),
                ],
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _rows.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildRow(i),
                ),
              if (!_isEdit)
                _DashedButton(
                  label: 'Tambah Menu',
                  onTap: () => setState(() => _rows.add(_RowDraft())),
                ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: extra.mint,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Total Keseluruhan', style: text.bodySmall),
                          Text('$_portions porsi pesanan dihitung ke bill',
                              style: text.bodySmall?.copyWith(color: muted)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _rp(_total),
                          style: text.titleMedium?.copyWith(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: cs.secondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _valid ? _submit : null,
                icon: const Icon(Icons.check, size: 20),
                label: Text(
                    _isEdit ? 'Simpan Perubahan' : 'Tambahkan Semua Item'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRow(int i) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final extra = theme.extension<SplitInColors>()!;
    final r = _rows[i];

    Widget stepBtn(IconData icon, Color color, VoidCallback? onTap) => Opacity(
          opacity: onTap == null ? 0.4 : 1,
          child: Material(
            color: color,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(
                width: 32,
                height: 32,
                child: Icon(icon, size: 18),
              ),
            ),
          ),
        );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: extra.inputFill,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: r.name,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => setState(() {}),
                  decoration: _fieldDec(fill: cs.surface, hint: 'Nama menu'),
                ),
              ),
              if (!_isEdit && _rows.length > 1)
                IconButton(
                  onPressed: () => setState(() {
                    _rows.removeAt(i).dispose();
                  }),
                  tooltip: 'Hapus menu',
                  icon: const Icon(Icons.delete_outline, size: 20),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    stepBtn(
                      Icons.remove,
                      extra.inputFill,
                      r.qty > 1 ? () => setState(() => r.qty--) : null,
                    ),
                    SizedBox(
                      width: 36,
                      child: Center(
                        child: Text('${r.qty}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600)),
                      ),
                    ),
                    stepBtn(
                      Icons.add,
                      extra.mint,
                      () => setState(() => r.qty++),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: r.price,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() {}),
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                  decoration: _fieldDec(
                    fill: cs.surface,
                    hint: '0',
                    prefix: 'Rp ',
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

class _DashedButton extends StatelessWidget {
  const _DashedButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurface.withValues(alpha: 0.4);

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: CustomPaint(
        painter: _DashedBorder(color: color, radius: 12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.add, size: 18),
              const SizedBox(width: 6),
              Text(label, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
        Offset.zero & size,
        Radius.circular(radius),
      ));
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
        d += 9;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorder old) =>
      old.color != color || old.radius != radius;
}