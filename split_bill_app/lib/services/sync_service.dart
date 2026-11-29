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
    final uid = (explicitUserId != null && explicitUserId.isNotEmpty)
        ? explicitUserId
        : _auth.currentUser?.uid;
    return (uid != null && uid.isNotEmpty) ? uid : null;
  }

  /// 1. Muat tagihan milik uid aktif dari Firestore & simpan ke SQLite;
  ///    jika gagal/offline, fallback ke cache SQLite milik uid aktif saja.
  Future<List> loadBillsWithFallback({
    String? userId,
  }) async {
    final uid = _resolveUserId(userId);
    if (uid == null) {
      return [];
    }

    try {
      final snapshot = await _firestore
          .collection('bills')
          .where('userId', isEqualTo: uid)
          .get();

      final result = <Map<String, dynamic>>[];
      for (final doc in snapshot.docs) {
        final payload = <String, dynamic>{
          'id': doc.id,
          ...doc.data(),
          'userId': uid,
        };
        await _localDb.upsertBill(
          id: doc.id,
          dataJson: jsonEncode(payload),
          isSynced: true,
        );
        result.add(payload);
      }

      return result;
    } catch (_) {
      // Fallback ke data lokal SQLite khusus milik uid yang sedang login
      final cachedRows = await _localDb.getAllCachedBills();
      final userBills = <Map<String, dynamic>>[];

      for (final row in cachedRows) {
        final decoded =
            jsonDecode(row['data_json'] as String) as Map<String, dynamic>;
        if (decoded['userId']?.toString() == uid) {
          userBills.add(decoded);
        }
      }

      return userBills;
    }
  }

  /// 2. Simpan perubahan lokal dulu ke SQLite dengan isSynced = false,
  ///    pastikan userId terisi sebelum dicoba sync ke Firestore.
  Future<void> saveBillLocalFirst(
    Map<String, dynamic> billData, {
    String? userId,
  }) async {
    final uid = _resolveUserId(userId ?? billData['userId']?.toString());
    if (uid == null) {
      throw StateError('Pengguna belum terautentikasi (uid tidak ditemukan).');
    }

    final enrichedBill = <String, dynamic>{
      ...billData,
      'userId': uid,
    };
    final id = enrichedBill['id'] as String;

    await _localDb.upsertBill(
      id: id,
      dataJson: jsonEncode(enrichedBill),
      isSynced: false,
    );

    // Coba langsung sinkronkan jika sedang online
    await syncPendingBillsToFirestore(userId: uid);
  }

  /// 3. Sinkronkan ulang data pending milik uid aktif yang belum tersinkron ke Firestore
  Future<void> syncPendingBillsToFirestore({String? userId}) async {
    final uid = _resolveUserId(userId);
    if (uid == null) return;

    try {
      final unsyncedRows = await _localDb.getUnsyncedBills();
      for (final row in unsyncedRows) {
        final id = row['id'] as String;
        final data =
            jsonDecode(row['data_json'] as String) as Map<String, dynamic>;

        // Jangan kirim dokumen milik user lain
        final docOwnerId = data['userId']?.toString();
        if (docOwnerId != null && docOwnerId.isNotEmpty && docOwnerId != uid) {
          continue;
        }

        final payload = <String, dynamic>{
          ...data,
          'userId': uid,
        }..remove('id');

        await _firestore
            .collection('bills')
            .doc(id)
            .set(
              payload,
              SetOptions(merge: true),
            )
            .timeout(const Duration(seconds: 4));

        await _localDb.markAsSynced(id);
      }
    } catch (_) {
      // Tetap biarkan is_synced = 0 di SQLite agar dicoba lagi saat online
    }
  }
}