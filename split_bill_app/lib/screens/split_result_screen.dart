import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../core/theme/app_theme.dart';
import '../models/bill_model.dart';
import '../models/participant_model.dart';
import '../providers/app_routes.dart';
import '../providers/auth_provider.dart';
import '../services/local_db_service.dart';
import '../services/share_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

String _rp(int v) {
  final s = v
      .toString()
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return 'Rp $s';
}

String _two(int n) => n.toString().padLeft(2, '0');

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

const _monthsShort = [
  'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
  'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
];

String _shortDate(DateTime d) {
  final l = d.toLocal();
  return '${l.day} ${_monthsShort[l.month - 1]} ${l.year}';
}

/// "14:30 WIB" dari teks ISO-8601, atau null kalau kosong/tidak valid.
String? _timeLabel(String? iso) {
  if (iso == null || iso.trim().isEmpty) return null;
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return null;
  return '${_two(dt.hour)}:${_two(dt.minute)} ${_zone(dt)}';
}

String _initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((e) => e.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) {
    final w = parts.first;
    return (w.length >= 2 ? w.substring(0, 2) : w).toUpperCase();
  }
  return (parts[0][0] + parts[1][0]).toUpperCase();
}

/// "8820192831" -> "8820 1928 31". Selain angka dibiarkan apa adanya.
String _groupNumber(String raw) {
  final s = raw.trim();
  if (s.isEmpty || !RegExp(r'^\d+$').hasMatch(s)) return s;
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && i % 4 == 0) b.write(' ');
    b.write(s[i]);
  }
  return b.toString();
}

double _num(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse((v?.toString() ?? '').replaceAll(',', '')) ?? 0.0;
}

/// Aturan pemecahan nama sama dengan layar Input Split Bill.
List<String> _splitNames(String raw) {
  final parts = raw
      .split(RegExp(r'\s*(?:&|,|\bdan\b)\s*', caseSensitive: false))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  return parts.isEmpty ? [raw.trim()] : parts;
}

String? _accountInfo(AuthProvider auth) {
  final a = auth.defaultPaymentAccount;
  if (a == null) return null;
  final label = (a['label'] ?? '').toString().trim();
  final number = (a['nomorAkun'] ?? '').toString().trim();
  final owner = (a['atasNama'] ?? '').toString().trim();
  if (number.isEmpty) return null;
  return [
    '$label $number'.trim(),
    if (owner.isNotEmpty) 'a.n. $owner',
  ].join('\n');
}

/// Satu baris menu milik satu orang (bagian dari menu bersama bila perlu).
class _Line {
  const _Line(this.label, this.amount, this.sharedWith);

  final String label;
  final int amount;
  final int sharedWith; // 1 = pribadi, >1 = menu patungan
}

/// Satu peserta beserta menu yang dia tanggung.
class _Person {
  _Person(this.p);

  final ParticipantModel p;
  final List<_Line> lines = [];

  int get itemsTotal => lines.fold<int>(0, (s, l) => s + l.amount);

  /// Selisih nominal akhir terhadap menu: pajak, layanan, voucher, pembulatan.
  int get adjust => p.nominal.round() - itemsTotal;
}

