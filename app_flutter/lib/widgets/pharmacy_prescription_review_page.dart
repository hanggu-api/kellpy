import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/pharmacy_prescription_request.dart';
import '../services/store_service.dart';
import '../theme/app_appearance.dart';

class PharmacyPrescriptionReviewPage extends StatefulWidget {
  const PharmacyPrescriptionReviewPage({
    super.key,
    required this.storeService,
    required this.storeId,
  });

  final StoreService storeService;
  final String storeId;

  @override
  State<PharmacyPrescriptionReviewPage> createState() =>
      _PharmacyPrescriptionReviewPageState();
}

class _PharmacyPrescriptionReviewPageState
    extends State<PharmacyPrescriptionReviewPage> {
  List<PharmacyPrescriptionRequest> _requests = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final requests = await widget.storeService
          .getManagedPharmacyPrescriptions(widget.storeId);
      if (!mounted) return;
      setState(() {
        _requests = requests;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _open(PharmacyPrescriptionRequest request) async {
    final reviewed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _PharmacyPrescriptionDetailPage(
          storeService: widget.storeService,
          storeId: widget.storeId,
          request: request,
        ),
      ),
    );
    if (reviewed == true) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Receitas para revisar')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(AppAppearance.spacing20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: AppAppearance.spacing12),
                  OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Tentar novamente'),
                  ),
                ],
              ),
            ),
          )
        : RefreshIndicator(
            onRefresh: _load,
            child: _requests.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const [
                      SizedBox(height: AppAppearance.spacing56),
                      Icon(Icons.inbox_outlined, size: 40),
                      SizedBox(height: AppAppearance.spacing12),
                      Center(child: Text('Nenhuma receita para revisar.')),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(AppAppearance.spacing16),
                    itemCount: _requests.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppAppearance.spacing8),
                    itemBuilder: (context, index) {
                      final request = _requests[index];
                      return Card(
                        child: ListTile(
                          leading: Icon(
                            request.contentType == 'application/pdf'
                                ? Icons.picture_as_pdf_outlined
                                : Icons.receipt_long_outlined,
                          ),
                          title: Text(
                            request.status == 'REVIEWED'
                                ? 'Receita revisada'
                                : 'Nova receita para análise',
                          ),
                          subtitle: Text(
                            'Enviada em ${_dateLabel(request.createdAt)}',
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => _open(request),
                        ),
                      );
                    },
                  ),
          ),
  );

  String _dateLabel(String value) {
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return value;
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }
}

class _PharmacyPrescriptionDetailPage extends StatefulWidget {
  const _PharmacyPrescriptionDetailPage({
    required this.storeService,
    required this.storeId,
    required this.request,
  });

  final StoreService storeService;
  final String storeId;
  final PharmacyPrescriptionRequest request;

  @override
  State<_PharmacyPrescriptionDetailPage> createState() =>
      _PharmacyPrescriptionDetailPageState();
}

class _PharmacyPrescriptionDetailPageState
    extends State<_PharmacyPrescriptionDetailPage> {
  late final Future<Uint8List> _file;
  late final TextEditingController _noteController;
  bool _saving = false;
  String? _fileError;

  @override
  void initState() {
    super.initState();
    _file = widget.storeService.getManagedPharmacyPrescriptionFile(
      storeId: widget.storeId,
      requestId: widget.request.id,
    );
    _noteController = TextEditingController(
      text: widget.request.reviewNote ?? '',
    );
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _savePdf(Uint8List bytes) async {
    try {
      await FilePicker.saveFile(
        dialogTitle: 'Salvar receita para revisar',
        fileName: 'receita.pdf',
        bytes: bytes,
        mimeType: 'application/pdf',
      );
    } catch (error) {
      if (mounted) {
        setState(
          () => _fileError =
              'Não foi possível salvar o PDF: '
              '${error.toString().replaceFirst('Exception: ', '')}',
        );
      }
    }
  }

  Future<void> _markReviewed() async {
    setState(() => _saving = true);
    try {
      await widget.storeService.reviewPharmacyPrescription(
        storeId: widget.storeId,
        requestId: widget.request.id,
        note: _noteController.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Revisar receita')),
    body: SafeArea(
      child: FutureBuilder<Uint8List>(
        future: _file,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppAppearance.spacing20),
                child: Text(
                  snapshot.error.toString().replaceFirst('Exception: ', ''),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final bytes = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.all(AppAppearance.spacing16),
            children: [
              if (widget.request.contentType == 'application/pdf')
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppAppearance.spacing16),
                    child: Column(
                      children: [
                        const Icon(Icons.picture_as_pdf_outlined, size: 48),
                        const SizedBox(height: AppAppearance.spacing8),
                        const Text(
                          'O arquivo PDF está protegido e disponível somente para a equipe autorizada.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppAppearance.spacing12),
                        OutlinedButton.icon(
                          onPressed: () => _savePdf(bytes),
                          icon: const Icon(Icons.download_outlined),
                          label: const Text('Salvar PDF para abrir'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ClipRRect(
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusMedium,
                  ),
                  child: InteractiveViewer(
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Center(
                        child: Text('Não foi possível exibir esta imagem.'),
                      ),
                    ),
                  ),
                ),
              if (_fileError != null) ...[
                const SizedBox(height: AppAppearance.spacing8),
                Text(
                  _fileError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: AppAppearance.spacing20),
              TextField(
                controller: _noteController,
                minLines: 2,
                maxLines: 4,
                maxLength: 1000,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Observação para o cliente (opcional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: AppAppearance.spacing8),
              FilledButton.icon(
                onPressed: _saving ? null : _markReviewed,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_rounded),
                label: Text(_saving ? 'Salvando...' : 'Marcar como revisada'),
              ),
            ],
          );
        },
      ),
    ),
  );
}
