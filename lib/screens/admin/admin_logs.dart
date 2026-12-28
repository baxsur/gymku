import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter/services.dart';

import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'admin_common.dart';
import 'admin_dashboard.dart' show LogRow;

class LogsHubScreen extends StatefulWidget {
  const LogsHubScreen({super.key});
  @override
  State<LogsHubScreen> createState() => _LogsHubScreenState();
}

class _LogsHubScreenState extends State<LogsHubScreen> {
  int _page = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Column(children: [
            const AdminHeader('Log Aktivitas', showBack: true),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Segmented(
                  labels: const ['Log Member', 'Log Admin'],
                  index: _page,
                  onChanged: (i) => setState(() => _page = i)),
            ),
            Expanded(child: _page == 0 ? const MemberLogPage() : const AdminLogPage()),
          ]),
        ),
      );
}

// ------------------------------------------------------------------ bersama
Future<List<LogEntry>> _fetchLogs(String actor) async {
  final res = await ApiClient.instance.get('/admin/logs?actor=$actor&limit=200');
  return [
    for (final j in res['items'] as List)
      LogEntry('${j['kind']}', '${j['text']}',
          DateTime.parse('${j['at']}').toLocal(), '${j['detail'] ?? ''}'),
  ];
}

Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: PillChip(label, selected: selected, onTap: onTap),
    );

Widget _chipRow(List<Widget> chips) => SingleChildScrollView(
    scrollDirection: Axis.horizontal, child: Row(children: chips));

Widget _empty(String text) => Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
          child: Text(text,
              textAlign: TextAlign.center,
              style: AppText.body(13, color: AppColors.muted))),
    );

Widget _dayHeader(DateTime d) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
      child: Text(
          dateOnly(d) == today() ? 'Hari ini' : fmtDate(d, 'EEEE, d MMM yyyy'),
          style: AppText.body(12, weight: FontWeight.w800, color: AppColors.muted)),
    );

/// Daftar log dengan pemisah per tanggal.
List<Widget> _grouped(List<LogEntry> logs) {
  final out = <Widget>[];
  DateTime? day;
  for (final e in logs) {
    if (dateOnly(e.at) != day) {
      day = dateOnly(e.at);
      out.add(_dayHeader(day));
    }
    out.add(Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: LogRow(e)),
    ));
  }
  return out;
}

// ---------------------------------------------------------------- log admin
class AdminLogPage extends StatefulWidget {
  const AdminLogPage({super.key});
  @override
  State<AdminLogPage> createState() => _AdminLogPageState();
}

class _AdminLogPageState extends State<AdminLogPage> {
  static const _groups = <String, Set<String>>{
    'Semua': {},
    'Masuk/Keluar': {'checkin'},
    'Blokir': {'block', 'unblock'},
    'Pembekuan': {'freeze'},
    'Paket & Promo': {'price', 'promo'},
    'Informasi': {'info'},
  };
  late final Future<List<LogEntry>> _future = _fetchLogs('admin');
  String _group = 'Semua';
  String _query = '';

  @override
  Widget build(BuildContext context) => FutureBuilder<List<LogEntry>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) return _empty('Gagal memuat log: ${snap.error}');
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final kinds = _groups[_group]!;
          final q = _query.trim().toLowerCase();
          final logs = snap.data!
              .where((e) => kinds.isEmpty || kinds.contains(e.kind))
              .where((e) => '${e.text} ${e.detail}'.toLowerCase().contains(q))
              .toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              SearchBox(
                  hint: 'Cari tindakan atau nama',
                  onChanged: (v) => setState(() => _query = v)),
              const SizedBox(height: 10),
              _chipRow([
                for (final g in _groups.keys)
                  _chip(g, _group == g, () => setState(() => _group = g)),
              ]),
              if (logs.isEmpty) _empty('Tidak ada aktivitas yang cocok'),
              ..._grouped(logs),
            ],
          );
        },
      );
}

