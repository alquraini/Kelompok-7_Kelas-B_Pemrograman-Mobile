import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'local_db_service.dart';

class SyncService {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final LocalDbService _localDb;

  SyncService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    LocalDbService? localDb,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance,
        _localDb = localDb ?? LocalDbService.instance;

  String? _resolveUserId(String? explicitUserId) {
    final uid = (explicitUserId != null && explicitUserId.trim().isNotEmpty)
        ? explicitUserId.trim()
        : _auth.currentUser?.uid;
    return (uid != null && uid.isNotEmpty) ? uid : null;
  }

  /// Mengonversi nilai Firestore/Dart (termasuk Timestamp & DateTime) agar aman
  /// untuk jsonEncode dan toIso8601String().
  dynamic _sanitizeForJson(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) {
      return value.toDate().toIso8601String();
    }
    if (value is DateTime) {
      return value.toIso8601String();
    }
    if (value is Map) {
      return value.map(
        (key, val) => MapEntry(key.toString(), _sanitizeForJson(val)),
      );
    }
    if (value is Iterable) {
      return value.map(_sanitizeForJson).toList();
    }
    try {
      final dynamic dt = (value as dynamic).toDate();
      if (dt is DateTime) {
        return dt.toIso8601String();
      }
    } catch (_) {}
    return value;
  }

  Map<String, dynamic> _sanitizeMap(Map<String, dynamic> source) {
    final sanitized = _sanitizeForJson(source);
    if (sanitized is Map<String, dynamic>) return sanitized;
    if (sanitized is Map) return Map<String, dynamic>.from(sanitized);
    return <String, dynamic>{};
  }

  Map<String, dynamic>? _safeDecodeRowJson(dynamic raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return _sanitizeMap(decoded);
      if (decoded is Map) return _sanitizeMap(Map<String, dynamic>.from(decoded));
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 1. Muat tagihan milik uid aktif dari Firestore & simpan ke SQLite;
  ///    - Jangan timpa id lokal yang masih is_synced = 0
  ///    - Sertakan tagihan pending lokal pada hasil yang dikembalikan
  ///    - Jika gagal/offline, fallback ke cache SQLite milik uid aktif saja
  Future<List> loadBillsWithFallback({
    String? userId,
  }) async {
    final uid = _resolveUserId(userId);
    if (uid == null) {
      return [];
    }

    // Ambil data lokal milik uid aktif terlebih dahulu
    final cachedRows = await _localDb.getAllCachedBills(userId: uid);
    final pendingIds = <String>{};
    final pendingBillsById = <String, Map<String, dynamic>>{};
    final localBillsById = <String, Map<String, dynamic>>{};

    for (final row in cachedRows) {
      final rowId = row['id']?.toString() ?? '';
      final decoded = _safeDecodeRowJson(row['data_json']);
      if (decoded == null) continue;

      final billId = (decoded['id']?.toString().isNotEmpty == true)
          ? decoded['id'].toString()
          : rowId;
      if (billId.isEmpty) continue;

      final normalizedBill = <String, dynamic>{
        ...decoded,
        'id': billId,
        'userId': uid,
      };
      localBillsById[billId] = normalizedBill;

      final syncVal = row['is_synced'];
      final isSyncedInt = syncVal is int
          ? syncVal
          : int.tryParse(syncVal?.toString() ?? '1') ?? 1;

      if (isSyncedInt == 0) {
        pendingIds.add(billId);
        pendingBillsById[billId] = normalizedBill;
      }
    }

    try {
      final snapshot = await _firestore
          .collection('bills')
          .where('userId', isEqualTo: uid)
          .get();

      final mergedById = <String, Map<String, dynamic>>{};

      for (final doc in snapshot.docs) {
        final docId = doc.id;
        final rawData = _sanitizeMap(doc.data());
        rawData.remove('id');

        final payload = <String, dynamic>{
          ...rawData,
          'id': docId,
          'userId': uid,
        };

        // Lewati penimpaan SQLite jika id masih punya perubahan lokal (is_synced = 0)
        if (pendingIds.contains(docId)) {
          mergedById[docId] = pendingBillsById[docId]!;
          continue;
        }

        await _localDb.upsertBill(
          id: docId,
          dataJson: jsonEncode(payload),
          isSynced: true,
        );
        mergedById[docId] = payload;
      }

      // Pastikan seluruh tagihan pending lokal tetap ikut dikembalikan
      for (final entry in pendingBillsById.entries) {
        mergedById.putIfAbsent(entry.key, () => entry.value);
      }

      return mergedById.values.toList();
    } catch (_) {
      // Fallback ke data lokal SQLite khusus milik uid yang sedang login
      return localBillsById.values.toList();
    }
  }

  /// 2. Simpan perubahan lokal dulu ke SQLite dengan isSynced = false,
  ///    pastikan userId dan id bertipe String terisi sebelum dicoba sync ke Firestore.
  Future<void> saveBillLocalFirst(
    Map<String, dynamic> billData, {
    String? userId,
  }) async {
    final uid = _resolveUserId(userId ?? billData['userId']?.toString());
    if (uid == null) {
      throw StateError('Pengguna belum terautentikasi (uid tidak ditemukan).');
    }

    final rawId = billData['id']?.toString().trim();
    final id = (rawId != null && rawId.isNotEmpty)
        ? rawId
        : DateTime.now().millisecondsSinceEpoch.toString();

    final enrichedBill = _sanitizeMap(<String, dynamic>{
      ...billData,
      'id': id,
      'userId': uid,
    });

    await _localDb.upsertBill(
      id: id,
      dataJson: jsonEncode(enrichedBill),
      isSynced: false,
    );

    // Coba langsung sinkronkan jika sedang online
    await syncPendingBillsToFirestore(userId: uid);
  }

  /// 3. Sinkronkan ulang data pending milik uid aktif yang belum tersinkron ke Firestore.
  ///    Mengembalikan true jika semua data pending berhasil tersinkron,
  ///    dan false jika terjadi kegagalan jaringan/Firestore (data tetap is_synced = 0).
  Future<bool> syncPendingBillsToFirestore({String? userId}) async {
    final uid = _resolveUserId(userId);
    if (uid == null) return false;

    var allSucceeded = true;

    try {
      final unsyncedRows = await _localDb.getUnsyncedBills(userId: uid);
      for (final row in unsyncedRows) {
        final id = row['id']?.toString() ?? '';
        final data = _safeDecodeRowJson(row['data_json']);
        if (id.isEmpty || data == null) {
          allSucceeded = false;
          continue;
        }

        // Jangan kirim dokumen milik user lain
        final docOwnerId = data['userId']?.toString();
        if (docOwnerId != null && docOwnerId.isNotEmpty && docOwnerId != uid) {
          continue;
        }

        final payload = _sanitizeMap(<String, dynamic>{
          ...data,
          'userId': uid,
        })..remove('id');

        try {
          await _firestore
              .collection('bills')
              .doc(id)
              .set(
                payload,
                SetOptions(merge: true),
              )
              .timeout(const Duration(seconds: 4));

          await _localDb.markAsSynced(id);
        } catch (_) {
          allSucceeded = false;
          // Tetap biarkan is_synced = 0 di SQLite agar dicoba lagi saat online
        }
      }

      return allSucceeded;
    } catch (_) {
      return false;
    }
  }
}