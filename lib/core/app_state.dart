import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'models.dart';

/// Logika aplikasi. Semua data berasal dari backend Laravel lewat [ApiClient];
/// yang disimpan di sini hanya salinan untuk ditampilkan.
class AppState extends ChangeNotifier {
  // ---------------------------------------------------------------- data
  final Map<String, Membership> _memberships = {};
  final Map<String, Set<String>> _bookings = {};
  final Map<String, List<Target>> _targets = {};
  final Map<String, List<CheckIn>> _checkIns = {};
  final Map<String, List<Txn>> _txns = {};
  final List<GymClass> classes = [];
  final List<Announcement> announcements = [];
  final Map<String, int> bestStreak = {};
  final List<PlanOption> plans = List.of(kPlans);
  final List<FreezeRequest> freezeRequests = [];

  // data admin
  final List<AppUser> _users = []; // daftar member (khusus admin)
  final List<BlockRecord> blocks = [];
  final List<Promo> promos = [];
  final List<LogEntry> logs = [];
  final Map<String, MemberStatus> _status = {};
  final Map<String, DateTime> _lastVisit = {};
  final Map<String, int> _monthVisits = {};
  final Map<String, String> _planServerIds = {}; // kode paket -> id di server
  Map<String, dynamic>? _dash;
  final Map<String, int> _visitsByMonth = {};
  final Map<String, int> _revenueByMonth = {};
  final Map<String, List<int>> _weekly = {};
  List<({AppUser user, int days})> _inactive = [];
  List<Txn> _allTxns = [];
  String? membersError;
  String? detailError;

  AppUser? currentUser;
  PendingPayment? pending;
  Txn? lastTxn;

  bool get isAdmin => currentUser?.role == Role.admin;
  String get uid => currentUser?.id ?? '';
  Membership? get membership => _memberships[uid];
  FreezeRequest? get pendingFreezeRequest => freezeRequests
      .where((r) => r.userId == uid && r.status == 'Menunggu')
      .firstOrNull;
  bool get hasActiveMembership => membership?.isActive ?? false;
  bool get isFrozen => membership?.isFrozen ?? false;

  /// Boleh check-in / booking hanya jika aktif dan tidak sedang dibekukan.
  bool get canUseGym =>
      hasActiveMembership && !isFrozen && !(currentUser?.blocked ?? false);

  List<Target> get targets => _targets[uid] ?? [];
  List<CheckIn> get checkIns =>
      List.of(_checkIns[uid] ?? [])..sort((a, b) => b.at.compareTo(a.at));
  List<Txn> get transactions =>
      List.of(_txns[uid] ?? [])..sort((a, b) => b.at.compareTo(a.at));

  // ---------------------------------------------------------------- auth
  static const _noApi =
      'Alamat server belum diisi. Jalankan dengan --dart-define=API_URL=...';

  Future<String?> signIn(String email, String password) async {
    if (!ApiClient.enabled) return _noApi;
    final key = email.trim().toLowerCase();
    if (!key.contains('@') || password.isEmpty) {
      return 'Masukkan email dan password';
    }
    try {
      final res = await ApiClient.instance.post('/auth/login', {
        'email': key,
        'password': password,
      });
      await ApiClient.instance.saveToken(res['token'] as String);
      final me = await ApiClient.instance.get('/me');
      _applySession(
        me['user'] as Map<String, dynamic>,
        me['membership'] as Map<String, dynamic>?,
        notify: false,
      );
      await refreshHome();
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      await ApiClient.instance.clearToken();
      return e.message;
    }
  }

