import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'admin_common.dart';

const _categories = ['Yoga', 'HIIT', 'Zumba', 'Core'];
const _periods = ['Semua', 'Hari ini', '7 hari'];
const _sorts = [
  'Jadwal terdekat',
  'Jadwal terjauh',
  'Nama A–Z',
  'Booking terbanyak',
  'Slot tersisa terbanyak',
];

DateTime _startOf(Map<String, dynamic> c) =>
    DateTime.parse(c['starts_at'] as String).toLocal();
int _booked(Map<String, dynamic> c) => (c['booked_count'] as num).toInt();
int _capacity(Map<String, dynamic> c) => (c['capacity'] as num).toInt();

class AdminClassesScreen extends StatefulWidget {
  const AdminClassesScreen({super.key});
  @override
  State<AdminClassesScreen> createState() => _AdminClassesScreenState();
}

class _AdminClassesScreenState extends State<AdminClassesScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String _period = 'Semua';
  String _category = 'Semua';
  String _sort = _sorts.first;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await ApiClient.instance.get('/admin/classes');
      if (!mounted) return;
      _items = (res['items'] as List).cast<Map<String, dynamic>>();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
    if (mounted) setState(() => _loading = false);
  }

  List<Map<String, dynamic>> get _visible {
    final q = _search.text.trim().toLowerCase();
    final weekEnd = today().add(const Duration(days: 7));

    final list = _items.where((c) {
      final start = _startOf(c);
      final inPeriod = switch (_period) {
        'Hari ini' => dateOnly(start) == today(),
        '7 hari' => start.isBefore(weekEnd),
        _ => true,
      };
      final inCategory = _category == 'Semua' || c['category'] == _category;
      final text = '${c['title']} ${c['coach']} ${c['studio']}'.toLowerCase();
      return inPeriod && inCategory && text.contains(q);
    }).toList();

    list.sort((a, b) => switch (_sort) {
          'Jadwal terjauh' => _startOf(b).compareTo(_startOf(a)),
          'Nama A–Z' => '${a['title']}'
              .toLowerCase()
              .compareTo('${b['title']}'.toLowerCase()),
          'Booking terbanyak' => _booked(b).compareTo(_booked(a)),
          'Slot tersisa terbanyak' => (_capacity(b) - _booked(b))
              .compareTo(_capacity(a) - _booked(a)),
          _ => _startOf(a).compareTo(_startOf(b)),
        });
    return list;
  }

  Future<void> _openForm([Map<String, dynamic>? item]) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _ClassForm(item: item)),
    );
    await _load();
  }

  Future<void> _delete(Map<String, dynamic> c) async {
    final ok = await confirmSheet(
      context,
      title: 'Hapus kelas?',
      message: '${c['title']} (${_booked(c)} booking) akan dihapus.',
      confirmLabel: 'Ya, hapus',
      danger: true,
    );
    if (!ok) return;
    try {
      await ApiClient.instance.delete('/admin/classes/${c['id']}');
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
    await _load();
  }

  Widget _chips(
    List<String> labels,
    String selected,
    ValueChanged<String> onTap,
  ) =>
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final l in labels)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: PillChip(l,
                    selected: selected == l,
                    onTap: () => setState(() => onTap(l))),
              ),
          ],
        ),
      );

  Widget _card(Map<String, dynamic> c) {
    final start = _startOf(c);
    final full = _booked(c) >= _capacity(c);
    final done = start.isBefore(DateTime.now());

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        onTap: () => _openForm(c),
        child: Row(
          children: [
            Container(
              width: 58,
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.tealSoft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Text(fmtDate(start, 'd'),
                      style: AppText.heading(20, color: AppColors.tealDark)),
                  Text(fmtDate(start, 'MMM'),
                      style: AppText.body(11, color: AppColors.tealDark)),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${c['title']}', style: AppText.heading(16)),
                  Text(
                    '${fmtDate(start, 'HH.mm')} · ${c['coach']} · ${c['studio']}',
                    style: AppText.body(11.5, color: AppColors.muted),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      StatusChip('${c['category']}'),
                      StatusChip(
                        done
                            ? 'Selesai'
                            : '${_booked(c)}/${_capacity(c)} terisi',
                        bg: full || done ? AppColors.field : AppColors.tealSoft,
                        fg: full || done ? AppColors.ink : AppColors.tealDark,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, color: AppColors.danger),
              onPressed: () => _delete(c),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _visible;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              const AdminHeader('Kelola Kelas',
                  subtitle: 'Atur jadwal dan kapasitas', showBack: true),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Cari kelas, coach, atau studio',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _chips(_periods, _period, (v) => _period = v),
              const SizedBox(height: 8),
              _chips(['Semua', ..._categories], _category,
                  (v) => _category = v),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text('${list.length} kelas',
                        style: AppText.body(12, color: AppColors.muted)),
                  ),
                  PopupMenuButton<String>(
                    initialValue: _sort,
                    color: Colors.white,
                    onSelected: (v) => setState(() => _sort = v),
                    itemBuilder: (_) => [
                      for (final s in _sorts)
                        PopupMenuItem(value: s, child: Text(s)),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.swap_vert,
                              size: 18, color: AppColors.tealDark),
                          const SizedBox(width: 4),
                          Text(_sort,
                              style: AppText.body(12,
                                  weight: FontWeight.w700,
                                  color: AppColors.tealDark)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              PrimaryButton('Tambah Kelas',
                  icon: Icons.add, onPressed: _openForm),
              const SizedBox(height: 14),
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Center(
                    child: Text('Tidak ada kelas yang cocok.',
                        style: AppText.body(13, color: AppColors.muted)),
                  ),
                )
              else
                for (final c in list) _card(c),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClassForm extends StatefulWidget {
  const _ClassForm({this.item});
  final Map<String, dynamic>? item;
  @override
  State<_ClassForm> createState() => _ClassFormState();
}

class _ClassFormState extends State<_ClassForm> {
  late final _title = TextEditingController(text: '${widget.item?['title'] ?? ''}');
  late final _studio = TextEditingController(text: '${widget.item?['studio'] ?? ''}');
  late final _coach = TextEditingController(text: '${widget.item?['coach'] ?? ''}');
  late final _capacityText =
      TextEditingController(text: '${widget.item?['capacity'] ?? 10}');
  late DateTime _start = widget.item == null
      ? today().add(const Duration(days: 1, hours: 7))
      : _startOf(widget.item!);
  late final _when = TextEditingController(text: _format(_start));
  late String _category = '${widget.item?['category'] ?? 'Yoga'}';
  bool _saving = false;

  String _format(DateTime d) => fmtDate(d, 'EEE, d MMM yyyy · HH.mm');

  @override
  void dispose() {
    for (final c in [_title, _studio, _coach, _capacityText, _when]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickTime() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _start.isBefore(today()) ? today() : _start,
      firstDate: today(),
      lastDate: today().add(const Duration(days: 365)),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_start),
    );
    if (t == null || !mounted) return;
    setState(() {
      _start = DateTime(d.year, d.month, d.day, t.hour, t.minute);
      _when.text = _format(_start);
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final body = {
      'title': _title.text.trim(),
      'studio': _studio.text.trim(),
      'coach': _coach.text.trim(),
      'category': _category,
      'capacity': int.tryParse(_capacityText.text) ?? 0,
      'starts_at': _start.toUtc().toIso8601String(),
    };
    try {
      if (widget.item == null) {
        await ApiClient.instance.post('/admin/classes', body);
      } else {
        await ApiClient.instance
            .put('/admin/classes/${widget.item!['id']}', body);
      }
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 14);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            AdminHeader(widget.item == null ? 'Tambah Kelas' : 'Ubah Kelas',
                showBack: true),
            LabeledField(label: 'Nama kelas', controller: _title),
            gap,
            LabeledField(label: 'Coach', controller: _coach),
            gap,
            LabeledField(label: 'Studio', controller: _studio),
            gap,
            LabeledField(
                label: 'Kapasitas',
                controller: _capacityText,
                keyboard: TextInputType.number),
            gap,
            LabeledField(
              label: 'Jadwal',
              controller: _when,
              readOnly: true,
              onTap: _pickTime,
              suffix: const Icon(Icons.calendar_month_outlined),
            ),
            gap,
            Text('Kategori',
                style: AppText.body(12, color: AppColors.muted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in _categories)
                  PillChip(c,
                      selected: _category == c,
                      onTap: () => setState(() => _category = c)),
              ],
            ),
            const SizedBox(height: 24),
            PrimaryButton(_saving ? 'Menyimpan...' : 'Simpan',
                onPressed: _saving ? null : _save),
          ],
        ),
      ),
    );
  }
}