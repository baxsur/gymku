import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../user/receipt_screen.dart';
import 'admin_common.dart';

Txn _sale(Map<String, dynamic> j) => Txn(
      id: '${j['code']}',
      planName: '${j['plan_name']}',
      method: '${j['method'] ?? '-'}',
      amount: (j['amount'] as num).toInt(),
      at: DateTime.parse('${j['paid_at'] ?? j['created_at']}').toLocal(),
      userId: '${j['user_id']}',
      memberName: '${j['member_name'] ?? '-'}',
      memberId: '${j['member_code'] ?? '-'}',
      basePrice: (j['base_price'] as num?)?.toInt(),
      discount: (j['discount'] as num?)?.toInt() ?? 0,
      promoLabel: j['promo_label'] as String?,
      periodStart: DateTime.tryParse('${j['period_start'] ?? ''}'),
      periodEnd: DateTime.tryParse('${j['period_end'] ?? ''}'),
      planDays: (j['plan_days'] as num?)?.toInt() ?? 0,
    );

Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: PillChip(label, selected: selected, onTap: onTap),
    );

Widget _chipRow(List<Widget> chips) => SingleChildScrollView(
    scrollDirection: Axis.horizontal, child: Row(children: chips));

Widget _saleRow(BuildContext context, Txn t) => InkWell(
      onTap: () => ReceiptScreen.open(context, t),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.memberName, style: AppText.body(13, weight: FontWeight.w700)),
              Text(
                  '${t.planName} · ${t.method} · ${fmtDate(t.at, 'd MMM')} ${fmtTime(t.at)}',
                  style: AppText.body(11.5, color: AppColors.muted)),
            ]),
          ),
          Text(rupiah(t.amount), style: AppText.body(13, weight: FontWeight.w800)),
          const Icon(Icons.chevron_right, size: 18, color: Colors.black38),
        ]),
      ),
    );

// ------------------------------------------------------------ halaman utama
class RevenueScreen extends StatefulWidget {
  const RevenueScreen({super.key});
  @override
  State<RevenueScreen> createState() => _RevenueScreenState();
}

class _RevenueScreenState extends State<RevenueScreen> {
  // 0 hari ini, 1 tujuh hari, 2 bulan ini, 3 pilih bulan, 4 pilih tanggal
  int _period = 2;
  DateTime _month = DateTime(today().year, today().month);
  DateTimeRange? _custom;

  List<Txn> _sales = [];
  int _revenue = 0, _count = 0, _prevRevenue = 0;
  int? _bar;
  bool _loading = true;
  String? _error;
  int _request = 0; // abaikan balasan lama

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// (awal, akhir, awal periode pembanding)
  (DateTime, DateTime, DateTime) get _range {
    final t = today();
    final tomorrow = DateTime(t.year, t.month, t.day + 1);
    DateTime shift(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);
    (DateTime, DateTime, DateTime) month(DateTime m) => (
          m,
          DateTime(m.year, m.month + 1),
          DateTime(m.year, m.month - 1),
        );
    switch (_period) {
      case 0:
        return (t, tomorrow, shift(t, -1));
      case 1:
        return (shift(t, -6), tomorrow, shift(t, -13));
      case 2:
        return month(DateTime(t.year, t.month));
      case 3:
        return month(_month);
      default:
        final from = _custom!.start;
        final to = shift(_custom!.end, 1);
        final days = (to.difference(from).inHours / 24).round();
        return (from, to, shift(from, -days));
    }
  }

  String get _periodLabel => switch (_period) {
        0 => 'Hari ini',
        1 => '7 hari terakhir',
        2 => fmtDate(today(), 'MMMM yyyy'),
        3 => fmtDate(_month, 'MMMM yyyy'),
        _ => '${fmtDate(_custom!.start, 'd MMM')} - ${fmtDate(_custom!.end, 'd MMM yyyy')}',
      };

