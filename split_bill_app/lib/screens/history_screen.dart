import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_theme.dart';
import '../models/bill_model.dart';
import '../models/participant_model.dart';
import '../providers/app_routes.dart';
import '../providers/auth_provider.dart';
import '../providers/split_bill_provider.dart';

String _rp(int v) {
  final s = v
      .toString()
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return 'Rp $s';
}

const _monthsShort = [
  'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
  'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
];

const _monthsLong = [
  'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
  'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
];

String _shortDate(DateTime d) => '${d.day} ${_monthsShort[d.month - 1]} ${d.year}';
String _monthShort(DateTime d) => '${_monthsShort[d.month - 1]} ${d.year}';
String _monthLong(DateTime d) => '${_monthsLong[d.month - 1]} ${d.year}';

enum _Status { semua, belumLunas, lunas }

enum _Period { bulanIni, semua, rentang }

enum _Sort {
  terbaru('Terbaru'),
  terlama('Terlama'),
  terbesar('Nominal terbesar'),
  terkecil('Nominal terkecil');

  const _Sort(this.label);
  final String label;
}

/// Satu tagihan beserta hitungan turunan untuk kartu dan ringkasan.
class _Entry {
  const _Entry({
    required this.bill,
    required this.date,
    required this.total,
    required this.paidCount,
    required this.memberCount,
    required this.youIndex,
  });

  final BillModel bill;
  final DateTime date;
  final int total;
  final int paidCount;
  final int memberCount;
  final int youIndex; // -1 kalau peserta "kamu" tidak ditemukan

  bool get isPaid => memberCount > 0 && paidCount >= memberCount;
}

class _Summary {
  const _Summary({
    required this.total,
    required this.count,
    required this.yourShare,
    required this.yourPaidPercent,
    required this.hasYou,
    required this.friendsPaidAmount,
    required this.friendsPaid,
    required this.friendsTotal,
  });

  final int total;
  final int count;
  final int yourShare;
  final int yourPaidPercent;
  final bool hasYou;
  final int friendsPaidAmount;
  final int friendsPaid;
  final int friendsTotal;
}

int _youIndex(List<ParticipantModel> people, String? me) {
  final flagged = people.indexWhere((p) => p.isYou);
  if (flagged >= 0) return flagged;
  if (me == null || me.isEmpty) return -1;
  return people.indexWhere((p) => p.nama.trim().toLowerCase() == me);
}

