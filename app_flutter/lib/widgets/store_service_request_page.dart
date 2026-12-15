import 'dart:async';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../services/maps_service.dart';
import '../services/store_service.dart';
import '../theme/app_appearance.dart';
import '../modules/media/media_selection_service.dart';
import '../modules/media/in_app_camera_page.dart';
import '../providers/location_provider.dart';
import 'osm_map.dart';
import 'address_autocomplete_field.dart';

class StoreServiceRequestPage extends StatefulWidget {
  const StoreServiceRequestPage({
    super.key,
    required this.storeService,
    required this.businessCategoryId,
    required this.businessCategoryName,
    required this.requestType,
    this.serviceCity,
    this.serviceNeighborhood,
    this.searchProfession = false,
    this.storeId,
    this.serviceId,
    this.tokenProvider,
  });

  final StoreService storeService;
  final String businessCategoryId;
  final String businessCategoryName;
  final String requestType;
  final String? serviceCity;
  final String? serviceNeighborhood;
  final bool searchProfession;
  final String? storeId;
  final String? serviceId;
  final TokenProvider? tokenProvider;

  @override
  State<StoreServiceRequestPage> createState() =>
      _StoreServiceRequestPageState();
}

class _StoreServiceRequestPageState extends State<StoreServiceRequestPage> {
  final _descriptionController = TextEditingController();
  final _cityController = TextEditingController();
  final _neighborhoodController = TextEditingController();
  final _serviceController = TextEditingController();
  final _addressController = TextEditingController();
  Timer? _serviceTimer;
  List<Map<String, dynamic>> _serviceSuggestions = [];
  final List<XFile> _attachments = [];
  final _mediaPicker = MediaSelectionService();
  Map<String, dynamic>? _selectedService;
  PlaceLocation? _serviceLocation;
  String? _selectedAddress;
  bool _submitting = false;
  final MapController _mapController = MapController();
  late final MapsService _mapsService;

  bool get _isEmergency => widget.requestType == 'EMERGENCY';