  Future<void> _load() async {
    final id = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      _bar = null;
    });
    final (from, to, prev) = _range;
    String enc(DateTime d) => Uri.encodeQueryComponent(d.toUtc().toIso8601String());
    try {
      final res = await ApiClient.instance.get(
          '/admin/revenue?from=${enc(from)}&to=${enc(to)}&prev_from=${enc(prev)}');
      if (!mounted || id != _request) return;
      setState(() {
        _sales = [
          for (final j in res['items'] as List) _sale(j as Map<String, dynamic>)
        ];
        _revenue = (res['revenue'] as num).toInt();
        _count = (res['count'] as num).toInt();
        _prevRevenue = (res['prev_revenue'] as num).toInt();
        _loading = false;
      });
    } catch (e) {
      if (!mounted || id != _request) return;
      setState(() {
        _error = 'Gagal memuat laporan: $e';
        _loading = false;
      });
    }
  }

  Future<void> _select(int period) async {
    if (period == 3) {
      final now = today();
      final months = [for (var i = 0; i < 12; i++) DateTime(now.year, now.month - i)];
      final picked = await showDialog<DateTime>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Pilih bulan'),
          children: [
            for (final m in months)
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, m),
                  child: Text(fmtDate(m, 'MMMM yyyy'))),
          ],
        ),
      );
      if (picked == null || !mounted) return;
      _month = picked;
    } else if (period == 4) {
      final picked = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2024),
          lastDate: today(),
          initialDateRange: _custom);
      if (picked == null || !mounted) return;
      _custom = picked;
    }
    _period = period;
    await _load();
  }

  /// Pendapatan per hari, atau per bulan bila rentangnya lebih dari 62 hari.
  List<(String, int)> get _series {
    final (from, to, _) = _range;
    final byMonth = to.difference(from).inDays > 62;
    final out = <(String, int)>[];
    var d = from;
    while (d.isBefore(to)) {
      final next = byMonth
          ? DateTime(d.year, d.month + 1)
          : DateTime(d.year, d.month, d.day + 1);
      final sum = _sales
          .where((t) => !t.at.isBefore(d) && t.at.isBefore(next))
          .fold(0, (a, t) => a + t.amount);
      out.add((fmtDate(d, byMonth ? 'MMM yy' : 'd MMM'), sum));
      d = next;
    }
    return out;
  }

  Widget _chart() {
    final data = _series;
    if (data.length < 2) return const SizedBox.shrink();
    final top = data.fold(1, (a, e) => e.$2 > a ? e.$2 : a);
    final picked = _bar != null && _bar! < data.length ? data[_bar!] : null;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Grafik pendapatan', style: AppText.heading(16)),
          Text(
              picked == null
                  ? 'Ketuk batang untuk melihat nilainya'
                  : '${picked.$1}: ${rupiah(picked.$2)}',
              style: AppText.body(12, color: AppColors.tealDark)),
          const SizedBox(height: 10),
          SizedBox(
            height: 100,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < data.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _bar = i),
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        height: 4 + 90 * data[i].$2 / top,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(
                            color: _bar == i ? AppColors.navy : AppColors.teal,
                            borderRadius: BorderRadius.circular(5)),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(data.first.$1, style: AppText.body(10, color: AppColors.muted)),
            Text(data.last.$1, style: AppText.body(10, color: AppColors.muted)),
          ]),
        ]),
      ),
    );
  }

  Widget _perPlan() {
    final totals = <String, int>{};
    for (final t in _sales) {
      totals[t.planName] = (totals[t.planName] ?? 0) + t.amount;
    }
    if (totals.isEmpty) return const SizedBox.shrink();
    final sorted = totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Pendapatan per paket', style: AppText.heading(16)),
          for (final e in sorted) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Text(e.key, style: AppText.body(12.5))),
              Text(rupiah(e.value), style: AppText.body(12.5, weight: FontWeight.w800)),
            ]),
            const SizedBox(height: 4),
            LinearProgressIndicator(
                value: e.value / (sorted.first.value == 0 ? 1 : sorted.first.value),
                minHeight: 6,
                borderRadius: BorderRadius.circular(6),
                color: AppColors.teal,
                backgroundColor: AppColors.tealSoft),
          ],
        ]),
      ),
    );
  }

  Widget _stat(String label, String value) => Expanded(
        child: AppCard(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            Text(value, style: AppText.heading(16)),
            Text(label,
                textAlign: TextAlign.center,
                style: AppText.body(10.5, color: AppColors.muted)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final discount = _sales.fold(0, (a, t) => a + t.discount);
    const labels = ['Hari ini', '7 hari', 'Bulan ini', 'Pilih bulan', 'Pilih tanggal'];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        const AdminHeader('Laporan Pendapatan', subtitle: 'Transaksi dan pemasukan gym'),
        _chipRow([
          for (var i = 0; i < labels.length; i++)
            _chip(labels[i], _period == i, () => _select(i)),
        ]),
        const SizedBox(height: 10),
        if (_loading)
          const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()))
        else if (_error != null) ...[
          Text(_error!, style: AppText.body(13, color: AppColors.danger)),
          const SizedBox(height: 10),
          PrimaryButton('Coba lagi', onPressed: _load),
        ] else ...[
          AppCard(
            color: AppColors.navy,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Total pendapatan · $_periodLabel',
                  style: AppText.body(12, color: Colors.white70)),
              const SizedBox(height: 6),
              Text(rupiah(_revenue), style: AppText.heading(28, color: Colors.white)),
              Text('${pctChange(_revenue, _prevRevenue)} vs periode sebelumnya',
                  style: AppText.body(11.5, color: Colors.white70)),
            ]),
          ),
          const SizedBox(height: 10),
          Row(children: [
            _stat('Transaksi', '$_count'),
            const SizedBox(width: 8),
            _stat('Rata-rata', shortRupiah(_count == 0 ? 0 : _revenue ~/ _count)),
            const SizedBox(width: 8),
            _stat('Total diskon', shortRupiah(discount)),
          ]),
          _chart(),
          _perPlan(),
          const SizedBox(height: 12),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('Transaksi terbaru', style: AppText.heading(16))),
                TextButton(
                  onPressed: _sales.isEmpty
                      ? null
                      : () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => AllTransactionsScreen(
                              sales: _sales, period: _periodLabel))),
                  style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppColors.tealDark),
                  child: const Text('Lihat semua'),
                ),
              ]),
              if (_sales.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text('Belum ada transaksi pada periode ini.',
                      style: AppText.body(13, color: AppColors.muted)),
                ),
              for (final t in _sales.take(5)) _saleRow(context, t),
            ]),
          ),
        ],
      ],
    );
  }
}

