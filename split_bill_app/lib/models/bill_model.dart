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

  factory BillModel.fromJson(Map<String, dynamic>? json) {
    final safeJson = json ?? const <String, dynamic>{};

    try {
      final rawParticipants = safeJson['peserta'] ?? safeJson['participants'];
      final parsedParticipants = <ParticipantModel>[];
      if (rawParticipants is List) {
        for (final item in rawParticipants) {
          try {
            if (item is Map) {
              parsedParticipants.add(
                ParticipantModel.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          } catch (_) {
            // Lewati data peserta yang rusak agar tidak menjatuhkan seluruh tagihan
          }
        }
      }

      final rawItems = safeJson['items'] ??
          safeJson['itemPesanan'] ??
          safeJson['item_pesanan'];
      final parsedItems = [];
      if (rawItems is List) {
        for (final item in rawItems) {
          try {
            if (item is Map) {
              parsedItems.add(_sanitizeItemMap(Map<String, dynamic>.from(item)));
            }
          } catch (_) {
            // Lewati item struk yang tidak valid
          }
        }
      }

      final rawTitle =
          (safeJson['judul'] ?? safeJson['title'] ?? '').toString().trim();
      final judulAman = rawTitle.isNotEmpty ? rawTitle : 'Tagihan';

      return BillModel(
        id: (safeJson['id'] ?? '').toString().trim(),
        judul: judulAman,
        tanggal: _toDateTime(safeJson['tanggal'] ?? safeJson['createdAt']),
        total: _toDouble(safeJson['total'] ?? safeJson['totalAmount']),
        persentasePajak: _toDouble(
          safeJson['persentasePajak'] ?? safeJson['persentase_pajak'],
        ),
        persentaseLayanan: _toDouble(
          safeJson['persentaseLayanan'] ?? safeJson['persentase_layanan'],
        ),
        voucher: _toDouble(
          safeJson['voucher'] ?? safeJson['diskon'] ?? safeJson['discount'],
        ),
        pembulatanKasir: _toDouble(
          safeJson['pembulatanKasir'] ??
              safeJson['pembulatan_kasir'] ??
              safeJson['rounding'],
        ),
        items: parsedItems,
        peserta: parsedParticipants,
        isLunas: _toBool(safeJson['isLunas'] ?? safeJson['is_lunas']),
        userId: (safeJson['userId'] ?? safeJson['user_id'] ?? '')
            .toString()
            .trim(),
      );
    } catch (_) {
      return BillModel(
        id: (safeJson['id'] ?? '').toString().trim(),
        judul: 'Tagihan',
        tanggal: DateTime.now(),
        total: 0.0,
        userId: (safeJson['userId'] ?? safeJson['user_id'] ?? '')
            .toString()
            .trim(),
      );
    }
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
    final safeTotal =
        (targetTotal.isNaN || targetTotal.isInfinite) ? 0.0 : targetTotal;
    final factor = _pow10(decimals);
    final totalCents = (safeTotal * factor).round();

    final positiveWeights = weights.map((w) {
      if (w.isNaN || w.isInfinite || w < 0) return 0.0;
      return w;
    }).toList();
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

  static Map<String, dynamic> _sanitizeItemMap(Map<String, dynamic> raw) {
    final copy = Map<String, dynamic>.from(raw);
    final title = (copy['judul'] ?? copy['nama'] ?? copy['menu'] ?? 'Item')
        .toString()
        .trim();
    final qtyRaw = _toDouble(copy['qty'] ?? copy['jumlah'] ?? 1);
    final qty = qtyRaw > 0 ? qtyRaw.round() : 1;

    copy['judul'] = title.isNotEmpty ? title : 'Item';
    copy['qty'] = qty;
    if (copy['harga'] != null) {
      copy['harga'] = _toDouble(copy['harga']);
    }
    if (copy['hargaSatuan'] != null) {
      copy['hargaSatuan'] = _toDouble(copy['hargaSatuan']);
    }
    return copy;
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
    if (cleaned.isEmpty) return 0.0;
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
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    if (value is int) {
      try {
        return DateTime.fromMillisecondsSinceEpoch(value);
      } catch (_) {
        return DateTime.now();
      }
    }
    if (value is num && !value.isNaN && !value.isInfinite) {
      try {
        return DateTime.fromMillisecondsSinceEpoch(value.round());
      } catch (_) {
        return DateTime.now();
      }
    }
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return DateTime.now();
      final parsed = DateTime.tryParse(trimmed);
      if (parsed != null) return parsed;
      final asEpoch = int.tryParse(trimmed);
      if (asEpoch != null) {
        try {
          return DateTime.fromMillisecondsSinceEpoch(asEpoch);
        } catch (_) {}
      }
      return DateTime.now();
    }
    try {
      final dt = (value as dynamic).toDate();
      if (dt is DateTime) return dt;
    } catch (_) {}
    return DateTime.now();
  }
}