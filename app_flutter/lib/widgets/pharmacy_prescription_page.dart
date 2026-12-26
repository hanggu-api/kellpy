import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/pharmacy_prescription_request.dart';
import '../services/store_service.dart';
import '../theme/app_appearance.dart';

class PharmacyPrescriptionPage extends StatefulWidget {
  const PharmacyPrescriptionPage({
    super.key,
    required this.storeService,
    required this.storeId,
    required this.storeName,
  });

  final StoreService storeService;
  final String storeId;
  final String storeName;

  @override
  State<PharmacyPrescriptionPage> createState() =>
      _PharmacyPrescriptionPageState();
}

class _PharmacyPrescriptionPageState extends State<PharmacyPrescriptionPage> {
  PlatformFile? _selectedFile;
  Uint8List? _selectedBytes;
  int _selectedSizeBytes = 0;
  List<PharmacyPrescriptionRequest> _requests = const [];
  bool _loadingRequests = true;
  bool _submitting = false;
  String? _requestError;

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  Future<void> _loadRequests() async {
    setState(() {
      _loadingRequests = true;
      _requestError = null;
    });
    try {
      final requests = await widget.storeService
          .getCustomerPharmacyPrescriptions();
      if (!mounted) return;
      setState(() {
        _requests = requests;
        _loadingRequests = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _requestError = error.toString().replaceFirst('Exception: ', '');
        _loadingRequests = false;
      });
    }
  }

  Future<void> _chooseFile() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
      );
      if (file == null || !mounted) return;
      final declaredSize = await file.length();
      if (declaredSize != null &&
          (declaredSize <= 0 || declaredSize > 10 * 1024 * 1024)) {
        _showMessage('O arquivo deve ter entre 1 byte e 10 MB.');
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
        _showMessage('O arquivo deve ter entre 1 byte e 10 MB.');
        return;
      }
      setState(() {
        _selectedFile = file;
        _selectedBytes = bytes;
        _selectedSizeBytes = declaredSize ?? bytes.length;
      });
    } catch (error) {
      if (mounted) {
        _showMessage(error.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  String? _contentType(PlatformFile? file) {
    switch (file?.extension?.toLowerCase()) {
      case 'pdf':
        return 'application/pdf';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return null;
    }
  }

  Future<void> _submit() async {
    final file = _selectedFile;
    final bytes = _selectedBytes;
    final contentType = _contentType(file);
    if (file == null || bytes == null || contentType == null) {
      _showMessage('Escolha uma foto ou PDF antes de enviar.');
      return;
    }
    setState(() => _submitting = true);
    try {
      await widget.storeService.submitPharmacyPrescription(
        storeId: widget.storeId,
        contentType: contentType,
        bytes: bytes,
      );
      if (!mounted) return;
      setState(() {
        _selectedFile = null;
        _selectedBytes = null;
        _selectedSizeBytes = 0;
      });
      _showMessage('Receita enviada para ${widget.storeName}.');
      await _loadRequests();
    } catch (error) {
      if (mounted) {
        _showMessage(error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Enviar receita')),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: _loadRequests,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppAppearance.spacing16),
          children: [
            Text(
              'Envie uma foto ou PDF para ${widget.storeName}. '
              'A equipe da farmácia fará a análise manual.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: AppAppearance.spacing8),
            Text(
              'O arquivo fica privado e só pode ser acessado por você e pela equipe autorizada desta farmácia. '
              'O aplicativo não interpreta a receita.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppAppearance.freshBuyerMuted,
              ),
            ),
            const SizedBox(height: AppAppearance.spacing20),
            OutlinedButton.icon(
              onPressed: _submitting ? null : _chooseFile,
              icon: const Icon(Icons.attach_file_rounded),
              label: Text(
                _selectedFile == null
                    ? 'Escolher foto ou PDF'
                    : 'Trocar arquivo',
              ),
            ),
            if (_selectedFile case final file?) ...[
              const SizedBox(height: AppAppearance.spacing8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  _contentType(file) == 'application/pdf'
                      ? Icons.picture_as_pdf_outlined
                      : Icons.image_outlined,
                ),
                title: Text(
                  file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text('${(_selectedSizeBytes / 1024).ceil()} KB'),
                trailing: IconButton(
                  tooltip: 'Remover arquivo',
                  onPressed: _submitting
                      ? null
                      : () => setState(() {
                          _selectedFile = null;
                          _selectedBytes = null;
                          _selectedSizeBytes = 0;
                        }),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ],
            const SizedBox(height: AppAppearance.spacing8),
            FilledButton.icon(
              onPressed: _submitting || _selectedFile == null ? null : _submit,
              icon: _submitting
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.lock_outline_rounded),
              label: Text(_submitting ? 'Enviando...' : 'Enviar com segurança'),
            ),
            const SizedBox(height: AppAppearance.spacing28),
            Text(
              'Solicitações enviadas',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppAppearance.spacing8),
            if (_loadingRequests)
              const Center(child: CircularProgressIndicator())
            else if (_requestError != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_requestError!),
                trailing: IconButton(
                  tooltip: 'Tentar novamente',
                  onPressed: _loadRequests,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              )
            else if (_requests.isEmpty)
              const ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Você ainda não enviou nenhuma receita.'),
              )
            else
              for (final request in _requests)
                _PrescriptionRequestTile(request: request),
          ],
        ),
      ),
    ),
  );
}

class _PrescriptionRequestTile extends StatelessWidget {
  const _PrescriptionRequestTile({required this.request});

  final PharmacyPrescriptionRequest request;

  @override
  Widget build(BuildContext context) {
    final storeName = request.storeName;
    return Card(
      child: ListTile(
        leading: Icon(
          request.contentType == 'application/pdf'
              ? Icons.picture_as_pdf_outlined
              : Icons.receipt_long_outlined,
        ),
        title: Text(storeName?.isNotEmpty == true ? storeName! : 'Farmácia'),
        subtitle: Text(
          '${request.status == 'REVIEWED' ? 'Revisada' : 'Aguardando análise'}'
          '${request.reviewNote?.isNotEmpty == true ? '\n${request.reviewNote}' : ''}',
        ),
        isThreeLine: request.reviewNote?.isNotEmpty == true,
        trailing: Text(_dateLabel(request.createdAt)),
      ),
    );
  }

  String _dateLabel(String value) {
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return '';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }
}
