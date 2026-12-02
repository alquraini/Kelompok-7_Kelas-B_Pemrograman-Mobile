import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/firebase_service.dart';

class AuthProvider extends ChangeNotifier {
  final FirebaseService _firebaseService = FirebaseService();

  User? _user;
  bool _isLoading = false;
  String? _errorMessage;
  String? _customName;
  String? _phoneNumber;
  String? _qrisBase64;
  String? _photoBase64;
  List<dynamic> _paymentAccounts = [];

  AuthProvider() {
    _user = _firebaseService.currentUser;
    _loadUserExtras(_user?.uid);
    _firebaseService.authStateChanges.listen((User? user) {
      final prevUid = _user?.uid;
      _user = user;
      if (user?.uid != prevUid) {
        _loadUserExtras(user?.uid);
      }
      notifyListeners();
    });
  }

  User? get user => _user;
  String? get uid => _user?.uid;
  bool get isLoggedIn => _user != null;
  bool get isLoading => _isLoading;
  String? get userEmail => _user?.email;

  String? get userName {
    final c = _customName?.trim();
    if (c != null && c.isNotEmpty) return c;
    final d = _user?.displayName?.trim();
    if (d != null && d.isNotEmpty) return d;
    return _user?.email?.split('@').first;
  }

  String? get phoneNumber => _phoneNumber;
  String? get qrisBase64 => _qrisBase64;
  String? get photoBase64 => _photoBase64;
  List<dynamic> get paymentAccounts => List.unmodifiable(_paymentAccounts);
  String? get errorMessage => _errorMessage;

