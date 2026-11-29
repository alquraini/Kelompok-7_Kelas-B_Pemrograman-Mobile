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

  factory ParticipantModel.fromJson(Map<String, dynamic> json) {
    final rawWaktu = json['waktuBayar'] ?? json['waktu_bayar'] ?? json['paidAt'];
    String? parsedWaktu;
    if (rawWaktu != null && rawWaktu.toString().trim().isNotEmpty) {
      if (rawWaktu is DateTime) {
        parsedWaktu = rawWaktu.toIso8601String();
      } else {
        try {
          final dt = (rawWaktu as dynamic).toDate();
          if (dt is DateTime) {
            parsedWaktu = dt.toIso8601String();
          } else {
            parsedWaktu = rawWaktu.toString();
          }
        } catch (_) {
          parsedWaktu = rawWaktu.toString();
        }
      }
    }

    return ParticipantModel(
      id: (json['id'] ?? '').toString(),
      nama: (json['nama'] ?? json['name'] ?? '').toString(),
      nominal: _toDouble(json['nominal'] ?? json['amount']),
      isPaid: _toBool(json['isPaid'] ?? json['is_paid']),
      metodeBayar:
          (json['metodeBayar'] ?? json['metode_bayar'] ?? json['paymentMethod'] ?? '')
              .toString(),
      waktuBayar: parsedWaktu,
      isYou: _toBool(json['isYou'] ?? json['is_you']),
    );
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
}