_Summary _summarize(List<_Entry> list) {
  var total = 0;
  var yourTotal = 0;
  var yourPaid = 0;
  var hasYou = false;
  var friendsPaidAmount = 0;
  var friendsPaid = 0;
  var friendsTotal = 0;

  for (final e in list) {
    total += e.total;
    final people = e.bill.peserta;
    for (var i = 0; i < people.length; i++) {
      final p = people[i];
      if (i == e.youIndex) {
        hasYou = true;
        yourTotal += p.nominal.round();
        if (p.isPaid) yourPaid += p.nominal.round();
      } else {
        friendsTotal++;
        if (p.isPaid) {
          friendsPaid++;
          friendsPaidAmount += p.nominal.round();
        }
      }
    }
  }

  return _Summary(
    total: total,
    count: list.length,
    yourShare: yourTotal,
    yourPaidPercent: yourTotal == 0 ? 0 : (yourPaid * 100 / yourTotal).round(),
    hasYou: hasYou,
    friendsPaidAmount: friendsPaidAmount,
    friendsPaid: friendsPaid,
    friendsTotal: friendsTotal,
  );
}

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _searchCtrl = TextEditingController();

  _Status _status = _Status.semua;
  _Period _period = _Period.semua;
  DateTimeRange? _range;
  _Sort _sort = _Sort.terbaru;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      _refreshBills();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshBills() async {
    await context.read<SplitBillProvider>().loadBillsWithSync(
          fromMap: BillModel.fromJson,
        );
  }

  String? _myName(AuthProvider auth) {
    final name = auth.userName?.trim();
    if (name != null && name.isNotEmpty) return name.toLowerCase();
    final email = auth.userEmail?.trim();
    if (email != null && email.contains('@')) {
      return email.split('@').first.toLowerCase();
    }
    return null;
  }

  _Entry _toEntry(BillModel b, String? me) {
    final paid = b.peserta.where((p) => p.isPaid).length;
    return _Entry(
      bill: b,
      date: b.tanggal.toLocal(),
      total: b.total.round(),
      paidCount: paid,
      memberCount: b.peserta.length,
      youIndex: _youIndex(b.peserta, me),
    );
  }

  bool _inPeriod(_Entry e, DateTime now) {
    switch (_period) {
      case _Period.semua:
        return true;
      case _Period.bulanIni:
        return e.date.year == now.year && e.date.month == now.month;
      case _Period.rentang:
        final r = _range;
        if (r == null) return true;
        final day = DateTime(e.date.year, e.date.month, e.date.day);
        final start = DateTime(r.start.year, r.start.month, r.start.day);
        final end = DateTime(r.end.year, r.end.month, r.end.day);
        return !day.isBefore(start) && !day.isAfter(end);
    }
  }

  bool _matchesQuery(_Entry e, String q) {
    if (q.isEmpty) return true;
    if (e.bill.judul.toLowerCase().contains(q)) return true;
    return e.bill.peserta.any((p) => p.nama.toLowerCase().contains(q));
  }

  int _compare(_Entry a, _Entry b) {
    switch (_sort) {
      case _Sort.terbaru:
        return b.date.compareTo(a.date);
      case _Sort.terlama:
        return a.date.compareTo(b.date);
      case _Sort.terbesar:
        return b.total.compareTo(a.total);
      case _Sort.terkecil:
        return a.total.compareTo(b.total);
    }
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _range,
      helpText: 'Pilih rentang tanggal',
      saveText: 'Terapkan',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _range = picked;
      _period = _Period.rentang;
    });
  }

  Future<void> _openSortSheet() async {
    final picked = await showModalBottomSheet<_Sort>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final text = Theme.of(ctx).textTheme;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text('Urutkan tagihan',
                    style: text.titleMedium?.copyWith(fontSize: 20)),
              ),
              for (final s in _Sort.values)
                ListTile(
                  title: Text(s.label),
                  trailing: s == _sort ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(ctx, s),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    setState(() => _sort = picked);
  }

  void _toggleDateSort() {
    setState(() {
      _sort = _sort == _Sort.terbaru ? _Sort.terlama : _Sort.terbaru;
    });
  }

  void _resetFilters() {
    _searchCtrl.clear();
    setState(() {
      _status = _Status.semua;
      _period = _Period.semua;
      _range = null;
    });
  }

  String get _rangeLabel {
    final r = _range;
    if (r == null) return 'Pilih Tanggal';
    return '${r.start.day} ${_monthsShort[r.start.month - 1]}'
        ' – ${r.end.day} ${_monthsShort[r.end.month - 1]}';
  }

  String get _summaryTitle {
    switch (_period) {
      case _Period.bulanIni:
        return 'TOTAL SPLIT BILL BULAN INI';
      case _Period.semua:
        return 'TOTAL SPLIT BILL';
      case _Period.rentang:
        return 'TOTAL SPLIT BILL PERIODE INI';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final isDark = theme.brightness == Brightness.dark;
    final muted = cs.onSurface.withValues(alpha: 0.65);
    final bg = isDark ? cs.surface : const Color(0xFFFAFAFF);

    final auth = context.watch<AuthProvider>();
    final provider = context.watch<SplitBillProvider>();
    final me = _myName(auth);
    final now = DateTime.now();
    final query = _searchCtrl.text.trim().toLowerCase();

    final all = provider.bills.map((b) => _toEntry(b, me)).toList();
    final shown = all
        .where((e) => _inPeriod(e, now))
        .where((e) => _matchesQuery(e, query))
        .where((e) {
          switch (_status) {
            case _Status.semua:
              return true;
            case _Status.belumLunas:
              return !e.isPaid;
            case _Status.lunas:
              return e.isPaid;
          }
        })
        .toList()
      ..sort(_compare);

    // Kelompokkan per bulan. Urutan bulan mengikuti urutan tanggal.
    final groups = <DateTime, List<_Entry>>{};
    for (final e in shown) {
      groups
          .putIfAbsent(DateTime(e.date.year, e.date.month), () => [])
          .add(e);
    }
    final monthKeys = groups.keys.toList()
      ..sort((a, b) =>
          _sort == _Sort.terlama ? a.compareTo(b) : b.compareTo(a));

    final isInitialLoading = provider.isLoading && all.isEmpty;

    Widget content;
    if (isInitialLoading) {
      content = const _SkeletonList();
    } else if (all.isEmpty) {
      content = const _EmptyState(
        title: 'Belum Ada Riwayat Tagihan',
        description: 'Semua riwayat split bill Anda akan ditampilkan disini.',
      );
    } else if (shown.isEmpty) {
      content = _EmptyState(
        title: 'Tidak ada tagihan yang cocok',
        description:
            'Coba ubah kata kunci, status, atau periode untuk melihat tagihan lain.',
        actionLabel: 'Tampilkan semua',
        onAction: _resetFilters,
      );
    } else {
      final summary = _summarize(shown);
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SummaryCard(title: _summaryTitle, summary: summary),
          for (final key in monthKeys) ...[
            const SizedBox(height: 24),
            _MonthHeader(
              label: _monthLong(key),
              count: groups[key]!.length,
              total: groups[key]!.fold<int>(0, (s, e) => s + e.total),
            ),
            const SizedBox(height: 12),
            for (final e in groups[key]!)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _HistoryCard(
                  entry: e,
                  onTap: () async {
                    await Navigator.pushNamed(
                      context,
                      AppRoutes.billDetail,
                      arguments: e.bill.id,
                    );
                    if (!mounted) return;
                    await _refreshBills();
                  },
                ),
              ),
          ],
        ],
      );
    }

    return Scaffold(
      backgroundColor: bg,
      bottomNavigationBar: _BottomNav(
        onHome: () => Navigator.of(context).popUntil(
          (route) => route.settings.name == AppRoutes.home || route.isFirst,
        ),
        onProfile: () =>
            Navigator.pushReplacementNamed(context, AppRoutes.profile),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
              decoration: BoxDecoration(
                color: bg,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Text(
                'Riwayat Split Bill',
                style: text.titleMedium?.copyWith(fontSize: 20),
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refreshBills,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  children: [
                    _SearchBar(
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                      onFilter: _openSortSheet,
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Flexible(
                          child: _PeriodChip(
                            label: 'Bulan Ini (${_monthShort(now)})',
                            icon: Icons.calendar_today_outlined,
                            selected: _period == _Period.bulanIni,
                            onTap: () => setState(() {
                              _period = _period == _Period.bulanIni
                                  ? _Period.semua
                                  : _Period.bulanIni;
                            }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: _PeriodChip(
                            label: _rangeLabel,
                            trailing: Icons.arrow_drop_down,
                            selected: _period == _Period.rentang,
                            onTap: _pickRange,
                          ),
                        ),
                        const SizedBox(width: 8),
                        _SortButton(
                          ascending: _sort == _Sort.terlama,
                          onTap: _toggleDateSort,
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _StatusTabs(
                      value: _status,
                      segmented: all.isNotEmpty,
                      onChanged: (v) => setState(() => _status = v),
                    ),
                    const SizedBox(height: 20),
                    content,
                    if (!isInitialLoading && all.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Center(
                          child: Text(
                            '${shown.length} dari ${all.length} tagihan',
                            style: text.bodySmall?.copyWith(color: muted),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.onChanged,
    required this.onFilter,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onFilter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = cs.onSurface.withValues(alpha: 0.65);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.only(left: 18, right: 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E232C) : Colors.white,
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(Icons.search, color: muted),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Cari nama tempat atau teman...',
                hintStyle: theme.textTheme.bodyMedium?.copyWith(color: muted),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Urutkan',
            onPressed: onFilter,
            icon: Icon(Icons.tune, color: muted),
          ),
        ],
      ),
    );
  }
}

class _PeriodChip extends StatelessWidget {
  const _PeriodChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.trailing,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final extra = theme.extension<SplitInColors>()!;
    final fg = selected ? cs.onPrimary : cs.onSurface.withValues(alpha: 0.8);

    return Material(
      color: selected ? cs.primary : extra.inputFill,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: fg,
                  ),
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 2),
                Icon(trailing, size: 18, color: fg),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SortButton extends StatelessWidget {
  const _SortButton({required this.ascending, required this.onTap});

  final bool ascending;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final extra = theme.extension<SplitInColors>()!;

    return Tooltip(
      message: ascending ? 'Terlama dulu' : 'Terbaru dulu',
      child: Material(
        color: extra.inputFill,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: const SizedBox(
            width: 44,
            height: 44,
            child: Icon(Icons.swap_vert, size: 20),
          ),
        ),
      ),
    );
  }
}

/// Tab status. Kalau sudah ada data: segmented (Screen 09). Kalau kosong:
/// pill terpisah (Screen 08).
class _StatusTabs extends StatelessWidget {
  const _StatusTabs({
    required this.value,
    required this.segmented,
    required this.onChanged,
  });

  final _Status value;
  final bool segmented;
  final ValueChanged<_Status> onChanged;

  static const _labels = {
    _Status.semua: 'Semua',
    _Status.belumLunas: 'Belum Lunas',
    _Status.lunas: 'Lunas',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final extra = theme.extension<SplitInColors>()!;

    if (segmented) {
      return Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: extra.inputFill,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          children: [
            for (final s in _Status.values)
              Expanded(
                child: Material(
                  color: s == value ? cs.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => onChanged(s),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Center(
                        child: Text(
                          _labels[s]!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: s == value
                                ? cs.onPrimary
                                : cs.onSurface.withValues(alpha: 0.75),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final s in _Status.values)
          Material(
            color: s == value ? cs.primary : extra.inputFill,
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => onChanged(s),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                child: Text(
                  _labels[s]!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: s == value
                        ? cs.onPrimary
                        : cs.onSurface.withValues(alpha: 0.75),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.title, required this.summary});

  final String title;
  final _Summary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final muted = cs.onSurface.withValues(alpha: 0.65);

    final friendsLine = summary.friendsTotal == 0
        ? 'Belum ada teman'
        : '${summary.friendsPaid} dari ${summary.friendsTotal} teman';
    final yourLine = summary.hasYou
        ? 'Terbayar ${summary.yourPaidPercent}%'
        : 'Belum ada bagianmu';

    return ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: Container(
        color: extra.mint,
        child: Stack(
          children: [
            Positioned(
              right: -40,
              bottom: -50,
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color.lerp(extra.mint, Colors.black, 0.06),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: text.labelSmall
                        ?.copyWith(letterSpacing: 0.8, color: muted),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _rp(summary.total),
                            style: text.headlineMedium?.copyWith(fontSize: 32),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: cs.surface.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text('${summary.count} Transaksi',
                            style: text.labelSmall),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _MiniStat(
                            label: 'Bagian Kamu',
                            value: _rp(summary.yourShare),
                            caption: yourLine,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _MiniStat(
                            label: 'Sudah Dibayar Teman',
                            value: _rp(summary.friendsPaidAmount),
                            caption: friendsLine,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.caption,
  });

  final String label;
  final String value;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.65);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.bodySmall?.copyWith(color: muted)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: text.titleMedium?.copyWith(fontSize: 20)),
          ),
          const SizedBox(height: 2),
          Text(caption, style: text.bodySmall?.copyWith(color: muted)),
        ],
      ),
    );
  }
}

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({
    required this.label,
    required this.count,
    required this.total,
  });

  final String label;
  final int count;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.65);

    return Row(
      children: [
        Flexible(
          child: Text(label,
              overflow: TextOverflow.ellipsis,
              style: text.titleMedium?.copyWith(fontSize: 20)),
        ),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: extra.inputFill,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text('$count Tagihan', style: text.labelSmall),
        ),
        const Spacer(),
        Text(_rp(total), style: text.bodyMedium?.copyWith(color: muted)),
      ],
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.entry, required this.onTap});

  final _Entry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;

    // Mockup: Belum Lunas = hijau mint, Lunas = krem.
    final tint = entry.isPaid ? extra.beige : extra.mint;
    final title = entry.bill.judul.trim().isNotEmpty
        ? entry.bill.judul.trim()
        : 'Tagihan';

    final String membersLabel;
    final IconData membersIcon;
    if (entry.memberCount == 0) {
      membersLabel = 'Belum ada anggota';
      membersIcon = Icons.group_outlined;
    } else if (entry.isPaid) {
      membersLabel = 'Lunas • ${entry.memberCount} orang';
      membersIcon = Icons.check_circle_outline;
    } else {
      membersLabel = '${entry.paidCount}/${entry.memberCount} orang lunas';
      membersIcon = Icons.group_outlined;
    }

    return Material(
      color: tint,
      borderRadius: BorderRadius.circular(32),
      child: InkWell(
        borderRadius: BorderRadius.circular(32),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _StatusBadge(
                    isPaid: entry.isPaid,
                    memberCount: entry.memberCount,
                  ),
                  Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: cs.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.north_east, size: 22, color: cs.onPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(title, style: text.titleMedium?.copyWith(fontSize: 22)),
              const SizedBox(height: 4),
              Text(_rp(entry.total),
                  style: text.headlineMedium?.copyWith(fontSize: 28)),
              const SizedBox(height: 20),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _InfoChip(_shortDate(entry.date)),
                  _InfoChip(membersLabel, icon: membersIcon),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.isPaid, required this.memberCount});

  final bool isPaid;
  final int memberCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final label = memberCount == 0
        ? 'Belum ada anggota'
        : isPaid
            ? 'Lunas'
            : 'Belum Lunas';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: isPaid ? cs.surface : cs.primary,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isPaid)
            Icon(Icons.check_circle_outline, size: 16, color: cs.onSurface)
          else
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: cs.error.withValues(alpha: 0.7),
                shape: BoxShape.circle,
              ),
            ),
          const SizedBox(width: 8),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w500,
              color: isPaid ? cs.onSurface : cs.onPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip(this.label, {this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18),
            const SizedBox(width: 6),
          ],
          Text(label, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.title,
    required this.description,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String description;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.65);

    return Padding(
      padding: const EdgeInsets.only(top: 56),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: extra.inputFill,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.receipt_long_outlined,
                size: 28, color: theme.colorScheme.onSurface),
          ),
          const SizedBox(height: 20),
          Text(
            title,
            textAlign: TextAlign.center,
            style: text.titleMedium?.copyWith(fontSize: 20),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              description,
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: muted),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

/// Kerangka muat (Screen 09: loading state) dengan denyut halus.
class _SkeletonList extends StatefulWidget {
  const _SkeletonList();

  @override
  State<_SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<_SkeletonList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final extra = Theme.of(context).extension<SplitInColors>()!;

    return FadeTransition(
      opacity: Tween<double>(begin: 0.45, end: 1).animate(_ctrl),
      child: Column(
        children: [
          for (final h in const [150.0, 190.0, 190.0])
            Container(
              height: h,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: extra.inputFill,
                borderRadius: BorderRadius.circular(32),
              ),
            ),
        ],
      ),
    );
  }
}

/// Bottom nav: Beranda, Riwayat (aktif), Profil.
class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.onHome, required this.onProfile});

  final VoidCallback onHome;
  final VoidCallback onProfile;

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
                selected: true,
                onTap: () {},
              ),
              _NavItem(
                icon: Icons.account_circle_outlined,
                label: 'Profil',
                onTap: onProfile,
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