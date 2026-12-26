import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import 'in_app_camera_page.dart';
import 'media_selection_service.dart';

enum _AvatarAction { camera, gallery, remove }

Future<String?> selectProfileAvatar(
  BuildContext context, {
  required bool hasCurrentPhoto,
}) async {
  final action = await showModalBottomSheet<_AvatarAction>(
    context: context,
    useSafeArea: true,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Foto do perfil',
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Tirar foto'),
            onTap: () => Navigator.of(sheetContext).pop(_AvatarAction.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Escolher da galeria'),
            onTap: () => Navigator.of(sheetContext).pop(_AvatarAction.gallery),
          ),
          if (hasCurrentPhoto)
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Remover foto'),
              onTap: () => Navigator.of(sheetContext).pop(_AvatarAction.remove),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );

  if (action == null) return null;
  if (action == _AvatarAction.remove) return '';
  if (!context.mounted) return null;

  final file = await _pickAvatarImage(context, action);
  if (file == null || !context.mounted) return null;

  final bytes = await file.readAsBytes();
  if (!context.mounted) return null;
  if (bytes.isEmpty) {
    throw const FormatException('A imagem selecionada está vazia.');
  }

  final croppedBytes = await Navigator.of(context).push<Uint8List>(
    MaterialPageRoute(builder: (_) => ProfilePhotoCropPage(imageBytes: bytes)),
  );
  if (croppedBytes == null) return null;
  return 'data:image/jpeg;base64,${base64Encode(croppedBytes)}';
}

Future<XFile?> _pickAvatarImage(BuildContext context, _AvatarAction action) {
  if (action == _AvatarAction.camera) {
    return InAppCameraPage.capture(
      context,
      allowedModes: const {CameraCaptureMode.photo},
      imageQuality: 90,
      maxWidth: 1024,
      maxHeight: 1024,
    );
  }
  return MediaSelectionService().pickImage(
    imageQuality: 90,
    maxWidth: 1024,
    maxHeight: 1024,
  );
}

class ProfilePhotoCropPage extends StatefulWidget {
  const ProfilePhotoCropPage({super.key, required this.imageBytes});

  final Uint8List imageBytes;

  @override
  State<ProfilePhotoCropPage> createState() => _ProfilePhotoCropPageState();
}