/// Petakan item struk ke peserta lewat nama (item.person), sama seperti saat
/// peserta dibuat di layar Input Split Bill.
List<_Person> _buildPeople(BillModel bill) {
  final people = [for (final p in bill.peserta) _Person(p)];
  final byName = <String, _Person>{
    for (final x in people) x.p.nama.trim().toLowerCase(): x,
  };

  for (final raw in bill.items) {
    if (raw is! Map) continue;
    final name =
        (raw['name'] ?? raw['judul'] ?? raw['nama'] ?? 'Item').toString().trim();
    final qtyRaw = _num(raw['qty'] ?? raw['jumlah'] ?? 1).round();
    final qty = qtyRaw < 1 ? 1 : qtyRaw;
    final total = (raw['total'] != null
            ? _num(raw['total'])
            : _num(raw['price'] ?? raw['harga'] ?? raw['hargaSatuan']) * qty)
        .round();

    final names = _splitNames(
      (raw['person'] ?? raw['pemesan'] ?? '').toString(),
    );
    final base = total ~/ names.length;
    final remainder = total - base * names.length;

    for (var i = 0; i < names.length; i++) {
      final owner = byName[names[i].toLowerCase()];
      if (owner == null) continue;
      final label = '${qty > 1 ? '$qty× ' : ''}'
          '${name.isEmpty ? 'Item' : name}'
          '${names.length > 1 ? ' [Shared]' : ''}';
      owner.lines.add(_Line(label, base + (i < remainder ? 1 : 0), names.length));
    }
  }
  return people;
}

class SplitResultScreen extends StatefulWidget {
  const SplitResultScreen({super.key});

  @override
  State<SplitResultScreen> createState() => _SplitResultScreenState();
}

class _SplitResultScreenState extends State<SplitResultScreen> {
  bool _initializedFromRoute = false;
  bool _isLoading = true;
  BillModel? _bill;

  bool _bannerVisible = true;
  bool _qrisOpen = true;
  final Set<String> _saving = {};