// --------------------------------------------------------------- log member
class Visit {
  Visit(Map<String, dynamic> j)
      : userId = '${j['user_id']}',
        name = '${j['name'] ?? '-'}',
        code = '${j['member_code'] ?? '-'}',
        at = DateTime.parse('${j['checked_in_at']}').toLocal(),
        out = DateTime.tryParse('${j['checked_out_at'] ?? ''}')?.toLocal(),
        state = '${j['state']}',
        face = j['method'] == 'face';

  final String userId, name, code, state;
  final DateTime at;
  final DateTime? out;
  final bool face;

  /// Null bila member lupa checkout (lama latihan tidak diketahui).
  Duration? get duration {
    if (out != null) return out!.difference(at);
    return state == 'inside' ? DateTime.now().difference(at) : null;
  }
}

String _dur(Duration d) =>
    d.inHours > 0 ? '${d.inHours}j ${d.inMinutes % 60}m' : '${d.inMinutes}m';

Color _stateColor(String s) => switch (s) {
      'inside' => AppColors.teal,
      'done' => AppColors.navy,
      _ => const Color(0xFFF5A623),
    };

class MemberLogPage extends StatefulWidget {
  const MemberLogPage({super.key});
  @override
  State<MemberLogPage> createState() => _MemberLogPageState();
}

class _MemberLogPageState extends State<MemberLogPage> {
  static const _periods = ['Hari ini', 'Kemarin', '7 hari', '30 hari', 'Pilih tanggal'];
  static const _sorts = [
    'Masuk terbaru',
    'Masuk terlama',
    'Latihan terlama',
    'Latihan tersingkat',
    'Nama A-Z',
  ];

  int _tab = 0; // 0 = kunjungan, 1 = aktivitas lain
  int _period = 0;
  DateTimeRange? _custom;
  int _sort = 0;
  String _query = '';
  String? _state;
  bool? _face;
  int? _hour;

  List<Visit> _visits = [];
  bool _loading = true;
  bool _truncated = false;
  String? _error;
  int _request = 0; // abaikan balasan lama
  late final Future<List<LogEntry>> _others = _fetchLogs('member');

  @override
  void initState() {
    super.initState();
    _load();
  }

  (DateTime, DateTime) get _range {
    final t = today();
    final tomorrow = DateTime(t.year, t.month, t.day + 1);
    DateTime ago(int days) => DateTime(t.year, t.month, t.day - days);
    return switch (_period) {
      0 => (t, tomorrow),
      1 => (ago(1), t),
      2 => (ago(6), tomorrow),
      3 => (ago(29), tomorrow),
      _ => (
          _custom!.start,
          DateTime(_custom!.end.year, _custom!.end.month, _custom!.end.day + 1)
        ),
    };
  }

