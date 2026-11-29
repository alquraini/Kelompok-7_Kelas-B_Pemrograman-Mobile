import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/bill_model.dart';
import 'sync_service.dart';

class LocalDbService {
  static final LocalDbService instance = LocalDbService._internal();
  LocalDbService._internal();

  static Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDb();
    return _database!;
  }

  String? _resolveUserId(String? explicitUserId) {
    final uid = (explicitUserId != null && explicitUserId.trim().isNotEmpty)
        ? explicitUserId.trim()
        : FirebaseAuth.instance.currentUser?.uid;
    return (uid != null && uid.isNotEmpty) ? uid : null;
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'split_bill_cache.db');

    return openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE bills_cache (
            id TEXT PRIMARY KEY,
            data_json TEXT NOT NULL,
            is_synced INTEGER NOT NULL DEFAULT 1,
            updated_at INTEGER NOT NULL
          )
        ''');
      },
    );
  }

  Future<void> upsertBill({
    required String id,
    required String dataJson,
    required bool isSynced,
  }) async {
    try {
      final db = await database;
      await db.insert(
        'bills_cache',
        {
          'id': id,
          'data_json': dataJson,
          'is_synced': isSynced ? 1 : 0,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      throw Exception('Gagal menyimpan tagihan ke SQLite: $e');
    }
  }

  Future<List> getAllCachedBills({
    String? userId,
  }) async {
    try {
      final db = await database;
      final rows = await db.query('bills_cache', orderBy: 'updated_at DESC');
      final uid = _resolveUserId(userId);
      if (uid == null) return rows;

      final filtered = [];
      for (final row in rows) {
        final decoded = _decodeBillJson(row['data_json']);
        if (decoded != null && decoded['userId']?.toString() == uid) {
          filtered.add(row);
        }
      }
      return filtered;
    } catch (e) {
      throw Exception('Gagal membaca cache tagihan SQLite: $e');
    }
  }

  Future getBillById(
    String id, {
    String? userId,
  }) async {
    if (id.trim().isEmpty) return null;

    try {
      final uid = _resolveUserId(userId);
      if (uid == null) return null;

      final db = await database;
      final rows = await db.query(
        'bills_cache',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );

      if (rows.isEmpty) return null;

      final row = rows.first;
      final decoded = _decodeBillJson(row['data_json']);
      if (decoded == null) return null;

      final ownerId = decoded['userId']?.toString();
      if (ownerId != uid) {
        return null;
      }

      final syncVal = row['is_synced'];
      final isSyncedInt = syncVal is int
          ? syncVal
          : int.tryParse(syncVal?.toString() ?? '0') ?? 0;

      return {
        ...decoded,
        'id': decoded['id']?.toString().isNotEmpty == true
            ? decoded['id'].toString()
            : id,
        'userId': uid,
        '_isSynced': isSyncedInt == 1,
        '_updatedAt': row['updated_at'],
      };
    } catch (e) {
      throw Exception('Gagal mengambil tagihan ($id) dari SQLite: $e');
    }
  }

  Future<List> getUnsyncedBills({
    String? userId,
  }) async {
    try {
      final db = await database;
      final rows = await db.query(
        'bills_cache',
        where: 'is_synced = ?',
        whereArgs: [0],
        orderBy: 'updated_at ASC',
      );

      final uid = _resolveUserId(userId);
      if (uid == null) return rows;

      final filtered = [];
      for (final row in rows) {
        final decoded = _decodeBillJson(row['data_json']);
        if (decoded != null && decoded['userId']?.toString() == uid) {
          filtered.add(row);
        }
      }
      return filtered;
    } catch (e) {
      throw Exception('Gagal membaca tagihan belum tersinkron: $e');
    }
  }

  Future<void> markAsSynced(String id) async {
    try {
      final db = await database;
      await db.update(
        'bills_cache',
        {'is_synced': 1},
        where: 'id = ?',
        whereArgs: [id],
      );
    } catch (e) {
      throw Exception('Gagal menandai tagihan ($id) tersinkron: $e');
    }
  }

  /// Mengubah status bayar peserta pada BillModel dan mengembalikannya.
  BillModel toggleParticipantPaid({
    required BillModel bill,
    required String participantId,
    bool? targetPaid,
    String? metodeBayar,
    String? waktuBayar,
  }) {
    final updatedParticipants = bill.peserta.map((p) {
      final isMatch = p.id == participantId || p.nama == participantId;
      if (!isMatch) return p;

      final nextPaid = targetPaid ?? !p.isPaid;
      final nextMethod = nextPaid
          ? ((metodeBayar != null && metodeBayar.isNotEmpty)
              ? metodeBayar
              : (p.metodeBayar.isNotEmpty ? p.metodeBayar : 'Cash'))
          : (metodeBayar ?? '');
      final nextTime = nextPaid
          ? (waktuBayar ?? DateTime.now().toIso8601String())
          : null;

      return p.copyWith(
        isPaid: nextPaid,
        metodeBayar: nextMethod,
        waktuBayar: nextTime,
        clearWaktuBayar: !nextPaid && waktuBayar == null,
      );
    }).toList();

    final allPaid = updatedParticipants.isNotEmpty &&
        updatedParticipants.every((p) => p.isPaid);

    return bill.copyWith(
      peserta: updatedParticipants,
      isLunas: allPaid,
    );
  }

  /// Memperbarui status bayar peserta lalu menyimpan lokal-first via SyncService.
  Future<BillModel> saveParticipantStatusLocalFirst({
    required String billId,
    required String participantId,
    bool? targetPaid,
    String? metodeBayar,
    String? waktuBayar,
    String? userId,
    SyncService? syncService,
  }) async {
    final uid = _resolveUserId(userId);
    if (uid == null) {
      throw StateError('Pengguna belum terautentikasi (uid tidak ditemukan).');
    }

    final rawBill = await getBillById(billId, userId: uid);
    if (rawBill == null) {
      throw StateError('Tagihan ($billId) tidak ditemukan untuk user aktif.');
    }

    final currentBill = BillModel.fromJson(rawBill);
    final updatedBill = toggleParticipantPaid(
      bill: currentBill,
      participantId: participantId,
      targetPaid: targetPaid,
      metodeBayar: metodeBayar,
      waktuBayar: waktuBayar,
    ).copyWith(userId: uid);

    final service = syncService ?? SyncService(localDb: this);
    await service.saveBillLocalFirst(
      updatedBill.toJson(),
      userId: uid,
    );

    return updatedBill;
  }

  Map<String, dynamic>? _decodeBillJson(dynamic raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      return null;
    } catch (_) {
      return null;
    }
  }
}