  /// TODO(backend): isi dari foto QRIS pribadi (image_picker + Firebase
  /// Storage) setelah tersedia di AuthProvider. Sama dengan di Profil.
  ImageProvider? get _qrisImage => context.watch<AuthProvider>().qrisImage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initializedFromRoute) return;
    _initializedFromRoute = true;
    final arg = ModalRoute.of(context)?.settings.arguments;
    _load(arg is String ? arg : null);
  }

  Future<void> _load(String? billId, {bool silent = false}) async {
    if (!silent) setState(() => _isLoading = true);

    try {
      Map<String, dynamic>? map;
      if (billId != null && billId.trim().isNotEmpty) {
        final cleanId = billId.trim();
        if (kIsWeb) {
          final doc = await FirebaseFirestore.instance
              .collection('bills')
              .doc(cleanId)
              .get();
          if (doc.exists && doc.data() != null) {
            map = <String, dynamic>{
              ...doc.data()!,
              'id': doc.id,
            };
          }
        } else {
          map = await LocalDbService.instance.getBillById(cleanId);
        }
      }
      if (!mounted) return;
      setState(() {
        _bill = map == null ? null : BillModel.fromJson(map);
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _toast('Gagal memuat hasil split bill: $e');
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String? _myName(AuthProvider auth) {
    final name = auth.userName?.trim();
    return (name == null || name.isEmpty) ? null : name.toLowerCase();
  }

  bool _isYou(ParticipantModel p, String? me) =>
      p.isYou || (me != null && p.nama.trim().toLowerCase() == me);

  Future<void> _togglePaid(_Person x, bool value) async {
    final bill = _bill;
    if (bill == null || _saving.contains(x.p.id)) return;

    setState(() => _saving.add(x.p.id));
    try {
      BillModel updated;
      if (kIsWeb) {
        final paidAtIso = value ? DateTime.now().toIso8601String() : null;
        final updatedParticipants = bill.peserta.map((p) {
          if (p.id == x.p.id) {
            return p.copyWith(
              isPaid: value,
              metodeBayar: p.metodeBayar.isNotEmpty ? p.metodeBayar : 'Cash',
              waktuBayar: paidAtIso,
              clearWaktuBayar: !value,
            );
          }
          return p;
        }).toList();

        final allPaid = updatedParticipants.isNotEmpty &&
            updatedParticipants.every((p) => p.isPaid);

        updated = bill.copyWith(
          peserta: updatedParticipants,
          isLunas: allPaid,
        );

        final payload = Map<String, dynamic>.from(updated.toJson())
          ..remove('id');
        await FirebaseFirestore.instance
            .collection('bills')
            .doc(bill.id)
            .set(payload, SetOptions(merge: true));
      } else {
        updated = await LocalDbService.instance.saveParticipantStatusLocalFirst(
          billId: bill.id,
          participantId: x.p.id,
          targetPaid: value,
          metodeBayar: x.p.metodeBayar.isNotEmpty ? x.p.metodeBayar : 'Cash',
          waktuBayar: value ? DateTime.now().toIso8601String() : null,
        );
      }

      if (!mounted) return;
      setState(() => _bill = updated);
    } catch (e) {
      if (!mounted) return;
      _toast('Gagal menyimpan status pembayaran: $e');
    } finally {
      if (mounted) setState(() => _saving.remove(x.p.id));
    }
  }

  Future<void> _copyPerson(_Person x) async {
    final bill = _bill;
    if (bill == null) return;
    final info = _accountInfo(context.read<AuthProvider>());

    await ShareService.copyIndividualBillText(
      bill: bill,
      participant: x.p,
      items: [
        for (final l in x.lines)
          BillLineItem(name: l.label, price: l.amount.toDouble()),
      ],
      paymentAccountInfo: info,
    );
    if (!mounted) return;
    _toast('Nota ${x.p.nama} disalin');
  }

  Future<void> _shareAll() async {
    final bill = _bill;
    if (bill == null) return;
    final info = _accountInfo(context.read<AuthProvider>());
    final people = _buildPeople(bill);

    try {
      await ShareService.shareBillSummary(
        bill,
        participantItems: {
          for (final x in people)
            x.p.id: [
              for (final l in x.lines)
                BillLineItem(name: l.label, price: l.amount.toDouble()),
            ],
        },
        paymentAccountInfo: info,
      );
    } catch (e) {
      if (!mounted) return;
      _toast('Gagal membagikan tagihan: $e');
    }
  }

  Future<void> _copyAccountNumber(String number) async {
    await Clipboard.setData(ClipboardData(text: number));
    if (!mounted) return;
    _toast('Nomor rekening disalin');
  }

  Future<void> _openDetail() async {
    final bill = _bill;
    if (bill == null) return;
    await Navigator.pushNamed(
      context,
      AppRoutes.billDetail,
      arguments: bill.id,
    );
    if (!mounted) return;
    await _load(bill.id, silent: true);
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
    final me = _myName(auth);
    final bill = _bill;
    final people = bill == null ? const <_Person>[] : _buildPeople(bill);
    final paidCount = people.where((x) => x.p.isPaid).length;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 0,
        leading: IconButton(
          tooltip: 'Kembali',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.maybePop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Hasil Split Bill',
                style: text.titleMedium?.copyWith(fontSize: 20)),
            Text('Ringkasan Pembagian',
                style: text.bodySmall?.copyWith(color: muted)),
          ],
        ),
        actions: [
          if (bill != null)
            PopupMenuButton<String>(
              tooltip: 'Menu',
              icon: const Icon(Icons.more_vert),
              onSelected: (v) {
                if (v == 'detail') _openDetail();
                if (v == 'share') _shareAll();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'detail', child: Text('Rincian pembayaran')),
                PopupMenuItem(value: 'share', child: Text('Bagikan tagihan')),
              ],
            ),
          Padding(
            padding: const EdgeInsets.only(right: 16, left: 4),
            child: Material(
              color: cs.primary,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => Navigator.pushNamed(context, AppRoutes.profile),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Icon(Icons.person_outline,
                      size: 22, color: cs.onPrimary),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: bill == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: FilledButton.icon(
                  onPressed: _shareAll,
                  icon: const Icon(Icons.chat_outlined),
                  label: const Text('Bagikan Tagihan ke WhatsApp'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                ),
              ),
            ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : bill == null
              ? const _NotFound()
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [
                    if (_bannerVisible) ...[
                      _SuccessBanner(
                        onClose: () => setState(() => _bannerVisible = false),
                      ),
                      const SizedBox(height: 16),
                    ],
                    _SummaryCard(
                      title: bill.judul,
                      date: _shortDate(bill.tanggal),
                      total: bill.total.round(),
                      splitCount: bill.peserta.length,
                      itemCount: bill.items.length,
                    ),
                    const SizedBox(height: 28),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Rincian per Orang',
                            style: text.titleMedium?.copyWith(fontSize: 20)),
                        Text('$paidCount dari ${people.length} Lunas',
                            style: text.bodySmall?.copyWith(color: muted)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (people.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text('Belum ada peserta pada tagihan ini.',
                              style: text.bodyMedium?.copyWith(color: muted)),
                        ),
                      ),
                    for (var i = 0; i < people.length; i++) ...[
                      _PersonCard(
                        person: people[i],
                        colorIndex: i,
                        isYou: _isYou(people[i].p, me),
                        saving: _saving.contains(people[i].p.id),
                        onToggle: (v) => _togglePaid(people[i], v),
                        onCopy: () => _copyPerson(people[i]),
                      ),
                      const SizedBox(height: 16),
                    ],
                    const SizedBox(height: 8),
                    _TransferCard(
                      account: auth.defaultPaymentAccount,
                      qrisImage: _qrisImage,
                      qrisOpen: _qrisOpen,
                      onToggleQris: () =>
                          setState(() => _qrisOpen = !_qrisOpen),
                      onCopyNumber: _copyAccountNumber,
                      onOpenProfile: () =>
                          Navigator.pushNamed(context, AppRoutes.profile),
                    ),
                  ],
                ),
    );
  }
}

