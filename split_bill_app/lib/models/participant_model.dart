class ParticipantModel {
  final String id;
  final String nama;
  final double nominal;
  final bool isPaid;
  final String metodeBayar; // e.g. 'Cash', 'QRIS', 'Transfer', or ''
  final String? waktuBayar; // ISO-8601 string when paid, null if unpaid
  final bool isYou;

  const ParticipantModel({
    required this.id,
    required this.nama,
    required this.nominal,
    this.isPaid = false,
    this.metodeBayar = '',
    this.waktuBayar,
    this.isYou = false,
  });

  factory ParticipantModel.fromJson(Map<String, dynamic>? json) {
    final safeJson = json ?? const <String, dynamic>{};

    try {
      final rawWaktu =
          safeJson['waktuBayar'] ?? safeJson['waktu_bayar'] ?? safeJson['paidAt'];
      String? parsedWaktu = _toIsoWaktuBayar(rawWaktu);

      final rawName =
          (safeJson['nama'] ?? safeJson['name'] ?? '').toString().trim();

      return ParticipantModel(
        id: (safeJson['id'] ?? '').toString().trim(),
        nama: rawName.isNotEmpty ? rawName : 'Peserta',
        nominal: _toDouble(safeJson['nominal'] ?? safeJson['amount']),
        isPaid: _toBool(safeJson['isPaid'] ?? safeJson['is_paid']),
        metodeBayar: (safeJson['metodeBayar'] ??
                safeJson['metode_bayar'] ??
                safeJson['paymentMethod'] ??
                '')
            .toString()
            .trim(),
        waktuBayar: parsedWaktu,
        isYou: _toBool(safeJson['isYou'] ?? safeJson['is_you']),
      );
    } catch (_) {
      return const ParticipantModel(
        id: '',
        nama: 'Peserta',
        nominal: 0.0,
      );
    }
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'nama': nama,
      'nominal': nominal,
      'isPaid': isPaid,
      'metodeBayar': metodeBayar,
      'waktuBayar': waktuBayar,
      'isYou': isYou,
    };
  }

  ParticipantModel copyWith({
    String? id,
    String? nama,
    double? nominal,
    bool? isPaid,
    String? metodeBayar,
    String? waktuBayar,
    bool clearWaktuBayar = false,
    bool? isYou,
  }) {
    return ParticipantModel(
      id: id ?? this.id,
      nama: nama ?? this.nama,
      nominal: nominal ?? this.nominal,
      isPaid: isPaid ?? this.isPaid,
      metodeBayar: metodeBayar ?? this.metodeBayar,
      waktuBayar: clearWaktuBayar ? null : (waktuBayar ?? this.waktuBayar),
      isYou: isYou ?? this.isYou,
    );
  }

  static String? _toIsoWaktuBayar(dynamic rawWaktu) {
    if (rawWaktu == null) return null;
    if (rawWaktu is DateTime) {
      return rawWaktu.toIso8601String();
    }
    if (rawWaktu is int) {
      try {
        return DateTime.fromMillisecondsSinceEpoch(rawWaktu).toIso8601String();
      } catch (_) {
        return null;
      }
    }
    if (rawWaktu is String) {
      final trimmed = rawWaktu.trim();
      if (trimmed.isEmpty) return null;
      final parsed = DateTime.tryParse(trimmed);
      if (parsed != null) return parsed.toIso8601String();
      return trimmed;
    }
    try {
      final dt = (rawWaktu as dynamic).toDate();
      if (dt is DateTime) return dt.toIso8601String();
    } catch (_) {}

    final fallback = rawWaktu.toString().trim();
    return fallback.isNotEmpty ? fallback : null;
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
}