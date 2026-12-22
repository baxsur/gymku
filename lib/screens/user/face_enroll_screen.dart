import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/app_state.dart';
import '../../core/theme.dart';
import '../../widgets/camera_panel.dart';
import '../../widgets/common.dart';

/// Member mendaftarkan / memperbarui foto wajah untuk check-in.
class FaceEnrollScreen extends StatefulWidget {
  const FaceEnrollScreen({super.key});
  @override
  State<FaceEnrollScreen> createState() => _FaceEnrollScreenState();
}

class _FaceEnrollScreenState extends State<FaceEnrollScreen> {
  final _cam = CameraPanelController();
  static const _need = 3;
  static const _tips = [
    'Foto 1 dari 3: lihat lurus ke kamera.',
    'Foto 2 dari 3: tengok sedikit ke kiri.',
    'Foto 3 dari 3: tengok sedikit ke kanan.',
  ];
  final List<Uint8List> _shots = [];
  bool _ready = false;
  bool _busy = false;

  Future<void> _take() async {
    setState(() => _busy = true);
    Uint8List? b;
    try {
      b = await _cam.capture();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      toast(context, 'Gagal mengambil foto. Detail: $e');
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (b != null) _shots.add(b);
    });
    if (b == null) toast(context, 'Gagal mengambil foto. Coba lagi.');
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final err = await context.read<AppState>().enrollFace(List.of(_shots));
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      toast(context, err);
      return;
    }
    toast(context, 'Foto wajah tersimpan. Check-in tinggal scan wajah.');
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final has = context.watch<AppState>().currentUser?.hasFace ?? false;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          PageHeader(has ? 'Perbarui Foto Wajah' : 'Daftarkan Wajah'),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(
                _shots.length < _need
                    ? '${_tips[_shots.length]} Pastikan cahaya cukup dan wajah tidak tertutup.'
                    : 'Periksa 3 foto, lalu simpan.',
                textAlign: TextAlign.center,
                style: AppText.body(12.5, color: AppColors.muted)),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _shots.length < _need
                  ? CameraPanel(
                      controller: _cam,
                      label: 'Posisikan wajah di dalam bingkai',
                      onReadyChanged: (v) {
                        if (mounted) setState(() => _ready = v);
                      },
                    )
                  : Column(children: [
                      for (final s in _shots)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Image.memory(s, fit: BoxFit.cover, width: double.infinity),
                            ),
                          ),
                        ),
                    ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: _shots.length < _need
                ? PrimaryButton(_busy ? 'Mengambil...' : 'Ambil foto ${_shots.length + 1}',
                    icon: Icons.camera_alt_outlined,
                    color: AppColors.teal,
                    onPressed: (_ready && !_busy) ? _take : null)
                : Row(children: [
                    Expanded(
                        child: PrimaryButton('Ulangi',
                            outlined: true,
                            onPressed: _busy ? null : () => setState(_shots.clear))),
                    const SizedBox(width: 12),
                    Expanded(
                        child: PrimaryButton(_busy ? 'Menyimpan...' : 'Simpan',
                            color: AppColors.teal, onPressed: _busy ? null : _save)),
                  ]),
          ),
        ]),
      ),
    );
  }
}