class _SuccessBanner extends StatelessWidget {
  const _SuccessBanner({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final extra = theme.extension<SplitInColors>()!;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 6, 6, 6),
      decoration: BoxDecoration(
        color: extra.mint,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Perhitungan berhasil dibagi adil & presisi!',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          IconButton(
            tooltip: 'Tutup',
            visualDensity: VisualDensity.compact,
            onPressed: onClose,
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.title,
    required this.date,
    required this.total,
    required this.splitCount,
    required this.itemCount,
  });

  final String title;
  final String date;
  final int total;
  final int splitCount;
  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final muted = cs.onSurface.withValues(alpha: 0.65);
    final digits = _rp(total).substring(3); // buang awalan "Rp "

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: extra.mint,
        borderRadius: BorderRadius.circular(32),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title.trim().isEmpty ? 'Tagihan' : title.trim(),
              style: text.headlineMedium?.copyWith(fontSize: 28)),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.calendar_today_outlined, size: 16, color: muted),
              const SizedBox(width: 6),
              Text(date, style: text.bodyMedium?.copyWith(color: muted)),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: cs.surface.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Total Keseluruhan Tagihan',
                    style: text.bodySmall?.copyWith(color: muted)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Rp',
                          style: text.titleMedium
                              ?.copyWith(fontSize: 22, color: muted)),
                      const SizedBox(width: 6),
                      Text(digits,
                          style: text.headlineMedium?.copyWith(fontSize: 40)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Divider(height: 1, color: cs.onSurface.withValues(alpha: 0.1)),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _Meta(Icons.groups_outlined, '$splitCount Pembagian'),
                    Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: muted,
                        shape: BoxShape.circle,
                      ),
                    ),
                    _Meta(Icons.restaurant, '$itemCount Menu Item'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.75);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: muted),
        const SizedBox(width: 6),
        Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
      ],
    );
  }
}