  ImageProvider? get qrisImage {
    final raw = _qrisBase64?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      return MemoryImage(base64Decode(raw));
    } catch (_) {
      return null;
    }
  }

  ImageProvider? get profileImage {
    final raw = _photoBase64?.trim();
    if (raw == null || raw.isEmpty) return null;
    try {
      return MemoryImage(base64Decode(raw));
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? get defaultPaymentAccount {
    for (final acc in _paymentAccounts) {
      if (acc is Map && acc['isDefault'] == true) {
        return Map<String, dynamic>.from(acc);
      }
    }
    if (_paymentAccounts.isNotEmpty && _paymentAccounts.first is Map) {
      return Map<String, dynamic>.from(_paymentAccounts.first as Map);
    }
    return null;
  }

  String _profileKey(String uid) => 'profile_$uid';
  String _accountsKey(String uid) => 'accounts_$uid';
  String _qrisKey(String uid) => 'qris_$uid';
  String _photoKey(String uid) => 'photo_$uid';

  Future<void> _loadUserExtras(String? uid) async {
    _customName = null;
    _phoneNumber = null;
    _qrisBase64 = null;
    _photoBase64 = null;
    _paymentAccounts = [];

    if (uid == null || uid.isEmpty) {
      notifyListeners();
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final profileRaw = prefs.getString(_profileKey(uid));
      if (profileRaw != null && profileRaw.isNotEmpty) {
        final decoded = jsonDecode(profileRaw);
        if (decoded is Map) {
          final n = decoded['nama']?.toString().trim();
          final p = decoded['nomorHp']?.toString().trim();
          if (n != null && n.isNotEmpty) _customName = n;
          if (p != null && p.isNotEmpty) _phoneNumber = p;
        }
      }

      final localQris = prefs.getString(_qrisKey(uid));
      final localPhoto = prefs.getString(_photoKey(uid));

      if (localQris != null && localQris.isNotEmpty) {
        _qrisBase64 = localQris;
      }
      if (localPhoto != null && localPhoto.isNotEmpty) {
        _photoBase64 = localPhoto;
      }

      if ((_qrisBase64 == null || _qrisBase64!.isEmpty) ||
          (_photoBase64 == null || _photoBase64!.isEmpty)) {
        try {
          final doc = await FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .get();
          final data = doc.data();
          if (data != null) {
            final remoteQris = data['qrisBase64']?.toString().trim();
            if ((_qrisBase64 == null || _qrisBase64!.isEmpty) &&
                remoteQris != null &&
                remoteQris.isNotEmpty) {
              _qrisBase64 = remoteQris;
              await prefs.setString(_qrisKey(uid), remoteQris);
            }

            final remotePhoto = data['photoBase64']?.toString().trim();
            if ((_photoBase64 == null || _photoBase64!.isEmpty) &&
                remotePhoto != null &&
                remotePhoto.isNotEmpty) {
              _photoBase64 = remotePhoto;
              await prefs.setString(_photoKey(uid), remotePhoto);
            }
          }
        } catch (_) {}
      }

      await loadPaymentAccounts(userId: uid);
    } catch (_) {}

    notifyListeners();
  }

  Future<bool> pickAndSaveQris() async {
    final uid = _user?.uid;
    if (uid == null || uid.isEmpty) {
      _errorMessage = 'Pengguna belum login.';
      notifyListeners();
      return false;
    }

    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 720,
        maxHeight: 720,
        imageQuality: 75,
      );
      if (picked == null) return false;

      _setLoading(true);
      _errorMessage = null;

      final bytes = await picked.readAsBytes();
      final encoded = base64Encode(bytes);

      // Batas dokumen Firestore adalah 1 MB (~1.048.576 byte)
      if (encoded.length > 900000) {
        _errorMessage =
        'Ukuran gambar terlalu besar, pilih gambar yang lebih kecil.';
        _setLoading(false);
        return false;
      }

      _qrisBase64 = encoded;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_qrisKey(uid), encoded);

      try {
        await FirebaseFirestore.instance.collection('users').doc(uid).set(
          {'qrisBase64': encoded},
          SetOptions(merge: true),
        );
      } catch (_) {}

      _setLoading(false);
      return true;
    } catch (e) {
      _errorMessage = 'Gagal mengunggah QRIS: $e';
      _setLoading(false);
      return false;
    }
  }

  Future<bool> pickAndSaveProfilePhoto() async {
    final uid = _user?.uid;
    if (uid == null || uid.isEmpty) {
      _errorMessage = 'Pengguna belum login.';
      notifyListeners();
      return false;
    }

    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 75,
      );
      if (picked == null) return false;

      _setLoading(true);
      _errorMessage = null;

      final bytes = await picked.readAsBytes();
      final encoded = base64Encode(bytes);

      if (encoded.length > 900000) {
        _errorMessage =
        'Ukuran gambar terlalu besar, pilih gambar yang lebih kecil.';
        _setLoading(false);
        return false;
      }

      _photoBase64 = encoded;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_photoKey(uid), encoded);

      try {
        await FirebaseFirestore.instance.collection('users').doc(uid).set(
          {'photoBase64': encoded},
          SetOptions(merge: true),
        );
      } catch (_) {}

      _setLoading(false);
      return true;
    } catch (e) {
      _errorMessage = 'Gagal mengunggah foto profil: $e';
      _setLoading(false);
      return false;
    }
  }

  Future<bool> updateProfile({
    required String nama,
    String? nomorHp,
  }) async {
    final cleanName = nama.trim();
    if (cleanName.isEmpty) {
      _errorMessage = 'Nama wajib diisi';
      notifyListeners();
      return false;
    }

    _setLoading(true);
    _errorMessage = null;

    try {
      _customName = cleanName;
      final cleanPhone = nomorHp?.trim() ?? '';
      _phoneNumber = cleanPhone.isNotEmpty ? cleanPhone : null;

      try {
        await _user?.updateDisplayName(cleanName);
        await _user?.reload();
        _user = _firebaseService.currentUser;
      } catch (_) {}

      final uid = _user?.uid;
      if (uid != null && uid.isNotEmpty) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          _profileKey(uid),
          jsonEncode({
            'nama': _customName ?? '',
            'nomorHp': _phoneNumber ?? '',
          }),
        );
      }

      _setLoading(false);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      _setLoading(false);
      return false;
    }
  }

  Future<List<dynamic>> loadPaymentAccounts({String? userId}) async {
    final uid = (userId != null && userId.trim().isNotEmpty)
        ? userId.trim()
        : _user?.uid;
    if (uid == null || uid.isEmpty) {
      _paymentAccounts = [];
      return [];
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final accRaw = prefs.getString(_accountsKey(uid));
      if (accRaw == null || accRaw.isEmpty) {
        _paymentAccounts = [];
        return [];
      }

      final decodedAcc = jsonDecode(accRaw);
      if (decodedAcc is List) {
        final list = <dynamic>[];
        for (final item in decodedAcc) {
          if (item is Map) {
            list.add({
              'id': (item['id'] ?? '').toString(),
              'label': (item['label'] ?? '').toString(),
              'nomorAkun':
              (item['nomorAkun'] ?? item['nomor_akun'] ?? '').toString(),
              'atasNama':
              (item['atasNama'] ?? item['atas_nama'] ?? '').toString(),
              'isDefault':
              item['isDefault'] == true || item['is_default'] == true,
            });
          }
        }
        _normalizeDefault(list);
        _paymentAccounts = list;
        return paymentAccounts;
      }
    } catch (_) {}

    _paymentAccounts = [];
    return [];
  }

  Future<bool> addPaymentAccount({
    required String label,
    required String nomorAkun,
    String atasNama = '',
    bool isDefault = false,
  }) async {
    final uid = _user?.uid;
    if (uid == null || uid.isEmpty) {
      _errorMessage = 'Pengguna belum login.';
      notifyListeners();
      return false;
    }

    final cleanLabel = label.trim();
    final cleanNumber = nomorAkun.trim();
    if (cleanLabel.isEmpty || cleanNumber.isEmpty) {
      _errorMessage = 'Label dan nomor rekening/e-wallet wajib diisi.';
      notifyListeners();
      return false;
    }

    final list = List<dynamic>.from(_paymentAccounts);
    final makeDefault = isDefault || list.isEmpty;
    if (makeDefault) {
      for (final item in list) {
        if (item is Map) item['isDefault'] = false;
      }
    }

    list.add({
      'id': DateTime.now().millisecondsSinceEpoch.toString(),
      'label': cleanLabel,
      'nomorAkun': cleanNumber,
      'atasNama': atasNama.trim(),
      'isDefault': makeDefault,
    });

    return savePaymentAccounts(list);
  }

  Future<bool> updatePaymentAccount({
    required String id,
    required String label,
    required String nomorAkun,
    String? atasNama,
    bool? isDefault,
  }) async {
    final uid = _user?.uid;
    if (uid == null || uid.isEmpty) {
      _errorMessage = 'Pengguna belum login.';
      notifyListeners();
      return false;
    }

    final list = List<dynamic>.from(_paymentAccounts);
    final idx = list.indexWhere((a) => a is Map && a['id']?.toString() == id);
    if (idx == -1) {
      _errorMessage = 'Rekening/e-wallet tidak ditemukan.';
      notifyListeners();
      return false;
    }

    final cleanLabel = label.trim();
    final cleanNumber = nomorAkun.trim();
    if (cleanLabel.isEmpty || cleanNumber.isEmpty) {
      _errorMessage = 'Label dan nomor rekening/e-wallet wajib diisi.';
      notifyListeners();
      return false;
    }

    final current = Map<String, dynamic>.from(list[idx] as Map);
    final setAsDefault = isDefault ?? (current['isDefault'] == true);
    if (setAsDefault) {
      for (final item in list) {
        if (item is Map) item['isDefault'] = false;
      }
    }

    list[idx] = {
      ...current,
      'label': cleanLabel,
      'nomorAkun': cleanNumber,
      'atasNama': atasNama != null
          ? atasNama.trim()
          : (current['atasNama']?.toString() ?? ''),
      'isDefault': setAsDefault,
    };

    return savePaymentAccounts(list);
  }

  Future<bool> setDefaultPaymentAccount(String id) async {
    final list = List<dynamic>.from(_paymentAccounts);
    bool found = false;
    for (final item in list) {
      if (item is Map) {
        final match = item['id']?.toString() == id;
        if (match) found = true;
        item['isDefault'] = match;
      }
    }
    if (!found) return false;
    return savePaymentAccounts(list);
  }

  Future<bool> deletePaymentAccount(String id) async {
    final list = List<dynamic>.from(_paymentAccounts)
      ..removeWhere((a) => a is Map && a['id']?.toString() == id);
    return savePaymentAccounts(list);
  }

  Future<bool> savePaymentAccounts(List<dynamic> accounts) async {
    final uid = _user?.uid;
    if (uid == null || uid.isEmpty) return false;

    try {
      final list = List<dynamic>.from(accounts);
      _normalizeDefault(list);
      _paymentAccounts = list;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_accountsKey(uid), jsonEncode(_paymentAccounts));
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  void _normalizeDefault(List<dynamic> list) {
    bool hasDefault = false;
    for (final item in list) {
      if (item is Map && item['isDefault'] == true) {
        hasDefault = true;
        break;
      }
    }
    if (!hasDefault && list.isNotEmpty && list.first is Map) {
      list.first['isDefault'] = true;
    }
  }

  Future<bool> register({
    required String email,
    required String password,
    String? nama,
    String? nomorHp,
  }) async {
    _setLoading(true);
    _errorMessage = null;

    try {
      final credential = await _firebaseService.register(
        email: email,
        password: password,
      );
      _user = credential.user;

      final uid = _user?.uid;
      if (uid != null && uid.isNotEmpty) {
        final cleanName = nama?.trim();
        final cleanPhone = nomorHp?.trim();
        if (cleanName != null && cleanName.isNotEmpty) {
          _customName = cleanName;
          try {
            await _user?.updateDisplayName(cleanName);
            await _user?.reload();
            _user = _firebaseService.currentUser;
          } catch (_) {}
        }
        if (cleanPhone != null && cleanPhone.isNotEmpty) {
          _phoneNumber = cleanPhone;
        }
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          _profileKey(uid),
          jsonEncode({
            'nama': _customName ?? '',
            'nomorHp': _phoneNumber ?? '',
          }),
        );
        await loadPaymentAccounts(userId: uid);
      }

      _setLoading(false);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      _setLoading(false);
      return false;
    }
  }

  Future<bool> login({
    required String email,
    required String password,
  }) async {
    _setLoading(true);
    _errorMessage = null;

    try {
      final credential = await _firebaseService.login(
        email: email,
        password: password,
      );
      _user = credential.user;
      await _loadUserExtras(_user?.uid);
      _setLoading(false);
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      _setLoading(false);
      return false;
    }
  }

  Future<void> logout() async {
    _setLoading(true);
    _errorMessage = null;

    try {
      await _firebaseService.logout();
      _user = null;
      _customName = null;
      _phoneNumber = null;
      _qrisBase64 = null;
      _photoBase64 = null;
      _paymentAccounts = [];
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _setLoading(false);
    }
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }
}