  Future<void> _load() async {
    final id = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    final (from, to) = _range;
    String enc(DateTime d) => Uri.encodeQueryComponent(d.toUtc().toIso8601String());
    try {
      final res = await ApiClient.instance
          .get('/admin/visits?from=${enc(from)}&to=${enc(to)}');
      if (!mounted || id != _request) return;
      setState(() {
        _visits = [
          for (final j in res['items'] as List) Visit(j as Map<String, dynamic>)
        ];
        _truncated = res['truncated'] == true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || id != _request) return;
      setState(() {
        _error = 'Gagal memuat kunjungan: $e';
        _loading = false;
      });
    }
  }

  Future<void> _pickPeriod(int i) async {
    if (i == 4) {
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2024),
        lastDate: today(),
        initialDateRange: _custom,
      );
      if (picked == null || !mounted) return;
      _custom = picked;
    }
    _period = i;
    _hour = null;
    await _load();
  }

  /// Filter pencarian & metode; status dan jam diterapkan terpisah.
  List<Visit> get _base {
    final q = _query.trim().toLowerCase();
    return _visits
        .where((v) => '${v.name} ${v.code}'.toLowerCase().contains(q))
        .where((v) => _face == null || v.face == _face)
        .toList();
  }

  List<Visit> get _shown {
    int byDuration(Visit a, Visit b, int dir) {
      final x = a.duration, y = b.duration;
      if (x == null || y == null) {
        return x == y ? 0 : (x == null ? 1 : -1); // tanpa durasi di bawah
      }
      return x.compareTo(y) * dir;
    }

    return _base
        .where((v) => _state == null || v.state == _state)
        .where((v) => _hour == null || v.at.hour == _hour)
        .toList()
      ..sort((a, b) => switch (_sort) {
            0 => b.at.compareTo(a.at),
            1 => a.at.compareTo(b.at),
            2 => byDuration(a, b, -1),
            3 => byDuration(a, b, 1),
            _ => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          });
  }

  Widget _stat(String label, String state, List<Visit> base) {
    final selected = _state == state;
    final color = _stateColor(state);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: AppCard(
          padding: const EdgeInsets.symmetric(vertical: 12),
          color: selected ? color : Colors.white,
          onTap: () => setState(() => _state = selected ? null : state),
          child: Column(children: [
            Text('${base.where((v) => v.state == state).length}',
                style: AppText.heading(22, color: selected ? Colors.white : color)),
            Text(label,
                textAlign: TextAlign.center,
                style: AppText.body(11,
                    color: selected ? Colors.white : AppColors.muted)),
          ]),
        ),
      ),
    );
  }

  Widget _hourChart(List<Visit> base) {
    final count = <int, int>{};
    for (final v in base) {
      count[v.at.hour] = (count[v.at.hour] ?? 0) + 1;
    }
    final first = count.keys.fold(6, (a, b) => b < a ? b : a);
    final last = count.keys.fold(21, (a, b) => b > a ? b : a);
    final top = count.values.fold(1, (a, b) => b > a ? b : a);
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            _hour == null
                ? 'Jam datang (ketuk batang untuk menyaring)'
                : 'Masuk pukul $_hour.00 - $_hour.59 (ketuk lagi untuk batal)',
            style: AppText.body(11.5, color: AppColors.muted)),
        const SizedBox(height: 8),
        SizedBox(
          height: 62,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var h = first; h <= last; h++)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _hour = _hour == h ? null : h),
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Container(
                      height: 4 + 40 * (count[h] ?? 0) / top,
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      decoration: BoxDecoration(
                          color: _hour == h ? AppColors.navy : AppColors.teal,
                          borderRadius: BorderRadius.circular(4)),
                    ),
                    Text(h % 3 == 0 ? '$h' : '',
                        style: AppText.body(9, color: AppColors.muted)),
                  ]),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _visitCard(Visit v) {
    final color = _stateColor(v.state);
    final d = v.duration;
    Widget time(String label, String value) => Column(children: [
          Text(value, style: AppText.body(15, weight: FontWeight.w800)),
          Text(label, style: AppText.body(10, color: AppColors.muted)),
        ]);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        borderColor: v.state == 'inside' ? AppColors.teal : null,
        onTap: () => _detail(v),
        child: Column(children: [
          Row(children: [
            Expanded(
                child: Text(v.name,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(14, weight: FontWeight.w800))),
            Icon(v.face ? Icons.face : Icons.touch_app_outlined,
                size: 15, color: AppColors.muted),
            const SizedBox(width: 4),
            Text(v.code, style: AppText.body(11.5, color: AppColors.muted)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            time('Masuk', fmtTime(v.at)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Column(children: [
                  Text(
                      switch (v.state) {
                        'inside' => 'Sedang latihan · ${_dur(d!)}',
                        'done' => _dur(d!),
                        _ => 'Tidak checkout',
                      },
                      style: AppText.body(11, weight: FontWeight.w700, color: color)),
                  const SizedBox(height: 4),
                  Container(height: 3, color: color.withValues(alpha: 0.5)),
                ]),
              ),
            ),
            time('Keluar', v.out == null ? '--:--' : fmtTime(v.out!)),
          ]),
        ]),
      ),
    );
  }

  void _detail(Visit v) {
    final mine = _visits.where((x) => x.userId == v.userId).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    final done = mine.where((x) => x.out != null).toList();
    final total = done.fold(Duration.zero, (a, b) => a + b.duration!);

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(v.name, style: AppText.heading(18)),
            Text('${v.code} · ${mine.length} kunjungan pada periode ini',
                style: AppText.body(12, color: AppColors.muted)),
            if (done.isNotEmpty)
              Text(
                  'Total latihan ${_dur(total)} · rata-rata ${_dur(total ~/ done.length)}',
                  style: AppText.body(12, color: AppColors.tealDark)),
            const SizedBox(height: 12),
            for (final x in mine.take(7))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Icon(Icons.circle, size: 9, color: _stateColor(x.state)),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(fmtDate(x.at, 'EEE, d MMM'),
                          style: AppText.body(12.5))),
                  Text(
                      '${fmtTime(x.at)} - ${x.out == null ? '--:--' : fmtTime(x.out!)}',
                      style: AppText.body(12.5, weight: FontWeight.w700)),
                ]),
              ),
            const SizedBox(height: 12),
            if (mine.any((x) => x.state == 'inside')) ...[
              PrimaryButton('Catat keluar manual', icon: Icons.logout,
                  onPressed: () {
                Navigator.pop(sheet);
                _checkout(v.userId);
              }),
              const SizedBox(height: 8),
            ],
            PrimaryButton('Tampilkan hanya member ini', outlined: true,
                onPressed: () {
              Navigator.pop(sheet);
              setState(() {
                _query = v.code;
                _state = null;
                _hour = null;
              });
            }),
          ]),
        ),
      ),
    );
  }

  Future<void> _checkout(String userId) async {
    final app = context.read<AppState>();
    if (app.userById(userId) == null) await app.loadMemberDetail(userId);
    final u = app.userById(userId);
    final err = u == null
        ? 'Data member tidak ditemukan'
        : await app.adminCheckOut(u, manual: true);
    if (!mounted) return;
    toast(context, err ?? 'Checkout tercatat');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: _chipRow([
        _chip('Kunjungan', _tab == 0, () => setState(() => _tab = 0)),
        _chip('Aktivitas lain', _tab == 1, () => setState(() => _tab = 1)),
        _chip('Jarang datang', _tab == 2, () => setState(() => _tab = 2)),
      ]),
    );
    return Column(children: [
      tabs,
      Expanded(
          child: switch (_tab) {
        0 => _visitList(),
        1 => _otherList(),
        _ => const InactivePanel(),
      }),
    ]);
  }

  Widget _otherList() => FutureBuilder<List<LogEntry>>(
        future: _others,
        builder: (context, snap) {
          if (snap.hasError) return _empty('Gagal memuat: ${snap.error}');
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          if (snap.data!.isEmpty) return _empty('Belum ada aktivitas member');
          return ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              children: _grouped(snap.data!));
        },
      );

  Widget _visitList() {
    final base = _base;
    final shown = _shown;
    // Grafik mengikuti filter status, tetapi tidak filter jamnya sendiri.
    final forChart = base.where((v) => _state == null || v.state == _state).toList();
    final filtered =
        _query.isNotEmpty || _state != null || _face != null || _hour != null;

    final cards = <Widget>[];
    DateTime? day;
    for (final v in shown) {
      if (_sort < 2 && dateOnly(v.at) != day) {
        day = dateOnly(v.at);
        cards.add(_dayHeader(day));
      }
      cards.add(_visitCard(v));
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        _chipRow([
          for (var i = 0; i < _periods.length; i++)
            _chip(
                i == 4 && _period == 4
                    ? '${fmtDate(_custom!.start, 'd MMM')} - ${fmtDate(_custom!.end, 'd MMM')}'
                    : _periods[i],
                _period == i,
                () => _pickPeriod(i)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          _stat('Di dalam', 'inside', base),
          _stat('Selesai', 'done', base),
          _stat('Tanpa checkout', 'forgot', base),
        ]),
        const SizedBox(height: 10),
        _hourChart(forChart),
        const SizedBox(height: 10),
        SearchBox(
            key: ValueKey(_query.isEmpty),
            hint: _query.isEmpty ? 'Cari nama atau ID member' : _query,
            onChanged: (v) => setState(() => _query = v)),
        const SizedBox(height: 12),
        _chipRow([
          _chip('Semua metode', _face == null, () => setState(() => _face = null)),
          _chip('Wajah', _face == true, () => setState(() => _face = true)),
          _chip('Manual', _face == false, () => setState(() => _face = false)),
        ]),
        Row(children: [
          Expanded(
              child: Text('${shown.length} kunjungan',
                  style: AppText.body(12, weight: FontWeight.w800))),
          if (filtered)
            TextButton(
                onPressed: () => setState(() {
                      _query = '';
                      _state = null;
                      _face = null;
                      _hour = null;
                    }),
                child: const Text('Reset')),
          PopupMenuButton<int>(
            tooltip: 'Urutkan',
            onSelected: (i) => setState(() => _sort = i),
            itemBuilder: (_) => [
              for (var i = 0; i < _sorts.length; i++)
                CheckedPopupMenuItem(value: i, checked: _sort == i, child: Text(_sorts[i])),
            ],
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                const Icon(Icons.sort, size: 18),
                const SizedBox(width: 4),
                Text(_sorts[_sort], style: AppText.body(12)),
              ]),
            ),
          ),
          IconButton(tooltip: 'Muat ulang', onPressed: _load, icon: const Icon(Icons.refresh)),
        ]),
        if (_truncated)
          Text('Hanya 500 kunjungan terbaru. Persempit periodenya.',
              style: AppText.body(11.5, color: AppColors.danger)),
        if (_loading)
          const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()))
        else if (_error != null)
          _empty(_error!)
        else if (shown.isEmpty)
          _empty('Tidak ada kunjungan yang cocok')
        else
          ...cards,
      ],
    );
  }
}

