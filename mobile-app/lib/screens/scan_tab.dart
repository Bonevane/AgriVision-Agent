import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../scan/scan_record.dart';
import '../scan/scan_service.dart';
import '../scan/scan_store.dart';
import 'scan_result_screen.dart';

/// Farmer home tab: take or pick a photo, and the list of past scans.
class ScanTab extends StatefulWidget {
  /// Null while the models and history are still loading.
  final ValueListenable<ScanService?> service;
  final ValueListenable<String?> loadError;

  const ScanTab({super.key, required this.service, required this.loadError});

  @override
  State<ScanTab> createState() => _ScanTabState();
}

class _ScanTabState extends State<ScanTab> {
  final _picker = ImagePicker();
  List<ScanRecord> _history = [];
  ScanStage? _stage;

  ScanStore? get _store => widget.service.value?.store;

  @override
  void initState() {
    super.initState();
    widget.service.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    widget.service.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    final store = _store;
    if (store == null) return;
    final list = await store.list();
    if (mounted) setState(() => _history = list);
  }

  Future<void> _scan(ImageSource source) async {
    final service = widget.service.value;
    if (service == null) return;
    final picked = await _picker.pickImage(source: source, maxWidth: 4000, maxHeight: 4000, imageQuality: 92);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();

    setState(() => _stage = ScanStage.checking);
    try {
      final record = await service.scan(bytes, onStage: (s) {
        if (mounted) setState(() => _stage = s);
      });
      if (!mounted) return;
      setState(() => _stage = null);
      if (record.kind == ScanKind.retake) {
        await _showRetake(record);
      } else {
        await _refresh();
        if (mounted) await _open(record);
      }
    } catch (e, st) {
      debugPrint('Scan failed: $e\n$st');
      if (!mounted) return;
      setState(() => _stage = null);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Scan failed: $e')));
    }
  }

  Future<void> _showRetake(ScanRecord r) {
    final notALeaf = r.classId == 'other__not_a_leaf';
    return showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.camera_alt_outlined),
        title: Text(notALeaf ? "This doesn't look like a crop leaf" : 'Not sure about this photo'),
        content: const Text('Please take another photo:\n\n'
            '•  one leaf, filling most of the picture\n'
            '•  in daylight, not in shade\n'
            '•  held still and in focus'),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _open(ScanRecord r) => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ScanResultScreen(
          record: r,
          rules: widget.service.value?.rules,
          logs: _store?.logs,
          onDelete: () async {
            await _store?.delete(r.id);
            await _refresh();
          },
          onContextChanged: (stage, variety) async {
            await _store?.updateContext(r.id, cropStage: stage, variety: variety);
            await _refresh();
          },
        ),
      ));

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ScanService?>(
      valueListenable: widget.service,
      builder: (context, service, _) {
        final ready = service != null && _stage == null;
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              sliver: SliverList.list(children: [
                ValueListenableBuilder<String?>(
                  valueListenable: widget.loadError,
                  builder: (_, err, _) => err == null
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text('Could not load the models: $err',
                              style: TextStyle(color: Theme.of(context).colorScheme.error)),
                        ),
                ),
                SizedBox(
                  height: 72,
                  child: FilledButton.icon(
                    onPressed: ready ? () => _scan(ImageSource.camera) : null,
                    icon: const Icon(Icons.camera_alt, size: 28),
                    label: const Text('Take photo of a leaf', style: TextStyle(fontSize: 18)),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 56,
                  child: OutlinedButton.icon(
                    onPressed: ready ? () => _scan(ImageSource.gallery) : null,
                    icon: const Icon(Icons.photo_library),
                    label: const Text('Choose from gallery'),
                  ),
                ),
                const SizedBox(height: 12),
                if (service == null && widget.loadError.value == null) const _Progress('Getting ready...'),
                if (_stage != null) _Progress(_stageText(_stage!)),
                const SizedBox(height: 12),
                Text('Past scans', style: Theme.of(context).textTheme.titleMedium),
              ]),
            ),
            if (_history.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No scans yet. Your scans are saved on this phone.'),
                ),
              )
            else
              SliverList.builder(
                itemCount: _history.length,
                itemBuilder: (_, i) => _HistoryTile(record: _history[i], onTap: () => _open(_history[i])),
              ),
          ],
        );
      },
    );
  }

  String _stageText(ScanStage s) => switch (s) {
        ScanStage.checking => 'Checking the photo...',
        ScanStage.measuringRust => 'Measuring the rust...',
        ScanStage.saving => 'Saving...',
        ScanStage.done => 'Done',
      };
}

class _Progress extends StatelessWidget {
  final String text;
  const _Progress(this.text);

  @override
  Widget build(BuildContext context) => Row(children: [
        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        const SizedBox(width: 12),
        Expanded(child: Text(text)),
      ]);
}

class _HistoryTile extends StatelessWidget {
  final ScanRecord record;
  final VoidCallback onTap;
  const _HistoryTile({required this.record, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = record;
    final isRust = r.kind == ScanKind.rust;
    final title = isRust && (r.rustPercent ?? 0) == 0 ? 'No stripe rust found' : r.labelEn;
    final d = r.createdAt;
    final subtitle = [
      '${d.day}/${d.month}/${d.year}',
      if (isRust) '${(r.rustPercent ?? 0).toStringAsFixed(1)}% rust',
      if (isRust && r.severityLevel != null) r.severityLevel!,
    ].join('  ·  ');
    return ListTile(
      onTap: onTap,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Image.file(File(r.photoPath), width: 56, height: 56, fit: BoxFit.cover, cacheWidth: 168,
            errorBuilder: (_, _, _) => const SizedBox(width: 56, height: 56, child: Icon(Icons.image))),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: isRust ? Icon(Icons.circle, size: 14, color: severityColor(r.severityLevel)) : null,
    );
  }
}
