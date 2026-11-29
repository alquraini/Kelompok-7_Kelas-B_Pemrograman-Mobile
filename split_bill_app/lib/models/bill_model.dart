import 'participant_model.dart';

class BillModel {
  final String id;
  final String judul;
  final DateTime tanggal;
  final double total;
  final double persentasePajak;
  final double persentaseLayanan;
  final double voucher;
  final double pembulatanKasir;
  final List items;
  final List<ParticipantModel> peserta;
  final bool isLunas;
  final String userId;

  const BillModel({
    required this.id,
    required this.judul,
    required this.tanggal,
    required this.total,
    this.persentasePajak = 0.0,
    this.persentaseLayanan = 0.0,
    this.voucher = 0.0,
    this.pembulatanKasir = 0.0,
    this.items = const [],
    this.peserta = const [],
    this.isLunas = false,
    required this.userId,
  });

  factory BillModel.fromJson(Map<String, dynamic> json) {
    final rawParticipants = json['peserta'] ?? json['participants'];
    final parsedParticipants = <ParticipantModel>[];
    if (rawParticipants is List) {
      for (final item in rawParticipants) {
        if (item is Map) {
          parsedParticipants.add(
            ParticipantModel.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    final rawItems =
        json['items'] ?? json['itemPesanan'] ?? json['item_pesanan'];
    final parsedItems = [];
    if (rawItems is List) {
      for (final item in rawItems) {
        if (item is Map) {
          parsedItems.add(Map<String, dynamic>.from(item));
        }
      }
    }

    return BillModel(
      id: (json['id'] ?? '').toString(),
      judul: (json['judul'] ?? json['title'] ?? 'Tagihan').toString(),
      tanggal: _toDateTime(json['tanggal'] ?? json['createdAt']),
      total: _toDouble(json['total'] ?? json['totalAmount']),
      persentasePajak: _toDouble(
        json['persentasePajak'] ?? json['persentase_pajak'],
      ),
      persentaseLayanan: _toDouble(
        json['persentaseLayanan'] ?? json['persentase_layanan'],
      ),
      voucher: _toDouble(json['voucher'] ?? json['diskon'] ?? json['discount']),
      pembulatanKasir: _toDouble(
        json['pembulatanKasir'] ?? json['pembulatan_kasir'] ?? json['rounding'],
      ),
      items: parsedItems,
      peserta: parsedParticipants,
      isLunas: _toBool(json['isLunas'] ?? json['is_lunas']),
      userId: (json['userId'] ?? json['user_id'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'judul': judul,
      'tanggal': tanggal.toIso8601String(),
      'total': total,
      'persentasePajak': persentasePajak,
      'persentaseLayanan': persentaseLayanan,
      'voucher': voucher,
      'pembulatanKasir': pembulatanKasir,
      'items': items,
      'peserta': peserta.map((p) => p.toJson()).toList(),
      'isLunas': isLunas,
      'userId': userId,
    };
  }

  BillModel copyWith({
    String? id,
    String? judul,
    DateTime? tanggal,
    double? total,
    double? persentasePajak,
    double? persentaseLayanan,
    double? voucher,
    double? pembulatanKasir,
    List? items,
    List<ParticipantModel>? peserta,
    bool? isLunas,
    String? userId,
  }) {
    return BillModel(
      id: id ?? this.id,
      judul: judul ?? this.judul,
      tanggal: tanggal ?? this.tanggal,
      total: total ?? this.total,
      persentasePajak: persentasePajak ?? this.persentasePajak,
      persentaseLayanan: persentaseLayanan ?? this.persentaseLayanan,
      voucher: voucher ?? this.voucher,
      pembulatanKasir: pembulatanKasir ?? this.pembulatanKasir,
      items: items ?? this.items,
      peserta: peserta ?? this.peserta,
      isLunas: isLunas ?? this.isLunas,
      userId: userId ?? this.userId,
    );
  }

  /// Membagi nilai target secara proporsional tanpa selisih pembulatan dari total target.
  static List<double> distributeExact({
    required double targetTotal,
    required List<double> weights,
    int decimals = 2,
  }) {
    if (weights.isEmpty) return const [];
    final factor = _pow10(decimals);
    final totalCents = (targetTotal * factor).round();

    final positiveWeights = weights.map((w) => w < 0 ? 0.0 : w).toList();
    final sumWeights = positiveWeights.fold<double>(0.0, (a, b) => a + b);

    final effectiveWeights = sumWeights > 0
        ? positiveWeights
        : List<double>.filled(weights.length, 1.0);
    final effectiveSum =
        effectiveWeights.fold<double>(0.0, (a, b) => a + b);

    final rawShares = effectiveWeights
        .map((w) => (totalCents * w) / effectiveSum)
        .toList();
    final flooredCents = rawShares.map((r) => r.floor()).toList();
    final remainderCents =
        totalCents - flooredCents.fold<int>(0, (a, b) => a + b);

    final indices = List<int>.generate(weights.length, (i) => i)
      ..sort((a, b) {
        final fracA = rawShares[a] - flooredCents[a];
        final fracB = rawShares[b] - flooredCents[b];
        return fracB.compareTo(fracA);
      });

    for (var i = 0; i < remainderCents && i < indices.length; i++) {
      flooredCents[indices[i]] += 1;
    }

    return flooredCents.map((c) => c / factor).toList();
  }

  static int _pow10(int exp) {
    var result = 1;
    for (var i = 0; i < exp; i++) {
      result *= 10;
    }
    return result;
  }

  static double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) {
      if (value.isNaN || value.isInfinite) return 0.0;
      return value.toDouble();
    }
    final cleaned = value.toString().replaceAll(',', '').trim();
    final parsed = double.tryParse(cleaned);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) return 0.0;
    return parsed;
  }

  static bool _toBool(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final lower = value.toLowerCase().trim();
      return lower == 'true' || lower == '1' || lower == 'yes';
    }
    return false;
  }

  static DateTime _toDateTime(dynamic value) {
    if (value is DateTime) return value;
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    if (value is String && value.trim().isNotEmpty) {
      return DateTime.tryParse(value.trim()) ?? DateTime.now();
    }
    if (value != null) {
      try {
        final dt = (value as dynamic).toDate();
        if (dt is DateTime) return dt;
      } catch (_) {}
    }
    return DateTime.now();
  }
}