  Future<String?> signUp(
    String name,
    String email,
    String password,
    String confirm,
  ) async {
    if (!ApiClient.enabled) return _noApi;
    if (name.trim().isEmpty) return 'Nama wajib diisi';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim())) {
      return 'Format email tidak valid';
    }
    final pwErr = validatePassword(password);
    if (pwErr != null) return pwErr;
    if (password != confirm) return 'Konfirmasi password tidak sama';
    try {
      final res = await ApiClient.instance.post('/auth/register', {
        'name': name.trim(),
        'email': email.trim(),
        'password': password,
        'password_confirmation': confirm,
      });
      await ApiClient.instance.saveToken(res['token'] as String);
      _applySession(res['user'] as Map<String, dynamic>, null);
      return null;
    } on ApiException catch (e) {
      await ApiClient.instance.clearToken();
      if (e.message.contains('already been taken')) {
        return 'Nama atau email sudah terdaftar';
      }
      return e.message;
    }
  }

  Future<void> signOut() async {
    if (ApiClient.enabled) await ApiClient.instance.logout();
    _clearSession();
  }

  /// Hapus semua data di memori agar tidak terbawa ke akun berikutnya.
  void _clearSession() {
    for (final m in <Map>[
      _memberships, _bookings, _targets, _checkIns, _txns, bestStreak,
      _status, _lastVisit, _monthVisits, _planServerIds, //
      _visitsByMonth, _revenueByMonth, _weekly,
    ]) {
      m.clear();
    }
    for (final l in <List>[
      classes,
      announcements,
      freezeRequests,
      _users,
      blocks,
      promos,
      logs,
    ]) {
      l.clear();
    }
    plans
      ..clear()
      ..addAll(kPlans);
    _dash = null;
    _inactive = [];
    _allTxns = [];
    membersError = null;
    detailError = null;
    currentUser = null;
    pending = null;
    lastTxn = null;
    notifyListeners();
  }

  /// Dipanggil sekali saat aplikasi dibuka: login otomatis bila token masih valid.
  Future<void> restoreSession() async {
    if (!ApiClient.enabled) return;
    await ApiClient.instance.loadToken();
    if (!ApiClient.instance.hasToken) return;
    try {
      final me = await ApiClient.instance.get('/me');
      _applySession(
        me['user'] as Map<String, dynamic>,
        me['membership'] as Map<String, dynamic>?,
        notify: false,
      );
      await refreshHome();
      notifyListeners(); // tetap dipanggil walau refreshHome gagal
    } on ApiException catch (e) {
      // Token ditolak (kedaluwarsa / akun diblokir): hapus. Gagal koneksi: biarkan.
      if (e.status == 401 || e.status == 403) {
        await ApiClient.instance.clearToken();
      }
    }
  }

  /// Ubah JSON server (`User::toApi`, `Membership::toApi`) jadi model aplikasi.
  void _applySession(
    Map<String, dynamic> u,
    Map<String, dynamic>? m, {
    bool notify = true,
  }) {
    DateTime? date(Object? v) => v is String ? DateTime.tryParse(v) : null;
    final user = AppUser(
      id: '${u['id']}',
      name: u['name'] as String,
      email: u['email'] as String,
      password: '', // password tidak pernah disimpan di aplikasi
      memberId: (u['member_code'] ?? '') as String,
      phone: (u['phone'] ?? '') as String,
      gender: (u['gender'] ?? '') as String,
      birthDate: date(u['birth_date']),
      role: u['role'] == 'admin' ? Role.admin : Role.member,
      joinedAt: date(u['joined_at']),
      blocked: u['is_blocked'] == true,
    )..faceEnrolled = u['has_face'] == true;

    _setMembership(user.id, m);
    currentUser = user;
    pending = null;
    if (notify) notifyListeners();
  }

  // ------------------------------------------- dashboard & profil (API)

  /// Riwayat check-in (layar Riwayat Check-in).
  Future<String?> loadCheckIns() async {
    final user = currentUser;
    if (!ApiClient.enabled || user == null || isAdmin) return null;
    try {
      final res = await ApiClient.instance.get('/checkins');
      if (currentUser?.id != user.id) return null;
      _checkIns[user.id] = _list(res['items']).map(_checkInFrom).toList();
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  /// Riwayat pembayaran (layar Riwayat Pembayaran).
  Future<String?> loadTransactions() async {
    final user = currentUser;
    if (!ApiClient.enabled || user == null || isAdmin) return null;
    try {
      final res = await ApiClient.instance.get('/transactions');
      if (currentUser?.id != user.id) return null;
      _txns[user.id] = _list(res['items'])
          .map(
            (j) => Txn(
              id: j['code'] as String,
              planName: j['plan_name'] as String,
              method: (j['method'] ?? '-') as String,
              amount: (j['amount'] as num).toInt(),
              at: DateTime.parse((j['paid_at'] ?? j['created_at']) as String)
                  .toLocal(),
              userId: user.id,
              memberName: user.name,
              memberId: user.memberId,
              basePrice: (j['base_price'] as num?)?.toInt(),
              discount: (j['discount'] as num?)?.toInt() ?? 0,
              promoLabel: j['promo_label'] as String?,
              periodStart: DateTime.tryParse('${j['period_start'] ?? ''}'),
              periodEnd: DateTime.tryParse('${j['period_end'] ?? ''}'),
              planDays: (j['plan_days'] as num?)?.toInt() ?? 0,
            ),
          )
          .toList();
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  /// Simpan Data Diri. Mengembalikan pesan error (null = berhasil).
  Future<String?> saveProfile({
    required String name,
    required String email,
    required String phone,
    DateTime? birthDate,
    required String gender,
  }) async {
    String two(int n) => n.toString().padLeft(2, '0');
    try {
      final res = await ApiClient.instance.put('/me', {
        'name': name.trim(),
        'email': email.trim(),
        'phone': phone.trim().isEmpty ? null : phone.trim(),
        'gender': gender.isEmpty ? null : gender,
        'birth_date': birthDate == null
            ? null
            : '${birthDate.year}-${two(birthDate.month)}-${two(birthDate.day)}',
      });
      _syncUser(currentUser!, res['user'] as Map<String, dynamic>);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      if (e.message.contains('already been taken')) {
        return 'Nama atau email sudah dipakai akun lain';
      }
      return _onApiError(e);
    }
  }

  /// Ganti password. Mengembalikan pesan error (null = berhasil).
  Future<String?> savePassword(
    String oldPw,
    String newPw,
    String confirm,
  ) async {
    if (oldPw.isEmpty) return 'Password saat ini wajib diisi';
    final err = validatePassword(newPw);
    if (err != null) return err;
    if (newPw == oldPw) return 'Password baru harus berbeda dari password lama';
    if (newPw != confirm) return 'Konfirmasi password tidak sama';
    try {
      await ApiClient.instance.put('/me/password', {
        'current_password': oldPw,
        'password': newPw,
        'password_confirmation': confirm,
      });
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  // ===================== MEMBER: DATA & AKSI LEWAT API (tahap 3) =====================

  /// Muat ulang semua data dashboard member dari server.
  Future<String?> refreshHome() async {
    final user = currentUser;
    if (!ApiClient.enabled || user == null) return null;
    if (isAdmin) {
      unawaited(loadAdminMembers()); // memuat seluruh data panel admin
      return null;
    }
    final id = user.id;
    final api = ApiClient.instance;
    try {
      final r = await Future.wait([
        api.get('/me'),
        api.get('/checkins'),
        api.get('/targets'),
        api.get('/announcements'),
        api.get('/plans'),
        api.get('/membership/freeze-requests'),
      ]);
      if (currentUser?.id != id) return null;
      _syncUser(user, r[0]['user'] as Map<String, dynamic>);
      _setMembership(id, r[0]['membership'] as Map<String, dynamic>?);
      _checkIns[id] = _list(r[1]['items']).map(_checkInFrom).toList();
      _targets[id] = _list(r[2]['items']).map(_targetFrom).toList();
      bestStreak[id] = (r[2]['best_streak_weeks'] as num?)?.toInt() ?? 0;
      announcements
        ..clear()
        ..addAll(_list(r[3]['items']).map(_announcementFrom));
      _applyPlans(_list(r[4]['items']));
      _applyFreezeRequests(user, _list(r[5]['items']));
      notifyListeners();
      return await loadClasses();
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  // ------------------------------------------------------------ paket
  Future<String?> loadPlans() async {
    if (!ApiClient.enabled || currentUser == null || isAdmin) return null;
    try {
      final res = await ApiClient.instance.get('/plans');
      _applyPlans(_list(res['items']));
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  void _applyPlans(List<Map<String, dynamic>> rows) {
    plans
      ..clear()
      ..addAll(
        rows.map(
          (j) => PlanOption(
            j['code'] as String,
            j['name'] as String,
            (j['days'] as num).toInt(),
            (j['price'] as num).toInt(),
            originalPrice: (j['original_price'] as num?)?.toInt(),
            enabled: j['is_enabled'] == true,
            promoName: (j['promo'] as Map<String, dynamic>?)?['name'] as String?,
            promoPrice: ((j['promo'] as Map<String, dynamic>?)?['final_price'] as num?)
                ?.toInt(),
          ),
        ),
      );
  }

  // ------------------------------------------------------ kelas & booking
  /// Jadwal 7 hari ke depan + semua booking milikku (layar Booking Kelas).
  Future<String?> loadClasses({int days = 7}) async {
    final user = currentUser;
    if (!ApiClient.enabled || user == null || isAdmin) return null;
    String two(int n) => n.toString().padLeft(2, '0');
    final base = today();
    try {
      final res = await Future.wait([
        for (var i = 0; i < days; i++)
          ApiClient.instance.get(
            '/classes?date=${(() {
              final d = base.add(Duration(days: i));
              return '${d.year}-${two(d.month)}-${two(d.day)}';
            })()}',
          ),
        ApiClient.instance.get('/bookings'),
      ]);
      if (currentUser?.id != user.id) return null;
      _applyClasses(user.id, [for (final r in res) ..._list(r['items'])]);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  void _applyClasses(String userId, List<Map<String, dynamic>> rows) {
    final byId = <String, Map<String, dynamic>>{};
    for (final c in rows) {
      byId['${c['id']}'] = c; // yang belakangan (is_booked) menimpa
    }
    final all = byId.values.toList();
    classes
      ..clear()
      ..addAll(all.map(_classFrom));
    _bookings[userId] = {
      for (final c in all)
        if (c['is_booked'] == true) '${c['id']}',
    };
  }

  Future<String?> book(GymClass c) async {
    if (currentUser?.blocked ?? false) {
      return 'Akun kamu diblokir. Hubungi admin gym.';
    }
    if (!hasActiveMembership) return 'Membership kamu tidak aktif';
    if (isFrozen) return 'Booking dijeda selama membership dibekukan';
    try {
      await ApiClient.instance.post('/bookings', {'class_id': int.parse(c.id)});
      (_bookings[uid] ??= {}).add(c.id);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      if (e.status == 409 || e.status == 422) await loadClasses(); // data usang
      return _onApiError(e);
    }
  }

  Future<String?> cancelBooking(GymClass c) async {
    try {
      await ApiClient.instance.delete('/bookings/${c.id}');
      _bookings[uid]?.remove(c.id);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  // ------------------------------------------------------------- target
  Future<String?> addTarget(Target t) async {
    if (!hasActiveMembership) return 'Target hanya untuk member aktif';
    if (t.name.trim().isEmpty) return 'Nama target wajib diisi';
    String two(int n) => n.toString().padLeft(2, '0');
    final weekly = t.period == TargetPeriod.weekly;
    try {
      final res = await ApiClient.instance.post('/targets', {
        'name': t.name.trim(),
        'period': weekly ? 'weekly' : 'monthly',
        'count': t.count,
        'days': weekly ? (t.days.toList()..sort()) : <int>[],
        'reminder': t.reminder,
        'reminder_time': t.reminder
            ? '${two(t.reminderHour)}:${two(t.reminderMinute)}'
            : null,
      });
      (_targets[uid] ??= []).add(_targetFrom(res));
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  Future<String?> deleteTarget(String id) async {
    try {
      await ApiClient.instance.delete('/targets/$id');
      _targets[uid]?.removeWhere((t) => t.id == id);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  // ----------------------------------------------------------- pembayaran
  PendingPayment _pendingFrom(
    Map<String, dynamic> j,
    PlanOption plan, {
    String method = 'QRIS',
  }) => PendingPayment(
    plan: plan,
    trxId: j['code'] as String,
    expiresAt: DateTime.parse(j['expires_at'] as String).toLocal(),
    method: method,
    nominalOff:
        (j['discount'] as num?)?.toInt() ?? 0, // potongan final dari server
    promoCode: j['promo_label'] as String?,
  );

  Txn _txnFrom(Map<String, dynamic> j, AppUser user) => Txn(
    id: j['code'] as String,
    planName: j['plan_name'] as String,
    method: (j['method'] ?? '-') as String,
    amount: (j['amount'] as num).toInt(),
    at: DateTime.parse((j['paid_at'] ?? j['created_at']) as String).toLocal(),
    userId: user.id,
    memberName: user.name,
    memberId: user.memberId,
    basePrice: (j['base_price'] as num?)?.toInt(),
    discount: (j['discount'] as num?)?.toInt() ?? 0,
    promoLabel: j['promo_label'] as String?,
    periodStart: DateTime.tryParse('${j['period_start'] ?? ''}'),
    periodEnd: DateTime.tryParse('${j['period_end'] ?? ''}'),
    planDays: (j['plan_days'] as num?)?.toInt() ?? 0,
  );

  /// Buat pesanan di server (promo otomatis dihitung server).
  Future<String?> startCheckout(PlanOption plan) async {
    try {
      final res = await ApiClient.instance.post('/orders', {
        'plan_code': plan.id,
      });
      pending = _pendingFrom(res, plan);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  /// Kode promo divalidasi server dengan membuat ulang pesanan.
  Future<String?> applyPromo(String code) async {
    final p = pending;
    if (p == null) return 'Tidak ada transaksi';
    try {
      final res = await ApiClient.instance.post('/orders', {
        'plan_code': p.plan.id,
        'promo_code': code.trim(),
      });
      pending = _pendingFrom(res, p.plan, method: p.method);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  Future<String?> refreshExpiry() async {
    final p = pending;
    if (p == null) return 'Tidak ada transaksi';
    try {
      final res = await ApiClient.instance.post('/orders/${p.trxId}/refresh');
      p.expiresAt = DateTime.parse(res['expires_at'] as String).toLocal();
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  Future<void> cancelCheckout() async {
    final p = pending;
    pending = null;
    notifyListeners();
    if (p != null && !p.paid) {
      try {
        await ApiClient.instance.post('/orders/${p.trxId}/cancel');
      } on ApiException {
        // abaikan
      }
    }
  }

  /// Simulasi pembayaran (hanya aktif bila backend APP_ENV=local/testing).
  /// Di produksi status berubah lewat webhook payment gateway.
  Future<String?> confirmPayment() async {
    final p = pending;
    final user = currentUser;
    if (p == null || user == null) return 'Tidak ada transaksi';
    if (p.paid) return 'Pembayaran sudah dikonfirmasi';
    try {
      final res = await ApiClient.instance.post(
        '/orders/${p.trxId}/simulate-pay',
        {'method': p.method},
      );
      _setMembership(user.id, res['membership'] as Map<String, dynamic>?);
      user.joinedAt ??= DateTime.now();
      final t = _txnFrom(res['transaction'] as Map<String, dynamic>, user);
      (_txns[user.id] ??= []).insert(0, t);
      lastTxn = t;
      p.paid =
          true; // pending dibiarkan agar layar tidak redirect saat transisi
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  // ----------------------------------------------------------- pembekuan
  Future<String?> loadFreezeRequests() async {
    final user = currentUser;
    if (!ApiClient.enabled || user == null || isAdmin) return null;
    try {
      final res = await ApiClient.instance.get('/membership/freeze-requests');
      if (currentUser?.id != user.id) return null;
      _applyFreezeRequests(user, _list(res['items']));
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  void _applyFreezeRequests(AppUser user, List<Map<String, dynamic>> rows) {
    freezeRequests.removeWhere((r) => r.userId == user.id);
    for (final j in rows) {
      final r = FreezeRequest(
        id: '${j['id']}',
        userId: user.id,
        type: j['type'] == 'unfreeze'
            ? FreezeRequestType.unfreeze
            : FreezeRequestType.freeze,
        reason: (j['reason'] ?? '') as String,
        since: DateTime.parse(j['since'] as String),
        requestedAt:
            DateTime.tryParse('${j['requested_at'] ?? ''}')?.toLocal() ??
            DateTime.now(),
        days: (j['days'] as num?)?.toInt() ?? 0,
      );
      r.status = switch (j['status']) {
        'approved' => 'Disetujui',
        'rejected' => 'Ditolak',
        _ => 'Menunggu',
      };
      freezeRequests.add(r);
    }
  }

  Future<String?> requestFreezeMembership(
    DateTime start,
    int days,
    String reason,
  ) async {
    final m = membership;
    if (m == null || !m.isActive) return 'Membership tidak aktif';
    if (days <= 0) return 'Lama pembekuan tidak valid';
    if (reason.trim().isEmpty) return 'Alasan pembekuan wajib diisi';
    String two(int n) => n.toString().padLeft(2, '0');
    final s = dateOnly(start);
    try {
      await ApiClient.instance.post('/membership/freeze-requests', {
        'start': '${s.year}-${two(s.month)}-${two(s.day)}',
        'days': days,
        'reason': reason.trim(),
      });
      await loadFreezeRequests();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  Future<String?> requestUnfreezeMembership() async {
    try {
      await ApiClient.instance.post('/membership/unfreeze-requests');
      await loadFreezeRequests();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  // ---------------------------------------------------------- foto wajah
  /// Kirim 3 foto; server menyimpan rata-rata embedding-nya.
  Future<String?> enrollFace(List<Uint8List> photos) async {
    final u = currentUser;
    if (u == null) return 'Silakan login lagi';
    try {
      await ApiClient.instance.postFiles('/me/face', 'photos[]', photos);
      u.faceBytes = photos.first;
      u.faceEnrolled = true;
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  /// Token ditolak server (dicabut / kedaluwarsa): keluar secara lokal.
  String _onApiError(ApiException e) {
    if (e.status == 401) {
      ApiClient.instance.clearToken(); // ignore: unawaited_futures
      _clearSession();
    }
    return e.message;
  }

  static List<Map<String, dynamic>> _list(Object? v) =>
      ((v as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

  void _syncUser(AppUser u, Map<String, dynamic> j) {
    DateTime? date(Object? v) => v is String ? DateTime.tryParse(v) : null;
    u.name = j['name'] as String;
    u.email = j['email'] as String;
    u.phone = (j['phone'] ?? '') as String;
    u.gender = (j['gender'] ?? '') as String;
    u.birthDate = date(j['birth_date']);
    u.joinedAt = date(j['joined_at']);
    u.blocked = j['is_blocked'] == true;
    u.faceEnrolled = j['has_face'] == true;
  }

  void _setMembership(String id, Map<String, dynamic>? m) {
    if (m == null) {
      _memberships.remove(id);
      return;
    }
    final ms = Membership(
      planName: m['plan_name'] as String,
      start: DateTime.parse(m['starts_on'] as String),
      end: DateTime.parse(m['ends_on'] as String),
      totalDays: (m['total_days'] as num).toInt(),
    );
    final f = m['freeze'];
    if (f is Map) {
      ms.freeze = FreezeRecord(
        start: DateTime.parse(f['starts_on'] as String),
        end: DateTime.parse(f['ends_on'] as String),
        reason: (f['reason'] ?? '') as String,
        remainingAtStart: (m['remaining_days'] as num).toInt(),
      );
    }
    ms.freezeDaysUsed =
        Membership.maxFreezeDays - (m['freeze_days_available'] as num).toInt();
    _memberships[id] = ms;
  }

  CheckIn _checkInFrom(Map<String, dynamic> j) => CheckIn(
    DateTime.parse(j['checked_in_at'] as String).toLocal(),
    area: (j['area'] ?? 'Lantai Beban') as String,
    method: (j['method_label'] ?? 'Check-in wajah') as String,
    out: DateTime.tryParse('${j['checked_out_at'] ?? ''}')?.toLocal(),
  );

  Target _targetFrom(Map<String, dynamic> j) {
    final time = (j['reminder_time'] as String?)?.split(':');
    return Target(
      id: '${j['id']}',
      name: j['name'] as String,
      period: j['period'] == 'monthly'
          ? TargetPeriod.monthly
          : TargetPeriod.weekly,
      count: (j['count'] as num).toInt(),
      days: ((j['days'] as List?) ?? const [])
          .map((e) => int.parse('$e'))
          .toSet(),
      reminder: j['reminder'] == true,
      reminderHour: time == null ? 10 : (int.tryParse(time[0]) ?? 10),
      reminderMinute: time == null || time.length < 2
          ? 0
          : (int.tryParse(time[1]) ?? 0),
    );
  }

  GymClass _classFrom(Map<String, dynamic> j) {
    final booked = (j['booked_count'] as num).toInt();
    final mine = j['is_booked'] == true;
    return GymClass(
      id: '${j['id']}',
      title: j['title'] as String,
      studio: (j['studio'] ?? '') as String,
      coach: (j['coach'] ?? '') as String,
      category: (j['category'] ?? '') as String,
      start: DateTime.parse(j['starts_at'] as String).toLocal(),
      capacity: (j['capacity'] as num).toInt(),
      bookedByOthers: booked - (mine ? 1 : 0),
    );
  }

  Announcement _announcementFrom(Map<String, dynamic> j) => Announcement(
    j['category'] as String,
    j['title'] as String,
    (j['views'] as num?)?.toInt() ?? 0,
    DateTime.tryParse('${j['published_at'] ?? ''}')?.toLocal() ??
        DateTime.now(),
    id: '${j['id']}',
    body: (j['body'] ?? '') as String,
    targetUserId: j['target_user_id'] == null ? null : '${j['target_user_id']}',
    isBanner: j['is_banner'] == true,
    validUntil: DateTime.tryParse('${j['valid_until'] ?? ''}'),
  );

  /// Aturan password sesuai layar "Ganti Password".
  static String? validatePassword(String p) {
    if (p.length < 8) return 'Password minimal 8 karakter';
    if (!RegExp(r'[A-Za-z]').hasMatch(p) || !RegExp(r'\d').hasMatch(p)) {
      return 'Password harus mengandung huruf dan angka';
    }
    return null;
  }

  /// 0..4 untuk bar kekuatan password.
  static int passwordStrength(String p) {
    var s = 0;
    if (p.length >= 8) s++;
    if (RegExp(r'[A-Za-z]').hasMatch(p) && RegExp(r'\d').hasMatch(p)) s++;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(p)) s++;
    if (p.length >= 12) s++;
    return s;
  }

  // ------------------------------------------------------------- classes
  List<GymClass> classesOn(DateTime day) {
    final l = classes.where((c) => dateOnly(c.start) == dateOnly(day)).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    return l;
  }

  bool isBooked(GymClass c) => (_bookings[uid] ?? {}).contains(c.id);
  int slotsLeft(GymClass c) =>
      c.capacity - c.bookedByOthers - (isBooked(c) ? 1 : 0);
  List<GymClass> get myBookings => classes.where((c) => isBooked(c)).toList();

  // ------------------------------------------------------------ check-in
  int visitsBetween(DateTime from, DateTime to) => (_checkIns[uid] ?? [])
      .where((c) => !c.at.isBefore(from) && c.at.isBefore(to))
      .length;

  int trainingDaysBetween(DateTime from, DateTime to) =>
    (_checkIns[uid] ?? [])
        .where((c) => !c.at.isBefore(from) && c.at.isBefore(to))
        .map((c) => dateOnly(c.at))
        .toSet()
        .length;

  int get visitsThisMonth {
    final n = today();
    return visitsBetween(
      DateTime(n.year, n.month, 1),
      DateTime(n.year, n.month + 1, 1),
    );
  }

  int get activeDaysThisMonth {
    final n = today();
    final from = DateTime(n.year, n.month, 1);
    final to = DateTime(n.year, n.month + 1, 1);
    return (_checkIns[uid] ?? [])
        .where((c) => !c.at.isBefore(from) && c.at.isBefore(to))
        .map((c) => dateOnly(c.at))
        .toSet()
        .length;
  }

  // ------------------------------------------------------- target/streak
  bool visitedOn(DateTime d) =>
      (_checkIns[uid] ?? []).any((c) => dateOnly(c.at) == dateOnly(d));

  List<bool> get weekDots {
    final ws = startOfWeek(today());
    return List.generate(
      7,
      (i) => visitedOn(DateTime(ws.year, ws.month, ws.day + i)),
    );
  }

  int targetProgress(Target t) {
    final n = today();
    if (t.period == TargetPeriod.weekly) {
      final ws = startOfWeek(n);
      return trainingDaysBetween(ws, DateTime(ws.year, ws.month, ws.day + 7));
    }
    return trainingDaysBetween(
      DateTime(n.year, n.month, 1),
      DateTime(n.year, n.month + 1, 1),
    );
  }

  Target? get weeklyTarget {
    for (final t in targets) {
      if (t.period == TargetPeriod.weekly) return t;
    }
    return null;
  }

  int get currentStreakWeeks {
    final goal = weeklyTarget?.count ?? 0;
    if (goal == 0) return 0;
    final ws = startOfWeek(today());
    var streak = 0;
    if (trainingDaysBetween(ws, DateTime(ws.year, ws.month, ws.day + 7)) >=
        goal) {
      streak++;
    }
    for (var i = 1; i < 260; i++) {
      final a = DateTime(ws.year, ws.month, ws.day - 7 * i);
      final b = DateTime(a.year, a.month, a.day + 7);
      if (trainingDaysBetween(a, b) >= goal) {
        streak++;
      } else {
        break;
      }
    }
    final best = bestStreak[uid] ?? 0;
    if (streak > best) bestStreak[uid] = streak;
    return streak;
  }

  int get bestStreakWeeks => max(bestStreak[uid] ?? 0, currentStreakWeeks);

  // ------------------------------------------------------------- payment
  void setPaymentMethod(String m) {
    pending?.method = m;
    notifyListeners();
  }

  // -------------------------------------------------------------- freeze
  /// Booking yang akan dibatalkan jika pembekuan [start]..[start+days-1].
  List<GymClass> bookingsAffectedByFreeze(DateTime start, int days) {
    return _bookingsAffectedByFreezeFor(uid, start, days);
  }

  List<GymClass> _bookingsAffectedByFreezeFor(
    String userId,
    DateTime start,
    int days,
  ) {
    final end = start.add(Duration(days: days - 1));
    return classes.where((c) => (_bookings[userId] ?? {}).contains(c.id)).where(
      (c) {
        final d = dateOnly(c.start);
        return !d.isBefore(start) && !d.isAfter(end);
      },
    ).toList();
  }

  // ======================================================================
  // ADMIN
  // ======================================================================
  static DateTime? _date(Object? v) =>
      DateTime.tryParse('${v ?? ''}')?.toLocal();
  static int _int(Object? v) => (v as num?)?.toInt() ?? 0;
  static String _ymd(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  static String _ym(DateTime d) => _ymd(d).substring(0, 7);
  static MemberStatus _statusFrom(Object? v) => MemberStatus.values.firstWhere(
    (e) => e.name == v,
    orElse: () => MemberStatus.none,
  );

  /// Ambil satu jenis data admin; kegagalan disimpan di [membersError].
  Future<void> _adminLoad(
    String path,
    void Function(Map<String, dynamic> res) apply,
  ) async {
    final id = currentUser?.id;
    if (!isAdmin) return;
    try {
      final res = await ApiClient.instance.get(path);
      if (currentUser?.id != id) return; // sudah keluar saat menunggu
      apply(res);
      membersError = null;
    } on ApiException catch (e) {
      membersError = _onApiError(e);
    } catch (e) {
      debugPrint('Gagal membaca $path: $e');
      membersError = 'Data dari server tidak bisa dibaca';
    }
    notifyListeners();
  }

  /// Jalankan aksi admin. Mengembalikan pesan error (null = berhasil).
  Future<String?> _adminAction(Future<void> Function() action) async {
    try {
      await action();
      return null;
    } on ApiException catch (e) {
      return _onApiError(e);
    }
  }

  AppUser _memberFrom(Map<String, dynamic> j) {
    String str(String k) => (j[k] ?? '') as String;
    return AppUser(
      id: '${j['id']}',
      name: str('name'),
      email: str('email'),
      password: '',
      memberId: str('member_code'),
      phone: str('phone'),
      gender: str('gender'),
      birthDate: DateTime.tryParse(str('birth_date')),
      blocked: j['is_blocked'] == true,
    )..faceEnrolled = j['has_face'] == true;
  }

  /// Muat daftar member, lalu semua data lain milik panel admin.
  /// Batas server 200 member; di atas itu perlu paging.
  Future<void> loadAdminMembers() async {
    await _adminLoad('/admin/members?limit=200', (res) {
      _users.clear();
      _status.clear();
      _lastVisit.clear();
      for (final j in _list(res['items'])) {
        final u = _memberFrom(j);
        _users.add(u);
        _status[u.id] = _statusFrom(j['status']);
        final last = _date(j['last_visit_at']);
        if (last != null) _lastVisit[u.id] = last;
      }
    });
    await Future.wait([
      loadBlocks(),
      loadAdminFreezeRequests(),
      loadAdminPlans(),
      loadPromos(),
      loadAnnouncements(),
      loadDashboard(),
      loadLogs(),
      loadAdminTransactions(),
    ]);
    await loadReport(today());
  }

  /// Lengkapi data satu member (server mengirim 20 check-in & 10 transaksi terakhir).
  Future<void> loadMemberDetail(String id) async {
    if (!isAdmin) return;
    try {
      final res = await ApiClient.instance.get('/admin/members/$id');
      final mj = res['member'] as Map<String, dynamic>;
      var u = userById(id);
      if (u == null) {
        u = _memberFrom(mj);
        _users.add(u);
      }
      u.birthDate = DateTime.tryParse('${mj['birth_date'] ?? ''}');
      u.joinedAt = DateTime.tryParse('${mj['joined_at'] ?? ''}');
      u.blocked = mj['is_blocked'] == true;
      u.faceEnrolled = mj['has_face'] == true;
      _status[id] = _statusFrom(mj['status']);
      _setMembership(id, res['membership'] as Map<String, dynamic>?);
      _checkIns[id] = _list(res['checkins']).map(_checkInFrom).toList();
      _txns[id] = [for (final t in _list(res['transactions'])) _txnFrom(t, u)];
      blocks.removeWhere((b) => b.userId == id && b.active);
      final b = res['active_block'];
      if (b is Map<String, dynamic>)
        blocks.add(_blockFrom({...b, 'user_id': id}));
      _monthVisits[id] = _int(res['visits_this_month']);
      detailError = null;
    } on ApiException catch (e) {
      detailError = _onApiError(e);
    } catch (e) {
      debugPrint('Gagal membaca detail member: $e');
      detailError = 'Gagal memuat detail member';
    }
    notifyListeners();
  }

  // ------------------------------------------------------------- lookup
  List<AppUser> get members => List.unmodifiable(_users);

  AppUser? userById(String id) => _users.where((u) => u.id == id).firstOrNull;

  Membership? membershipOf(String id) => _memberships[id];

  List<CheckIn> checkInsOf(String id) =>
      List.of(_checkIns[id] ?? [])..sort((a, b) => b.at.compareTo(a.at));

  List<Txn> txnsOf(String id) =>
      List.of(_txns[id] ?? [])..sort((a, b) => b.at.compareTo(a.at));

  List<Txn> get allTxns => _allTxns;

  DateTime? lastVisitOf(String id) => _lastVisit[id];

  int visitsInMonthOf(String id, DateTime month) {
    final now = DateTime.now();
    if (month.year == now.year && month.month == now.month) {
      return _monthVisits[id] ?? 0;
    }
    return (_checkIns[id] ?? [])
        .where((c) => c.at.year == month.year && c.at.month == month.month)
        .length;
  }

  MemberStatus statusOf(AppUser u) => _status[u.id] ?? MemberStatus.none;

  BlockRecord? activeBlockOf(String id) =>
      blocks.where((b) => b.userId == id && b.active).lastOrNull;

  List<BlockRecord> get activeBlocks =>
      blocks.where((b) => b.active).toList().reversed.toList();

  List<BlockRecord> get reopenedBlocks =>
      blocks.where((b) => !b.active).toList().reversed.toList();

  /// Pencarian + filter untuk daftar / cari member.
  List<AppUser> searchMembers(
    String q, {
    MemberStatus? status,
    String? gender,
  }) {
    final k = q.trim().toLowerCase();
    return members.where((u) {
      if (k.isNotEmpty &&
          !(u.name.toLowerCase().contains(k) ||
              u.email.toLowerCase().contains(k) ||
              u.memberId.toLowerCase().contains(k))) {
        return false;
      }
      if (status != null && statusOf(u) != status) return false;
      if (gender != null && u.gender != gender) return false;
      return true;
    }).toList();
  }

  // ---------------------------------------------------- dashboard/laporan
  Future<void> loadDashboard() =>
      _adminLoad('/admin/dashboard', (res) => _dash = res);

  int get activeMemberCount => _int(_dash?['active_members']);
  int get blockedCount => _int(_dash?['blocked_members']);
  int get newMembersToday => _int(_dash?['new_members_today']);
  int get visitsToday => _int(_dash?['visits_today']);
  int get visitsYesterday => _int(_dash?['visits_yesterday']);
  int get revenue30 => _int(_dash?['revenue_30']);
  int get revenuePrev30 => _int(_dash?['revenue_prev_30']);

  List<AppUser> get expiringMembers => [
    for (final j in _list(_dash?['expiring_members']))
      if (userById('${j['id']}') case final u?) u,
  ];

  int remainingDaysOf(String id) {
    for (final j in _list(_dash?['expiring_members'])) {
      if ('${j['id']}' == id) return _int(j['remaining_days']);
    }
    return membershipOf(id)?.remainingDays ?? 0;
  }

  /// Kunjungan per jam (14 hari terakhir), 8 kolom mulai jam 6.
  List<int> get hourlyBuckets {
    final v = _dash?['hourly_buckets'];
    return v is List ? [for (final e in v) _int(e)] : List.filled(8, 0);
  }

  List<DateTime> get reportMonths {
    final n = today();
    return List.generate(6, (i) => DateTime(n.year, n.month - i, 1));
  }

  Future<void> loadReport(DateTime m) =>
      _adminLoad('/admin/reports?month=${_ym(m)}&inactive_days=30', (res) {
        final k = _ym(m);
        final prev = _ym(DateTime(m.year, m.month - 1, 1));
        _visitsByMonth[k] = _int(res['visits']);
        _visitsByMonth[prev] = _int(res['visits_prev_month']);
        _revenueByMonth[k] = _int(res['revenue']);
        _revenueByMonth[prev] = _int(res['revenue_prev_month']);
        _weekly[k] = [for (final v in res['weekly_visits'] as List) _int(v)];
        _inactive = [
          for (final j in _list(res['inactive_members']))
            if (userById('${j['id']}') case final u?)
              (user: u, days: _int(j['days'])),
        ];
      });

  int visitsInMonth(DateTime m) => _visitsByMonth[_ym(m)] ?? 0;
  int revenueInMonth(DateTime m) => _revenueByMonth[_ym(m)] ?? 0;
  List<int> weeklyVisits(DateTime m) => _weekly[_ym(m)] ?? List.filled(4, 0);

  List<({AppUser user, int days})> inactiveMembers({int days = 30}) =>
      _inactive.where((e) => e.days >= days).toList();

  Future<void> loadLogs() => _adminLoad('/admin/logs?limit=200', (res) {
    logs
      ..clear()
      ..addAll([
        for (final j in _list(res['items']))
          LogEntry(
            '${j['kind']}',
            '${j['text']}',
            _date(j['at']) ?? DateTime.now(),
            '${j['detail'] ?? ''}',
          ),
      ]);
  });

  Future<void> loadAdminTransactions() =>
      _adminLoad('/admin/transactions?limit=200', (res) {
        _allTxns = [
          for (final t in _list(res['items']))
            _txnFrom(
              t,
              _memberFrom({
                'id': t['user_id'] ?? '',
                'name': t['member_name'],
                'member_code': t['member_code'],
              }),
            ),
        ];
      });

  // ------------------------------------------------------------- scan wajah
  /// Kirim foto ke server. [denied] berisi alasan bila member tidak boleh masuk.
    Future<({AppUser? user, String? denied, bool inside, String? error})> scanFace(
    Uint8List photo,
  ) async {
    try {
      final res = await ApiClient.instance.postFile('/admin/scan', 'photo', photo);
      final id = '${(res['member'] as Map)['id']}';
      await loadMemberDetail(id);
      final u = userById(id);
      return (
        user: u,
        denied: res['denied_reason'] as String?,
        inside: res['inside'] == true,
        error: u == null ? detailError : null,
      );
    } on ApiException catch (e) {
      return (user: null, denied: null, inside: false, error: _onApiError(e));
    }
  }

  Future<String?> adminCheckOut(AppUser u, {bool manual = false}) async {
    final err = await _adminAction(
      () => ApiClient.instance.post('/admin/checkouts', {
        'user_id': int.parse(u.id),
        'method': manual ? 'manual' : 'face',
      }),
    );
    if (err == null) await Future.wait([loadMemberDetail(u.id), loadLogs()]);
    return err;
  }

  /// Server memeriksa paket, blokir, dan jeda 2 menit.
  Future<String?> adminCheckIn(
    AppUser u, {
    String method = 'Check-in wajah',
  }) async {
    final err = await _adminAction(
      () => ApiClient.instance.post('/admin/checkins', {
        'user_id': int.parse(u.id),
        'method': method == 'Check-in wajah' ? 'face' : 'manual',
      }),
    );
    if (err == null) {
      _lastVisit[u.id] = DateTime.now();
      await Future.wait([loadMemberDetail(u.id), loadDashboard(), loadLogs()]);
    }
    return err;
  }

  // ----------------------------------------------------------- blokir
  BlockRecord _blockFrom(Map<String, dynamic> j) =>
      BlockRecord(
          userId: '${j['user_id']}',
          reason: '${j['reason'] ?? ''}',
          by: '${j['blocked_by'] ?? '-'}',
          at: _date(j['blocked_at']) ?? DateTime.now(),
        )
        ..active = j['active'] != false
        ..unblockNote = j['unblock_note'] as String?
        ..unblockAt = _date(j['unblocked_at']);

  Future<void> loadBlocks() => _adminLoad('/admin/blocks', (res) {
    final fresh = [
      for (final j in [..._list(res['active']), ..._list(res['reopened'])])
        _blockFrom(j),
    ]..sort((a, b) => a.at.compareTo(b.at));
    blocks
      ..clear()
      ..addAll(fresh);
  });

  Future<String?> blockMember(String id, String reason) async {
    if (reason.trim().isEmpty) return 'Alasan pemblokiran wajib diisi';
    return _changeBlock(id, 'block', {'reason': reason.trim()});
  }

  Future<String?> unblockMember(String id, String note) =>
      _changeBlock(id, 'unblock', {'note': note.trim()});

  Future<String?> _changeBlock(
    String id,
    String action,
    Map<String, dynamic> body,
  ) async {
    final err = await _adminAction(() async {
      final row = await ApiClient.instance.post(
        '/admin/members/$id/$action',
        body,
      );
      userById(id)?.blocked = row['is_blocked'] == true;
      _status[id] = _statusFrom(row['status']);
    });
    if (err == null) {
      await Future.wait([loadBlocks(), loadDashboard(), loadLogs()]);
    }
    return err;
  }

  // ------------------------------------------------------- permintaan beku
  List<FreezeRequest> freezeRequestsBy(String status) =>
      freezeRequests.where((r) => r.status == status).toList();

  Future<void> loadAdminFreezeRequests() =>
      _adminLoad('/admin/freeze-requests', (res) {
        const labels = {'approved': 'Disetujui', 'rejected': 'Ditolak'};
        final fresh = <FreezeRequest>[];
        for (final j in _list(res['items'])) {
          final user = j['user'];
          if (user is! Map) continue;
          fresh.add(
            FreezeRequest(
              id: '${j['id']}',
              userId: '${user['id']}',
              type: j['type'] == 'unfreeze'
                  ? FreezeRequestType.unfreeze
                  : FreezeRequestType.freeze,
              reason: '${j['reason'] ?? ''}',
              since: DateTime.tryParse('${j['since']}') ?? today(),
              requestedAt: _date(j['requested_at']) ?? DateTime.now(),
              days: _int(j['days']),
            )..status = labels['${j['status']}'] ?? 'Menunggu',
          );
        }
        fresh.sort((a, b) => a.requestedAt.compareTo(b.requestedAt));
        freezeRequests
          ..clear()
          ..addAll(fresh);
      });

  Future<String?> decideFreezeRequest(String id, bool approve) async {
    final userId = freezeRequests.where((r) => r.id == id).firstOrNull?.userId;
    final err = await _adminAction(
      () => ApiClient.instance.post('/admin/freeze-requests/$id/decision', {
        'approve': approve,
      }),
    );
    await loadAdminFreezeRequests();
    if (err == null && userId != null) {
      await Future.wait([
        loadMemberDetail(userId),
        loadDashboard(),
        loadLogs(),
      ]);
    }
    return err;
  }

  // -------------------------------------------------------------- paket
  List<PlanOption> get activePlans => plans.where((p) => p.enabled).toList();

  Future<void> loadAdminPlans() => _adminLoad('/admin/plans', (res) {
    final rows = _list(res['items']);
    _planServerIds
      ..clear()
      ..addAll({for (final j in rows) '${j['code']}': '${j['id']}'});
    _applyPlans(rows);
  });

  Future<String?> updatePlanPrice(String id, int price) async {
    if (price < 50000) return 'Harga minimal Rp 50.000';
    return _changePlan(
      id,
      (sid) => ApiClient.instance.put('/admin/plans/$sid', {'price': price}),
    );
  }

  Future<String?> setPlanEnabled(String id, bool on) => _changePlan(
    id,
    (sid) =>
        ApiClient.instance.patch('/admin/plans/$sid/enabled', {'enabled': on}),
  );

  Future<String?> _changePlan(
    String code,
    Future<Object?> Function(String serverId) call,
  ) async {
    final sid = _planServerIds[code];
    if (sid == null)
      return 'Data belum dimuat dari server. Buka ulang layar ini.';
    final err = await _adminAction(() => call(sid));
    await Future.wait([loadAdminPlans(), loadLogs()]);
    return err;
  }

  // -------------------------------------------------------------- promo
  /// Promo otomatis terbaik (tanpa kode), untuk pratinjau harga di panel admin.
  Promo? promoFor(PlanOption plan, bool isRenewal) {
    Promo? best;
    for (final p in promos) {
      if (p.code != null) continue; // promo berkode tidak otomatis
      if (!p.isRunning) continue;
      if (!p.planIds.contains(plan.id)) continue;
      if (p.renewalOnly && !isRenewal) continue;
      if (best == null ||
          p.discountFor(plan.price) > best.discountFor(plan.price)) {
        best = p;
      }
    }
    return best;
  }

  String? validatePromo(Promo p) {
    if (p.name.trim().isEmpty) return 'Nama promo wajib diisi';
    if (p.code != null && !RegExp(r'^[A-Za-z0-9_-]{3,30}$').hasMatch(p.code!)) {
      return 'Kode promo 3-30 karakter: huruf, angka, - atau _';
    }
    if (p.value <= 0) return 'Nilai diskon harus lebih dari 0';
    if (p.type == PromoType.percent && p.value > 100) {
      return 'Diskon persen maksimal 100%';
    }
    if (p.quota <= 0) return 'Kuota harus lebih dari 0';
    if (p.planIds.isEmpty) return 'Pilih minimal satu paket';
    if (dateOnly(p.end).isBefore(dateOnly(p.start))) {
      return 'Tanggal selesai harus setelah tanggal mulai';
    }
    return null;
  }

  Future<void> loadPromos() => _adminLoad('/admin/promos', (res) {
    DateTime day(Object? v) => DateTime.tryParse('${v ?? ''}') ?? today();
    promos
      ..clear()
      ..addAll([
        for (final j in _list(res['items']))
          Promo(
              id: '${j['id']}',
              name: '${j['name']}',
              code: j['code'] as String?,
              type: j['type'] == 'nominal'
                  ? PromoType.nominal
                  : PromoType.percent,
              value: _int(j['value']),
              quota: _int(j['quota']),
              planIds: {for (final c in (j['plan_codes'] as List)) '$c'},
              renewalOnly: j['renewal_only'] == true,
              start: day(j['starts_on']),
              end: day(j['ends_on']),
            )
            ..used = _int(j['used'])
            ..enabled = j['is_enabled'] == true
            ..endedManually = j['ended_manually'] == true,
      ]);
  });

  Map<String, dynamic> _promoBody(Promo p) => {
    'name': p.name.trim(),
    'code': p.code,
    'type': p.type == PromoType.percent ? 'percent' : 'nominal',
    'value': p.value,
    'quota': p.quota,
    'plan_codes': p.planIds.toList(),
    'renewal_only': p.renewalOnly,
    'starts_on': _ymd(p.start),
    'ends_on': _ymd(p.end),
  };

  Future<String?> _promoCall(Future<Object?> Function() call) async {
    final err = await _adminAction(call);
    await Future.wait([loadPromos(), loadLogs()]);
    return err;
  }

  Future<String?> addPromo(Promo p) async =>
      validatePromo(p) ??
      await _promoCall(
        () => ApiClient.instance.post('/admin/promos', _promoBody(p)),
      );

  Future<String?> updatePromo(Promo p) async =>
      validatePromo(p) ??
      await _promoCall(
        () => ApiClient.instance.put('/admin/promos/${p.id}', _promoBody(p)),
      );

  Future<String?> endPromo(String id) =>
      _promoCall(() => ApiClient.instance.post('/admin/promos/$id/end'));

  Future<String?> setPromoEnabled(String id, bool on) => _promoCall(
    () =>
        ApiClient.instance.patch('/admin/promos/$id/enabled', {'enabled': on}),
  );

  String newPromoId() => ''; // id dibuat oleh server

  // ------------------------------------------------------- kelola informasi
  /// Semua informasi (termasuk draft/terjadwal/arsip) untuk admin.
  List<Announcement> get allAnnouncements =>
      List.of(announcements)..sort((a, b) => b.at.compareTo(a.at));

  String newAnnouncementId() => ''; // id dibuat oleh server

  String? validateAnnouncement(Announcement a) {
    if (a.title.trim().isEmpty) return 'Judul wajib diisi';
    if (a.status != InfoStatus.draft && a.body.trim().isEmpty) {
      return 'Isi informasi wajib diisi';
    }
    if (a.targetUserId != null && userById(a.targetUserId!) == null) {
      return 'Member tujuan tidak ditemukan';
    }
    final v = a.validUntil;
    if (v != null && dateOnly(v).isBefore(dateOnly(a.at))) {
      return 'Tanggal berlaku harus sama atau setelah tanggal terbit';
    }
    return null;
  }

  Future<void> loadAnnouncements() => _adminLoad('/admin/announcements', (res) {
    announcements
      ..clear()
      ..addAll([
        for (final j in _list(res['items']))
          _announcementFrom(j)
            ..status = InfoStatus.values.firstWhere(
              (e) => e.name == j['status'],
              orElse: () => InfoStatus.draft,
            ),
      ]);
  });

  Future<String?> _announcementCall(Future<Object?> Function() call) async {
    final err = await _adminAction(call);
    await Future.wait([loadAnnouncements(), loadLogs()]);
    return err;
  }

  Future<String?> saveAnnouncement(Announcement draft) async {
    final invalid = validateAnnouncement(draft);
    if (invalid != null) return invalid;
    final isNew = !announcements.any((e) => e.id == draft.id);
    final published = draft.status == InfoStatus.published;
    final body = <String, dynamic>{
      'category': draft.category,
      'title': draft.title.trim(),
      'body': draft.body.trim(),
      'target_user_id': draft.targetUserId == null
          ? null
          : int.tryParse(draft.targetUserId!),
      'is_banner': draft.isBanner,
      'valid_until': draft.validUntil == null ? null : _ymd(draft.validUntil!),
      if (published) 'publish_at': draft.at.toUtc().toIso8601String(),
      'status': published ? 'published' : 'draft',
    };
    return _announcementCall(
      () => isNew
          ? ApiClient.instance.post('/admin/announcements', body)
          : ApiClient.instance.put('/admin/announcements/${draft.id}', body),
    );
  }

  Future<String?> setAnnouncementArchived(String id, bool archived) =>
      _announcementCall(
        () => ApiClient.instance.patch('/admin/announcements/$id/archive', {
          'archived': archived,
        }),
      );

  Future<String?> deleteAnnouncement(String id) => _announcementCall(
    () => ApiClient.instance.delete('/admin/announcements/$id'),
  );

  // ------------------------------------------------------------- informasi
  /// Informasi yang tampil untuk member yang sedang login, terbaru dulu.
  List<Announcement> get visibleAnnouncements =>
      announcements.where((a) => a.isLive && a.isFor(uid)).toList()
        ..sort((a, b) => b.at.compareTo(a.at));

  /// Banner terbaru untuk member yang sedang login (null = tidak ada banner).
  Announcement? get activeBanner =>
      visibleAnnouncements.where((a) => a.isBanner).firstOrNull;

  /// Dipanggil saat member membuka detail informasi.
  // API: POST /announcements/:id/view
  void markAnnouncementViewed(String id) {
    final a = announcements.where((e) => e.id == id).firstOrNull;
    if (a == null) return;
    a.views++;
    notifyListeners();
    if (!isAdmin) {
      ApiClient.instance
          .post('/announcements/$id/view')
          .then((res) {
            final v = (res['views'] as num?)?.toInt();
            if (v != null && v != a.views) {
              a.views = v;
              notifyListeners();
            }
          })
          .catchError((_) {});
    }
  }
}