  @override
  void initState() {
    super.initState();
    _mapsService = MapsService(tokenProvider: widget.tokenProvider);
    _cityController.text = widget.serviceCity ?? '';
    _neighborhoodController.text = widget.serviceNeighborhood ?? '';
    if (widget.searchProfession) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _resolveCurrentLocation(),
      );
    }
  }

  @override
  void dispose() {
    _serviceTimer?.cancel();
    _descriptionController.dispose();
    _cityController.dispose();
    _neighborhoodController.dispose();
    _serviceController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _resolveCurrentLocation() async {
    final position = context.read<LocationProvider>().position;
    if (position == null || !mounted) return;
    final details = await _mapsService.reverseGeocodeDetails(
      position.latitude,
      position.longitude,
    );
    if (!mounted) return;
    setState(() {
      _serviceLocation = PlaceLocation(
        lat: position.latitude,
        lng: position.longitude,
        formattedAddress: details?.address ?? 'Localização atual',
      );
      _selectedAddress = details?.address ?? 'Localização atual';
      _addressController.text = _selectedAddress!;
    });
  }

  Future<void> _addAttachment() async {
    final source = await showModalBottomSheet<MediaSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Foto ou vídeo da galeria'),
              onTap: () => Navigator.pop(context, MediaSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Usar câmera'),
              onTap: () => Navigator.pop(context, MediaSource.camera),
            ),
          ],
        ),
      ),
    );
    if (!mounted || source == null) return;
    final file = source == MediaSource.camera
        ? await InAppCameraPage.capture(
            context,
            allowedModes: const {CameraCaptureMode.photo},
            imageQuality: 82,
            maxWidth: 1600,
          )
        : await _mediaPicker.pickImage(imageQuality: 82, maxWidth: 1600);
    if (file != null && mounted && _attachments.length < 6) {
      setState(() => _attachments.add(file));
    }
  }

  Future<void> _addAudio() async {
    if (_attachments.length >= 6) return;
    final result = await FilePicker.pickFiles(type: FileType.audio);
    if (result.isEmpty) return;
    final file = result.first;
    final path = file.path;
    if (path != null && path.isNotEmpty && mounted) {
      setState(() => _attachments.add(XFile(path)));
    }
  }

  void _searchServiceOfferings(String query) {
    _serviceTimer?.cancel();
    if (_selectedService != null) {
      setState(() => _selectedService = null);
    }
    if (query.trim().length < 2) {
      setState(() => _serviceSuggestions = []);
      return;
    }
    _serviceTimer = Timer(const Duration(milliseconds: 250), () async {
      try {
        final suggestions = await widget.storeService.searchServiceOfferings(
          query,
        );
        if (!mounted || _serviceController.text.trim() != query.trim()) return;
        setState(() => _serviceSuggestions = suggestions);
      } catch (error) {
        if (mounted) {
          _showMessage(error.toString().replaceFirst('Exception: ', ''));
        }
      }
    });
  }

  Future<void> _submit() async {
    final description = _descriptionController.text.trim();
    final location = widget.searchProfession
        ? _serviceLocation ??
              (context.read<LocationProvider>().position == null
                  ? null
                  : PlaceLocation(
                      lat: context.read<LocationProvider>().position!.latitude,
                      lng: context.read<LocationProvider>().position!.longitude,
                      formattedAddress: 'Localização atual',
                    ))
        : _serviceLocation;
    final serviceCity = widget.searchProfession
        ? 'Imperatriz'
        : _cityController.text.trim();
    if (description.length < 10) {
      _showMessage('Descreva o que precisa com pelo menos 10 caracteres.');
      return;
    }
    if (location == null ||
        (!widget.searchProfession && _selectedAddress == null)) {
      _showMessage(
        widget.searchProfession
            ? 'Ative a localização para enviar o pedido.'
            : 'Escolha o endereço do atendimento nas sugestões.',
      );
      return;
    }
    if (serviceCity.length < 2) {
      _showMessage('Informe a cidade do atendimento.');
      return;
    }
    if (widget.searchProfession && _selectedService == null) {
      _showMessage('Escolha o serviço para encontrar prestadores.');
      return;
    }

    setState(() => _submitting = true);
    try {
      final createdRequest = await widget.storeService
          .createStoreServiceRequest(
            requestType: widget.requestType,
            businessCategoryId: widget.searchProfession
                ? 'service_professional'
                : widget.businessCategoryId,
            description: description,
            serviceAddress: widget.searchProfession
                ? _selectedAddress ?? 'Localização atual'
                : _selectedAddress!,
            latitude: location.lat,
            longitude: location.lng,
            serviceCity: serviceCity,
            serviceNeighborhood: _neighborhoodController.text.trim(),
            professionCode: _selectedService?['professionCode'] as String?,
            serviceOfferingId: _selectedService?['id'] as String?,
            storeId: _selectedService == null ? widget.storeId : null,
            serviceId: widget.serviceId,
          );
      for (final attachment in _attachments) {
        final bytes = await attachment.readAsBytes();
        final name = attachment.name.toLowerCase();
        final mediaType =
            name.endsWith('.mp3') ||
                name.endsWith('.m4a') ||
                name.endsWith('.wav')
            ? 'AUDIO'
            : name.endsWith('.mp4') || name.endsWith('.mov')
            ? 'VIDEO'
            : 'IMAGE';
        final contentType = mediaType == 'AUDIO'
            ? 'audio/mpeg'
            : mediaType == 'VIDEO'
            ? 'video/mp4'
            : 'image/jpeg';
        await widget.storeService.uploadStoreServiceRequestMedia(
          requestId: createdRequest.id,
          mediaType: mediaType,
          contentType: contentType,
          bytes: bytes,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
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
    appBar: AppBar(
      title: Text(
        widget.searchProfession
            ? 'Pedir mão de obra'
            : _isEmergency
            ? 'Pedir atendimento urgente'
            : 'Pedir orçamento',
      ),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        children: [
          Text(
            widget.searchProfession
                ? 'Descreva o que você precisa. Encontraremos profissionais próximos pela sua localização, sem cobrança antecipada.'
                : _isEmergency
                ? 'Vamos avisar prestadores de ${widget.businessCategoryName} que atendem na cidade informada.'
                : 'Envie os detalhes para ${widget.businessCategoryName}. O pedido não gera cobrança antecipada.',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: AppAppearance.spacing20),
          if (widget.searchProfession) ...[
            AddressAutocompleteField(
              controller: _addressController,
              label: 'Local do serviço',
              hint: 'Digite ou confirme o endereço',
              addressOnly: true,
              tokenProvider: widget.tokenProvider,
              biasLat: context.read<LocationProvider>().position?.latitude,
              biasLng: context.read<LocationProvider>().position?.longitude,
              onPlaceSelected: (place) => setState(() {
                _serviceLocation = place;
                _selectedAddress = place.formattedAddress;
                _addressController.text = place.formattedAddress ?? '';
              }),
              onChanged: (_) {
                if (_serviceLocation != null) {
                  setState(() {
                    _serviceLocation = null;
                    _selectedAddress = null;
                  });
                }
              },
              onLocateOnMap: _resolveCurrentLocation,
              suffixIcon: IconButton(
                tooltip: 'Usar minha localização',
                onPressed: _resolveCurrentLocation,
                icon: const Icon(Icons.my_location_rounded),
              ),
            ),
            const SizedBox(height: AppAppearance.spacing12),
            if (widget.searchProfession) _locationMap(context),
            if (widget.searchProfession)
              const SizedBox(height: AppAppearance.spacing12),
            TextField(
              controller: _serviceController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Qual serviço você precisa?',
                hintText: 'Ex.: instalação de ar-condicionado',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: _searchServiceOfferings,
            ),
            if (_serviceSuggestions.isNotEmpty)
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final service in _serviceSuggestions.take(8))
                      ListTile(
                        title: Text('${service['title'] ?? ''}'),
                        subtitle: Text('${service['professionTitle'] ?? ''}'),
                        onTap: () => setState(() {
                          _selectedService = service;
                          _serviceSuggestions = [];
                          _serviceController.text = '${service['title'] ?? ''}';
                        }),
                      ),
                  ],
                ),
              ),
            if (_selectedService != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${_selectedService!['title'] ?? ''}'),
                subtitle: Text(
                  'Prestador: ${_selectedService!['professionTitle'] ?? ''}',
                ),
                trailing: IconButton(
                  tooltip: 'Trocar serviço',
                  onPressed: () => setState(() {
                    _selectedService = null;
                    _serviceController.clear();
                  }),
                  icon: const Icon(Icons.close),
                ),
              ),
            const SizedBox(height: AppAppearance.spacing16),
          ],
          if (!widget.searchProfession)
            AddressAutocompleteField(
              label: 'Endereço do atendimento',
              hint: 'Digite rua, número e cidade',
              addressOnly: true,
              tokenProvider: widget.tokenProvider,
              onPlaceSelected: (place) {
                setState(() {
                  _serviceLocation = place;
                  _selectedAddress = place.formattedAddress;
                });
              },
              onChanged: (_) {
                if (_serviceLocation != null) {
                  setState(() {
                    _serviceLocation = null;
                    _selectedAddress = null;
                  });
                }
              },
            ),
          if (!widget.searchProfession) ...[
            const SizedBox(height: AppAppearance.spacing12),
            TextField(
              controller: _cityController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Cidade do atendimento',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: AppAppearance.spacing12),
            TextField(
              controller: _neighborhoodController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Bairro (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: AppAppearance.spacing16),
          TextField(
            controller: _descriptionController,
            minLines: 4,
            maxLines: 8,
            maxLength: 2000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'O que você precisa?',
              hintText: 'Conte os detalhes para o prestador entender o pedido.',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
          if (widget.searchProfession) ...[
            const SizedBox(height: AppAppearance.spacing8),
            OutlinedButton.icon(
              onPressed: _attachments.length >= 6 ? null : _addAttachment,
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('Adicionar foto ou vídeo'),
            ),
            OutlinedButton.icon(
              onPressed: _attachments.length >= 6 ? null : _addAudio,
              icon: const Icon(Icons.mic_none_outlined),
              label: const Text('Adicionar áudio'),
            ),
            if (_attachments.isNotEmpty)
              SizedBox(
                height: 88,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _attachments.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final attachment = _attachments[index];
                    final isAudio = attachment.name.toLowerCase().endsWith(
                      '.mp3',
                    );
                    return Stack(
                      children: [
                        isAudio
                            ? const SizedBox.square(
                                dimension: 88,
                                child: Icon(Icons.audiotrack_rounded, size: 36),
                              )
                            : FutureBuilder(
                                future: attachment.readAsBytes(),
                                builder: (context, snapshot) => snapshot.hasData
                                    ? Image.memory(
                                        snapshot.data!,
                                        width: 88,
                                        height: 88,
                                        fit: BoxFit.cover,
                                      )
                                    : const SizedBox.square(
                                        dimension: 88,
                                        child: Icon(Icons.photo_outlined),
                                      ),
                              ),
                        Positioned(
                          right: 0,
                          top: 0,
                          child: IconButton(
                            onPressed: () =>
                                setState(() => _attachments.removeAt(index)),
                            icon: const Icon(Icons.close),
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ],
          const SizedBox(height: AppAppearance.spacing16),
          FilledButton.icon(
            onPressed: _submitting ? null : _submit,
            icon: _submitting
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send_rounded),
            label: Text(
              _submitting
                  ? 'Enviando...'
                  : widget.searchProfession
                  ? 'Enviar pedido'
                  : 'Enviar solicitação',
            ),
          ),
        ],
      ),
    ),
  );

  Widget _locationMap(BuildContext context) {
    final position = context.watch<LocationProvider>().position;
    if (position == null) {
      return Container(
        height: 150,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        ),
        child: const Text('Aguardando sua localização...'),
      );
    }
    final point = LatLng(position.latitude, position.longitude);
    return SizedBox(
      height: 180,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        child: OsmMap(
          controller: _mapController,
          initialCenter: point,
          initialZoom: 15,
          myLocationEnabled: true,
          myLocation: point,
          markers: [
            Marker(
              point: point,
              width: 44,
              height: 44,
              child: const Icon(
                Icons.location_pin,
                color: Colors.red,
                size: 40,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class StoreServiceRequestsPage extends StatefulWidget {
  const StoreServiceRequestsPage({
    super.key,
    required this.storeService,
    this.storeId,
  });

  final StoreService storeService;
  final String? storeId;

  bool get isProvider => storeId != null;

  @override
  State<StoreServiceRequestsPage> createState() =>
      _StoreServiceRequestsPageState();
}

class _StoreServiceRequestsPageState extends State<StoreServiceRequestsPage> {
  List<StoreServiceRequest> _requests = const [];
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
      final requests = widget.isProvider
          ? await widget.storeService.getManagedStoreServiceRequests(
              widget.storeId!,
            )
          : await widget.storeService.getCustomerStoreServiceRequests();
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

  Future<void> _cancel(StoreServiceRequest request) async {
    try {
      await widget.storeService.cancelCustomerStoreServiceRequest(request.id);
      await _load();
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _selectOffer(
    StoreServiceRequest request,
    StoreServiceRequestOffer offer,
  ) async {
    try {
      await widget.storeService.selectCustomerStoreServiceOffer(
        requestId: request.id,
        storeId: offer.storeId,
      );
      await _load();
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _openConversation(
    StoreServiceRequest request,
    String storeId,
  ) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => StoreServiceConversationPage(
          storeService: widget.storeService,
          requestId: request.id,
          storeId: storeId,
          provider: widget.isProvider,
        ),
      ),
    );
  }

  Future<void> _respond(
    StoreServiceRequest request,
    String decision, {
    int? quotedAmountCents,
  }) async {
    try {
      await widget.storeService.respondToStoreServiceRequest(
        storeId: widget.storeId!,
        requestId: request.id,
        decision: decision,
        quotedAmountCents: quotedAmountCents,
      );
      await _load();
    } catch (error) {
      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _quote(StoreServiceRequest request) async {
    final controller = TextEditingController();
    final amount = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Enviar orçamento'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Valor em reais',
            prefixText: 'R\$ ',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final value = double.tryParse(
                controller.text.trim().replaceAll(',', '.'),
              );
              if (value == null || !value.isFinite || value < 0) {
                _showMessage('Informe um valor válido para o orçamento.');
                return;
              }
              Navigator.pop(context, (value * 100).round());
            },
            child: const Text('Enviar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (amount == null || !mounted) return;
    await _respond(request, 'QUOTE', quotedAmountCents: amount);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.isProvider ? 'Pedidos de serviço' : 'Meus pedidos de serviço',
      ),
      actions: [
        IconButton(
          tooltip: 'Atualizar',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _RequestsMessage(message: _error!, onRetry: _load)
        : _requests.isEmpty
        ? const _RequestsMessage(
            message: 'Ainda não há solicitações de serviço.',
          )
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView.separated(
              padding: const EdgeInsets.all(AppAppearance.spacing16),
              itemCount: _requests.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(height: AppAppearance.spacing12),
              itemBuilder: (context, index) => _requestCard(_requests[index]),
            ),
          ),
  );

  Widget _requestCard(StoreServiceRequest request) {
    final isQuote = request.requestType == 'QUOTE';
    final actionable =
        widget.isProvider &&
        request.offerStatus == 'SENT' &&
        request.status == 'OPEN';
    final canCancel =
        !widget.isProvider &&
        (request.status == 'OPEN' || request.status == 'PENDING');
    final amount = request.quotedAmountCents;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    isQuote ? 'Pedido de orçamento' : 'Chamado urgente',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(_statusLabel(request.status)),
              ],
            ),
            const SizedBox(height: AppAppearance.spacing8),
            if (request.businessCategoryName != null)
              Text(request.businessCategoryName!),
            if (request.serviceOfferingTitle != null)
              Text('Serviço: ${request.serviceOfferingTitle}'),
            if (request.professionTitle != null)
              Text('Profissão: ${request.professionTitle}'),
            if (request.customerName != null)
              Text('Cliente: ${request.customerName}'),
            if (request.storeName != null) Text('Loja: ${request.storeName}'),
            if (request.assignedStoreName != null)
              Text('Prestador: ${request.assignedStoreName}'),
            const SizedBox(height: AppAppearance.spacing8),
            Text(request.description),
            const SizedBox(height: AppAppearance.spacing8),
            Text(
              request.serviceAddress,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (amount != null)
              Padding(
                padding: const EdgeInsets.only(top: AppAppearance.spacing8),
                child: Text(
                  'Orçamento: R\$ ${(amount / 100).toStringAsFixed(2)}',
                ),
              ),
            if (request.merchantNote != null)
              Padding(
                padding: const EdgeInsets.only(top: AppAppearance.spacing8),
                child: Text(request.merchantNote!),
              ),
            if (!widget.isProvider && request.offers.isNotEmpty) ...[
              const SizedBox(height: AppAppearance.spacing12),
              Text(
                'Propostas recebidas',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              for (final offer in request.offers)
                Card(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  child: Padding(
                    padding: const EdgeInsets.all(AppAppearance.spacing12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          offer.storeName,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        if (offer.quotedAmountCents != null)
                          Text(
                            'R\$ ${(offer.quotedAmountCents! / 100).toStringAsFixed(2)}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        if (offer.providerMessage != null)
                          Padding(
                            padding: const EdgeInsets.only(
                              top: AppAppearance.spacing4,
                            ),
                            child: Text(offer.providerMessage!),
                          ),
                        Wrap(
                          spacing: AppAppearance.spacing8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _openConversation(request, offer.storeId),
                              icon: const Icon(Icons.chat_bubble_outline),
                              label: const Text('Conversar'),
                            ),
                            if (request.status == 'OPEN' &&
                                offer.status == 'SENT' &&
                                offer.quotedAmountCents != null)
                              FilledButton(
                                onPressed: () => _selectOffer(request, offer),
                                child: const Text('Escolher profissional'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            if (actionable) ...[
              const SizedBox(height: AppAppearance.spacing12),
              Wrap(
                spacing: AppAppearance.spacing8,
                runSpacing: AppAppearance.spacing8,
                children: [
                  if (isQuote)
                    FilledButton(
                      onPressed: () => _quote(request),
                      child: Text(
                        request.quotedAmountCents == null
                            ? 'Enviar orçamento'
                            : 'Atualizar orçamento',
                      ),
                    )
                  else
                    FilledButton(
                      onPressed: () => _respond(request, 'ACCEPT'),
                      child: const Text('Aceitar chamado'),
                    ),
                  OutlinedButton(
                    onPressed: () => _respond(request, 'DECLINE'),
                    child: const Text('Recusar'),
                  ),
                ],
              ),
            ],
            if (canCancel)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _cancel(request),
                  child: const Text('Cancelar solicitação'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _statusLabel(String status) => switch (status) {
    'OPEN' => 'Aguardando',
    'PENDING' => 'Em análise',
    'ASSIGNED' => 'Prestador a caminho',
    'QUOTED' => 'Orçamento recebido',
    'ACCEPTED' => 'Aceito',
    'DECLINED' => 'Recusado',
    'COMPLETED' => 'Concluído',
    'CANCELLED' => 'Cancelado',
    'EXPIRED' => 'Expirado',
    _ => status,
  };
}

class _RequestsMessage extends StatelessWidget {
  const _RequestsMessage({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppAppearance.spacing24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: AppAppearance.spacing12),
            OutlinedButton(
              onPressed: onRetry,
              child: const Text('Tentar novamente'),
            ),
          ],
        ],
      ),
    ),
  );
}

class StoreServiceConversationPage extends StatefulWidget {
  const StoreServiceConversationPage({
    super.key,
    required this.storeService,
    required this.requestId,
    required this.storeId,
    required this.provider,
  });

  final StoreService storeService;
  final String requestId;
  final String storeId;
  final bool provider;

  @override
  State<StoreServiceConversationPage> createState() =>
      _StoreServiceConversationPageState();
}

class _StoreServiceConversationPageState
    extends State<StoreServiceConversationPage> {
  final _messageController = TextEditingController();
  List<Map<String, dynamic>> _messages = const [];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final messages = await widget.storeService.getStoreServiceRequestMessages(
        requestId: widget.requestId,
        storeId: widget.storeId,
        provider: widget.provider,
      );
      if (mounted) setState(() => _messages = messages);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    final message = _messageController.text.trim();
    if (message.isEmpty) return;
    setState(() => _sending = true);
    try {
      await widget.storeService.sendStoreServiceRequestMessage(
        requestId: widget.requestId,
        storeId: widget.storeId,
        message: message,
        provider: widget.provider,
      );
      _messageController.clear();
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Conversa sobre o serviço'),
      actions: [
        IconButton(
          tooltip: 'Atualizar mensagens',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: Column(
      children: [
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? _RequestsMessage(message: _error!, onRetry: _load)
              : _messages.isEmpty
              ? const _RequestsMessage(
                  message: 'Envie uma mensagem para iniciar a conversa.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(AppAppearance.spacing16),
                  itemCount: _messages.length,
                  itemBuilder: (context, index) {
                    final message = _messages[index];
                    return Align(
                      alignment: Alignment.centerLeft,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(
                            AppAppearance.spacing12,
                          ),
                          child: Text('${message['message'] ?? ''}'),
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(AppAppearance.spacing12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    maxLength: 2000,
                    minLines: 1,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      hintText: 'Escreva sua mensagem',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
