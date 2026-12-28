import 'package:flutter/material.dart';
import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'admin_common.dart';

class AdminClassesScreen extends StatefulWidget {
  const AdminClassesScreen({super.key});
  @override
  State<AdminClassesScreen> createState() => _AdminClassesScreenState();
}

class _AdminClassesScreenState extends State<AdminClassesScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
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
      message: '${c['title']} (${c['booked_count']} booking) akan dihapus.',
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: _openForm,
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: Column(
          children: [
            const AdminHeader('Kelola Kelas', showBack: true),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                        children: [
                          if (_items.isEmpty)
                            const Center(child: Text('Belum ada kelas.')),
                          for (final c in _items)
                            Card(
                              child: ListTile(
                                title: Text('${c['title']}',
                                    style: AppText.body(14,
                                        weight: FontWeight.w700)),
                                subtitle: Text(
                                  '${fmtDate(DateTime.parse(c['starts_at'] as String).toLocal(), 'd MMM yyyy, HH.mm')}\n'
                                  '${c['coach']} · ${c['studio']} · ${c['booked_count']}/${c['capacity']}',
                                ),
                                isThreeLine: true,
                                onTap: () => _openForm(c),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => _delete(c),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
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
  late final _capacity = TextEditingController(text: '${widget.item?['capacity'] ?? 10}');
  late String _category = '${widget.item?['category'] ?? 'Yoga'}';
  late DateTime _start = widget.item == null
      ? today().add(const Duration(days: 1, hours: 7))
      : DateTime.parse(widget.item!['starts_at'] as String).toLocal();
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _studio.dispose();
    _coach.dispose();
    _capacity.dispose();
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
    setState(() => _start = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final body = {
      'title': _title.text.trim(),
      'studio': _studio.text.trim(),
      'coach': _coach.text.trim(),
      'category': _category,
      'capacity': int.tryParse(_capacity.text) ?? 0,
      'starts_at': _start.toUtc().toIso8601String(),
    };
    try {
      if (widget.item == null) {
        await ApiClient.instance.post('/admin/classes', body);
      } else {
        await ApiClient.instance.put('/admin/classes/${widget.item!['id']}', body);
      }
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      toast(context, e.message);
    }
  }

  Widget _field(String label, TextEditingController c, [TextInputType? type]) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          keyboardType: type,
          decoration: InputDecoration(
              labelText: label, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.item == null ? 'Tambah Kelas' : 'Ubah Kelas')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _field('Nama kelas', _title),
          _field('Studio', _studio),
          _field('Coach', _coach),
          _field('Kapasitas', _capacity, TextInputType.number),
          DropdownButtonFormField<String>(
            initialValue: _category,
            decoration: const InputDecoration(
                labelText: 'Kategori', border: OutlineInputBorder()),
            items: [
              for (final c in ['Yoga', 'HIIT', 'Zumba', 'Core'])
                DropdownMenuItem(value: c, child: Text(c)),
            ],
            onChanged: (v) => _category = v ?? _category,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(fmtDate(_start, 'd MMM yyyy, HH.mm')),
            trailing: const Icon(Icons.schedule),
            onTap: _pickTime,
          ),
          const SizedBox(height: 12),
          PrimaryButton(_saving ? 'Menyimpan...' : 'Simpan',
              onPressed: _saving ? null : _save),
        ],
      ),
    );
  }
}