class _ProfilePhotoCropPageState extends State<ProfilePhotoCropPage> {
  final _transformationController = TransformationController();
  late final Future<_PreparedPhoto> _preparedPhoto;
  double? _viewportSide;
  double? _displayedImageWidth;
  double? _displayedImageHeight;
  bool _initialTransformSet = false;
  bool _processing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final bytes = widget.imageBytes;
    _preparedPhoto = Isolate.run(() => _prepareAvatarImage(bytes));
  }

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  Future<void> _confirmCrop() async {
    if (_processing) return;
    setState(() {
      _processing = true;
      _error = null;
    });

    try {
      final photo = await _preparedPhoto;
      final side = _viewportSide;
      final imageWidth = _displayedImageWidth;
      final imageHeight = _displayedImageHeight;
      if (side == null || imageWidth == null || imageHeight == null) {
        throw StateError('A área de recorte não está pronta.');
      }

      final transform = _transformationController.value;
      final scale = transform.getMaxScaleOnAxis();
      if (!scale.isFinite || scale <= 0) {
        throw StateError('O recorte da foto não é válido.');
      }
      final translation = transform.getTranslation();
      final cropWidth = (side / scale * photo.width / imageWidth).round();
      final cropHeight = (side / scale * photo.height / imageHeight).round();
      final cropSide = math
          .min(cropWidth, cropHeight)
          .clamp(1, math.min(photo.width, photo.height))
          .toInt();
      final sourceX = (-translation.x / scale * photo.width / imageWidth)
          .round();
      final sourceY = (-translation.y / scale * photo.height / imageHeight)
          .round();
      final x = sourceX.clamp(0, photo.width - cropSide).toInt();
      final y = sourceY.clamp(0, photo.height - cropSide).toInt();
      final croppedBytes = await _encodeAvatarInBackground(
        photo.bytes,
        x,
        y,
        cropSide,
      );
      if (mounted) Navigator.of(context).pop(croppedBytes);
    } catch (_) {
      if (mounted) {
        setState(() {
          _processing = false;
          _error = 'Não foi possível preparar a foto. Tente novamente.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Ajustar foto'),
      leading: IconButton(
        tooltip: 'Cancelar edição da foto',
        onPressed: _processing ? null : () => Navigator.pop(context),
        icon: const Icon(Icons.close),
      ),
    ),
    body: FutureBuilder<_PreparedPhoto>(
      future: _preparedPhoto,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Não foi possível abrir esta imagem. Escolha outra foto.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final photo = snapshot.data;
        if (photo == null) {
          return const Center(child: CircularProgressIndicator());
        }

        return Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 16, 24, 8),
              child: Text(
                'Mova ou amplie a imagem para ajustar o recorte quadrado.',
                textAlign: TextAlign.center,
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final side = math.min(
                    360.0,
                    math.min(constraints.maxWidth, constraints.maxHeight),
                  );
                  final scale =
                      side / math.min(photo.width, photo.height).toDouble();
                  final imageWidth = photo.width * scale;
                  final imageHeight = photo.height * scale;
                  _viewportSide = side;
                  _displayedImageWidth = imageWidth;
                  _displayedImageHeight = imageHeight;
                  _setInitialTransform(side, imageWidth, imageHeight);

                  return Center(
                    child: SizedBox.square(
                      dimension: side,
                      child: Stack(
                        children: [
                          InteractiveViewer(
                            transformationController: _transformationController,
                            constrained: false,
                            minScale: 1,
                            maxScale: 4,
                            clipBehavior: Clip.hardEdge,
                            child: Image.memory(
                              photo.bytes,
                              width: imageWidth,
                              height: imageHeight,
                              fit: BoxFit.fill,
                              filterQuality: FilterQuality.medium,
                            ),
                          ),
                          Positioned.fill(
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: AppAppearance.paletteWhite,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _processing ? null : _confirmCrop,
                    child: _processing
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Usar foto'),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  void _setInitialTransform(
    double side,
    double imageWidth,
    double imageHeight,
  ) {
    if (_initialTransformSet) return;
    _initialTransformSet = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _transformationController.value = Matrix4.translationValues(
        (side - imageWidth) / 2,
        (side - imageHeight) / 2,
        0,
      );
    });
  }
}

typedef _PreparedPhoto = ({Uint8List bytes, int width, int height});

_PreparedPhoto _prepareAvatarImage(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('Não foi possível ler esta imagem.');
  }
  final oriented = img.bakeOrientation(decoded);
  return (
    bytes: Uint8List.fromList(img.encodeJpg(oriented, quality: 90)),
    width: oriented.width,
    height: oriented.height,
  );
}

Future<Uint8List> _encodeAvatarInBackground(
  Uint8List imageBytes,
  int x,
  int y,
  int side,
) => Isolate.run(() => _encodeSquareAvatar(imageBytes, x, y, side));

Uint8List _encodeSquareAvatar(Uint8List imageBytes, int x, int y, int side) {
  final decoded = img.decodeImage(imageBytes);
  if (decoded == null) {
    throw const FormatException('Não foi possível preparar a foto.');
  }
  final cropSide = math.min(side, math.min(decoded.width, decoded.height));
  final square = img.copyCrop(
    decoded,
    x: x.clamp(0, decoded.width - cropSide).toInt(),
    y: y.clamp(0, decoded.height - cropSide).toInt(),
    width: cropSide,
    height: cropSide,
  );
  final resized = img.copyResize(
    square,
    width: 512,
    height: 512,
    interpolation: img.Interpolation.average,
  );

  for (final quality in [88, 80, 72, 64, 56, 48]) {
    final encoded = img.encodeJpg(resized, quality: quality);
    if (encoded.length <= 512 * 1024) return Uint8List.fromList(encoded);
  }

  throw const FormatException(
    'Não foi possível reduzir a foto para o tamanho permitido.',
  );
}