// ------------------------------------------------------------ jarang datang
class InactivePanel extends StatefulWidget {
  const InactivePanel({super.key});
  @override
  State<InactivePanel> createState() => _InactivePanelState();
}

class _InactivePanelState extends State<InactivePanel> {
  int _days = 30;
  late Future<List<dynamic>> _future = _fetch();

  Future<List<dynamic>> _fetch() async {
    final res =
        await ApiClient.instance.get('/admin/reports?inactive_days=$_days');
    return res['inactive_members'] as List<dynamic>;
  }

  void _contact(AppUser u) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Hubungi ${u.name}', style: AppText.heading(19)),
            const SizedBox(height: 12),
            Text(u.phone.isEmpty ? 'Nomor HP belum diisi' : u.phone,
                style: AppText.heading(21)),
            Text(u.email, style: AppText.body(12.5, color: AppColors.muted)),
            const SizedBox(height: 16),
            PrimaryButton(
              'Salin nomor HP',
              icon: Icons.copy,
              onPressed: u.phone.isEmpty
                  ? null
                  : () {
                      Clipboard.setData(ClipboardData(text: u.phone));
                      Navigator.pop(sheet);
                      toast(context, 'Nomor disalin');
                    },
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text('Member berpaket aktif yang tidak datang selama:',
            style: AppText.body(12, color: AppColors.muted)),
        const SizedBox(height: 8),
        _chipRow([
          for (final d in const [7, 14, 30, 60])
            _chip(
                '$d hari',
                _days == d,
                () => setState(() {
                      _days = d;
                      _future = _fetch();
                    })),
        ]),
        const SizedBox(height: 8),
        FutureBuilder<List<dynamic>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()));
            }
            if (snap.hasError) return _empty('Gagal memuat: ${snap.error}');
            final items = snap.data!;
            if (items.isEmpty) return _empty('Semua member aktif rutin datang.');
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${items.length} member',
                  style: AppText.body(12, weight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final j in items) _row(j, app.userById('${j['id']}')),
            ]);
          },
        ),
      ],
    );
  }

  Widget _row(dynamic j, AppUser? u) {
    final days = (j['days'] as num).toInt();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${j['name']}',
                  style: AppText.body(13.5, weight: FontWeight.w800)),
              Text(
                  '${j['member_code']} · ${days >= 999 ? 'Belum pernah datang' : 'Terakhir datang $days hari lalu'}',
                  style: AppText.body(11.5, color: AppColors.muted)),
            ]),
          ),
          if (u != null)
            TextButton(
              onPressed: () => _contact(u),
              style: TextButton.styleFrom(
                  backgroundColor: AppColors.tealSoft,
                  foregroundColor: AppColors.tealDark),
              child: const Text('Hubungi'),
            ),
        ]),
      ),
    );
  }
}