// -------------------------------------------------------- semua transaksi
class AllTransactionsScreen extends StatefulWidget {
  const AllTransactionsScreen({super.key, required this.sales, required this.period});
  final List<Txn> sales;
  final String period;

  @override
  State<AllTransactionsScreen> createState() => _AllTransactionsScreenState();
}

class _AllTransactionsScreenState extends State<AllTransactionsScreen> {
  static const _sorts = [
    'Terbaru',
    'Terlama',
    'Nominal tertinggi',
    'Nominal terendah',
    'Nama A-Z',
  ];
  String _query = '';
  String? _plan;
  int _sort = 0;

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final plans = {for (final t in widget.sales) t.planName}.toList()..sort();
    final list = widget.sales
        .where((t) => _plan == null || t.planName == _plan)
        .where((t) => '${t.memberName} ${t.memberId} ${t.id}'.toLowerCase().contains(q))
        .toList()
      ..sort((a, b) => switch (_sort) {
            0 => b.at.compareTo(a.at),
            1 => a.at.compareTo(b.at),
            2 => b.amount.compareTo(a.amount),
            3 => a.amount.compareTo(b.amount),
            _ => a.memberName.toLowerCase().compareTo(b.memberName.toLowerCase()),
          });
    final total = list.fold(0, (a, t) => a + t.amount);

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(children: [
          AdminHeader('Semua Transaksi', subtitle: widget.period, showBack: true),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(children: [
              SearchBox(
                  hint: 'Cari nama, ID, atau kode transaksi',
                  onChanged: (v) => setState(() => _query = v)),
              const SizedBox(height: 8),
              _chipRow([
                _chip('Semua paket', _plan == null, () => setState(() => _plan = null)),
                for (final p in plans)
                  _chip(p, _plan == p, () => setState(() => _plan = p)),
              ]),
              Row(children: [
                Expanded(
                    child: Text('${list.length} transaksi · ${rupiah(total)}',
                        style: AppText.body(12, weight: FontWeight.w800))),
                PopupMenuButton<int>(
                  tooltip: 'Urutkan',
                  onSelected: (i) => setState(() => _sort = i),
                  itemBuilder: (_) => [
                    for (var i = 0; i < _sorts.length; i++)
                      CheckedPopupMenuItem(
                          value: i, checked: _sort == i, child: Text(_sorts[i])),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(children: [
                      const Icon(Icons.sort, size: 18),
                      const SizedBox(width: 4),
                      Text(_sorts[_sort], style: AppText.body(12)),
                    ]),
                  ),
                ),
              ]),
            ]),
          ),
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: Text('Tidak ada transaksi yang cocok',
                        style: AppText.body(13, color: AppColors.muted)))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    itemCount: list.length,
                    itemBuilder: (context, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AppCard(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                        child: _saleRow(context, list[i]),
                      ),
                    ),
                  ),
          ),
        ]),
      ),
    );
  }
}