class _CardShell extends StatelessWidget {
  const _CardShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E232C) : Colors.white,
        borderRadius: BorderRadius.circular(32),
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

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.person,
    required this.colorIndex,
    required this.isYou,
    required this.saving,
    required this.onToggle,
    required this.onCopy,
  });

  final _Person person;
  final int colorIndex;
  final bool isYou;
  final bool saving;
  final ValueChanged<bool> onToggle;
  final VoidCallback onCopy;

  String get _subtitle {
    final n = person.lines.length;
    final String head;
    if (n == 0) {
      head = 'Porsi tagihan';
    } else if (n == 1 && person.lines.first.sharedWith > 1) {
      head = '1 Shared menu (${person.lines.first.sharedWith} orang)';
    } else {
      head = '$n Menu item';
    }

    final p = person.p;
    if (isYou) return '$head • Dibayar kamu';
    if (p.isPaid && p.metodeBayar.isNotEmpty) {
      return '$head • via ${p.metodeBayar}';
    }
    return head;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final muted = cs.onSurface.withValues(alpha: 0.65);
    final p = person.p;
    final time = p.isPaid ? _timeLabel(p.waktuBayar) : null;

    final avatarColors = [extra.inputFill, extra.beige, extra.mint, extra.sky];
    final adjust = person.adjust;

    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: avatarColors[colorIndex % avatarColors.length],
                  shape: BoxShape.circle,
                ),
                child: Text(_initials(p.nama),
                    style: text.titleMedium?.copyWith(fontSize: 18)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.nama,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium?.copyWith(fontSize: 22)),
                    const SizedBox(height: 2),
                    Text(_subtitle,
                        style: text.bodySmall?.copyWith(color: muted)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_rp(p.nominal.round()),
                      style: text.titleMedium?.copyWith(fontSize: 18)),
                  if (time != null) ...[
                    const SizedBox(height: 2),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.schedule, size: 14, color: muted),
                        const SizedBox(width: 4),
                        Text(time,
                            style: text.bodySmall?.copyWith(color: muted)),
                      ],
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: extra.inputFill,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                if (person.lines.isEmpty)
                  _LineRow('Porsi tagihan', _rp(p.nominal.round()))
                else ...[
                  for (final l in person.lines)
                    _LineRow(l.label, _rp(l.amount)),
                  if (adjust != 0) ...[
                    Divider(
                        height: 12,
                        color: cs.onSurface.withValues(alpha: 0.1)),
                    _LineRow(
                      'Biaya Layanan & Diskon',
                      '${adjust < 0 ? '-' : '+'}${_rp(adjust.abs())}'
                      '${adjust < 0 ? ' (Net)' : ''}',
                      muted: true,
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Container(
                padding: const EdgeInsets.only(left: 14),
                decoration: BoxDecoration(
                  color: p.isPaid ? extra.mint : extra.inputFill,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Lunas',
                        style: text.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: cs.onSurface.withValues(alpha: 0.8))),
                    const SizedBox(width: 4),
                    Switch(
                      value: p.isPaid,
                      onChanged: saving ? null : onToggle,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Material(
                color: extra.inputFill,
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: onCopy,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.content_copy_outlined, size: 18),
                        const SizedBox(width: 8),
                        Text('Salin',
                            style: text.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w500)),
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

class _LineRow extends StatelessWidget {
  const _LineRow(this.label, this.value, {this.muted = false});

  final String label;
  final String value;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: cs.onSurface.withValues(alpha: muted ? 0.65 : 0.85),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 12),
          Text(value, style: style),
        ],
      ),
    );
  }
}

class _TransferCard extends StatelessWidget {
  const _TransferCard({
    required this.account,
    required this.qrisImage,
    required this.qrisOpen,
    required this.onToggleQris,
    required this.onCopyNumber,
    required this.onOpenProfile,
  });

  final Map<String, dynamic>? account;
  final ImageProvider? qrisImage;
  final bool qrisOpen;
  final VoidCallback onToggleQris;
  final ValueChanged<String> onCopyNumber;
  final VoidCallback onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final text = theme.textTheme;
    final extra = theme.extension<SplitInColors>()!;
    final muted = cs.onSurface.withValues(alpha: 0.65);

    final label = (account?['label'] ?? '').toString().trim();
    final number = (account?['nomorAkun'] ?? '').toString().trim();
    final owner = (account?['atasNama'] ?? '').toString().trim();
    final isDefault = account?['isDefault'] == true;
    final hasAccount = number.isNotEmpty;

    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: extra.beige,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.account_balance_wallet_outlined,
                    size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text('Tujuan Transfer (Kamu)',
                    style: text.titleMedium?.copyWith(fontSize: 18)),
              ),
              if (hasAccount && isDefault)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: extra.inputFill,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text('Default', style: text.labelSmall),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (hasAccount)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: extra.inputFill,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: cs.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      (label.length > 4 ? label.substring(0, 4) : label)
                          .toUpperCase(),
                      style: text.labelSmall?.copyWith(
                        color: cs.onPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_groupNumber(number),
                            style: text.titleMedium?.copyWith(fontSize: 18)),
                        if (owner.isNotEmpty)
                          Text('a.n. $owner',
                              style:
                                  text.bodySmall?.copyWith(color: muted)),
                      ],
                    ),
                  ),
                  Material(
                    color: cs.surface,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => onCopyNumber(number),
                      child: const SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(Icons.content_copy_outlined, size: 20),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: extra.inputFill,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Belum ada rekening atau e-wallet',
                      style: text.titleMedium?.copyWith(fontSize: 16)),
                  const SizedBox(height: 4),
                  Text(
                    'Tambahkan agar teman bisa langsung membayar ke kamu.',
                    style: text.bodySmall?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: onOpenProfile,
                    child: const Text('Atur di Profil'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Divider(height: 1, color: cs.onSurface.withValues(alpha: 0.1)),
          InkWell(
            onTap: onToggleQris,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  const Icon(Icons.qr_code_2, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('QRIS Dinamis (Siap Scan)',
                        style: text.titleMedium?.copyWith(fontSize: 16)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: qrisImage != null ? extra.mint : extra.inputFill,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(qrisImage != null ? 'Aktif' : 'Belum aktif',
                        style: text.labelSmall),
                  ),
                  const SizedBox(width: 6),
                  AnimatedRotation(
                    turns: qrisOpen ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(Icons.keyboard_arrow_down),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: !qrisOpen
                ? const SizedBox(width: double.infinity)
                : Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: extra.inputFill,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: qrisImage != null
                        ? Center(
                            child: Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: Image(
                                image: qrisImage!,
                                width: 220,
                                height: 220,
                                fit: BoxFit.contain,
                              ),
                            ),
                          )
                        : Column(
                            children: [
                              Icon(Icons.qr_code_2, size: 48, color: muted),
                              const SizedBox(height: 8),
                              Text('QRIS belum diatur',
                                  style:
                                      text.titleMedium?.copyWith(fontSize: 16)),
                              const SizedBox(height: 4),
                              Text(
                                'Unggah foto QRIS di Profil agar teman bisa membayar dengan scan.',
                                textAlign: TextAlign.center,
                                style: text.bodySmall?.copyWith(color: muted),
                              ),
                              TextButton(
                                onPressed: onOpenProfile,
                                child: const Text('Buka Profil'),
                              ),
                            ],
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Tampil saat id tagihan tidak ada atau tagihan tidak ditemukan.
class _NotFound extends StatelessWidget {
  const _NotFound();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.65);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Hasil split bill tidak ditemukan',
              textAlign: TextAlign.center,
              style: text.titleMedium?.copyWith(fontSize: 20),
            ),
            const SizedBox(height: 8),
            Text(
              'Tagihan ini mungkin sudah dihapus atau belum tersimpan di perangkat.',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: muted),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.of(context).popUntil(
                (route) =>
                    route.settings.name == AppRoutes.home || route.isFirst,
              ),
              style: FilledButton.styleFrom(minimumSize: const Size(200, 52)),
              child: const Text('Kembali ke Beranda'),
            ),
          ],
        ),
      ),
    );
  }
}