import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

enum _StoryFontPreset { classic, serif, typewriter, italic }

extension on _StoryFontPreset {
  String get label => switch (this) {
    _StoryFontPreset.classic => 'Clássica',
    _StoryFontPreset.serif => 'Serifa',
    _StoryFontPreset.typewriter => 'Máquina',
    _StoryFontPreset.italic => 'Itálica',
  };

  String? get family => switch (this) {
    _StoryFontPreset.classic || _StoryFontPreset.italic => null,
    _StoryFontPreset.serif => 'serif',
    _StoryFontPreset.typewriter => 'monospace',
  };

  FontStyle get style =>
      this == _StoryFontPreset.italic ? FontStyle.italic : FontStyle.normal;
}

enum _StoryTextEffect { plain, shadow, background }

Future<XFile> composeDriverStoryImage({
  required Uint8List imageBytes,
  required String text,
  required TextStyle textStyle,
  required Offset textPosition,
  required bool textHasBackground,
  void Function(String status)? onProgress,
}) async {
  const canvasSize = Size(1080, 1920);
  onProgress?.call('Decodificando foto...');
  final codec = await ui.instantiateImageCodec(imageBytes);
  ui.Image? source;
  ui.Image? result;
  try {
    source = (await codec.getNextFrame()).image;
    onProgress?.call('Compondo texto...');
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final sourceSize = Size(
      source.width.toDouble(),
      source.height.toDouble(),
    );
    final fitted = applyBoxFit(BoxFit.cover, sourceSize, canvasSize);
    final sourceRect = Alignment.center.inscribe(
      fitted.source,
      Offset.zero & sourceSize,
    );
    final destinationRect = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & canvasSize,
    );
    canvas.drawImageRect(
      source,
      sourceRect,
      destinationRect,
      Paint()..filterQuality = FilterQuality.high,
    );

    final trimmedText = text.trim();
    if (trimmedText.isNotEmpty) {
      final scale = canvasSize.width / 360;
      final painter = TextPainter(
        text: TextSpan(
          text: trimmedText,
          style: textStyle.copyWith(
            fontSize: (textStyle.fontSize ?? 38) * scale,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        maxLines: 9,
        ellipsis: '…',
      )..layout(maxWidth: canvasSize.width * 0.86);
      final textOffset = Offset(
        textPosition.dx * canvasSize.width - painter.width / 2,
        textPosition.dy * canvasSize.height - painter.height / 2,
      );
      if (textHasBackground) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            (textOffset & painter.size).inflate(14 * scale),
            Radius.circular(14 * scale),
          ),
          Paint()..color = const Color(0xB8000000),
        );
      }
      painter.paint(canvas, textOffset);
    }

    final picture = recorder.endRecording();
    onProgress?.call('Renderizando imagem...');
    result = await picture.toImage(
      canvasSize.width.toInt(),
      canvasSize.height.toInt(),
    );
    picture.dispose();
    onProgress?.call('Finalizando imagem...');
    final data = await result.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) {
      throw StateError('Não foi possível preparar a imagem do story.');
    }
    return XFile.fromData(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      name: 'driver-story.png',
      mimeType: 'image/png',
    );
  } finally {
    result?.dispose();
    source?.dispose();
    codec.dispose();
  }
}

class DriverStoryImageEditor extends StatefulWidget {
  const DriverStoryImageEditor({
    super.key,
    required this.image,
    required this.onPublish,
  });

  final XFile image;
  final Future<void> Function(XFile composedImage) onPublish;

  @override
  State<DriverStoryImageEditor> createState() => _DriverStoryImageEditorState();
}

class _DriverStoryImageEditorState extends State<DriverStoryImageEditor> {
  static const _textColors = [
    Colors.white,
    Color(0xFFFFD54F),
    Color(0xFFFF4F8B),
    Color(0xFF64B5F6),
    Color(0xFF69D99A),
    Colors.black,
  ];

  final TextEditingController _text = TextEditingController();
  late final Future<Uint8List> _imageBytes = widget.image.readAsBytes();
  _StoryFontPreset _font = _StoryFontPreset.classic;
  _StoryTextEffect _effect = _StoryTextEffect.shadow;
  Color _textColor = Colors.white;
  double _fontSize = 38;
  Offset _textPosition = const Offset(0.5, 0.5);
  bool _saving = false;
  String? _publishStatus;
  String? _error;

  @override
  void initState() {
    super.initState();
    _text.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _text.removeListener(_onTextChanged);
    _text.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  TextStyle get _previewTextStyle => TextStyle(
    color: _textColor,
    fontSize: _fontSize,
    fontFamily: _font.family,
    fontStyle: _font.style,
    fontWeight: FontWeight.w700,
    height: 1.15,
    shadows: _effect == _StoryTextEffect.shadow
        ? const [
            Shadow(color: Colors.black87, blurRadius: 8, offset: Offset(0, 2)),
          ]
        : null,
  );

  Future<void> _publish() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _publishStatus = 'Preparando imagem...';
      _error = null;
    });
    try {
      final bytes = await _imageBytes;
      final composedImage = await _composeImage(bytes);
      if (mounted) setState(() => _publishStatus = 'Enviando story...');
      await widget.onPublish(composedImage);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Não foi possível publicar o story: $error';
        });
      }
    }
  }

  Future<XFile> _composeImage(Uint8List bytes) async {
    return composeDriverStoryImage(
      imageBytes: bytes,
      text: _text.text,
      textStyle: _previewTextStyle.copyWith(fontSize: _fontSize),
      textPosition: _textPosition,
      textHasBackground: _effect == _StoryTextEffect.background,
      onProgress: (status) {
        if (mounted) setState(() => _publishStatus = status);
      },
    );
  }

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    backgroundColor: Colors.black,
    child: Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Editar story'),
        leading: IconButton(
          tooltip: 'Cancelar story',
          onPressed: _saving ? null : () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _publish,
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text(
                    'Publicar',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: FutureBuilder<Uint8List>(
        future: _imageBytes,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text(
                'Não foi possível abrir esta imagem.',
                style: TextStyle(color: Colors.white),
              ),
            );
          }
          final bytes = snapshot.data;
          if (bytes == null) {
            return const Center(
              child: CircularProgressIndicator(color: Colors.white),
            );
          }
          return Column(
            children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 9 / 16,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: LayoutBuilder(
                        builder: (context, constraints) => Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.memory(bytes, fit: BoxFit.cover),
                            Align(
                              alignment: Alignment(
                                _textPosition.dx * 2 - 1,
                                _textPosition.dy * 2 - 1,
                              ),
                              child: GestureDetector(
                                onPanUpdate: (details) {
                                  setState(() {
                                    _textPosition = Offset(
                                      (_textPosition.dx +
                                              details.delta.dx /
                                                  constraints.maxWidth)
                                          .clamp(0.05, 0.95),
                                      (_textPosition.dy +
                                              details.delta.dy /
                                                  constraints.maxHeight)
                                          .clamp(0.05, 0.95),
                                    );
                                  });
                                },
                                child: Container(
                                  constraints: BoxConstraints(
                                    maxWidth: constraints.maxWidth * 0.86,
                                    maxHeight: constraints.maxHeight * 0.72,
                                  ),
                                  padding:
                                      _effect == _StoryTextEffect.background
                                      ? const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        )
                                      : EdgeInsets.zero,
                                  decoration:
                                      _effect == _StoryTextEffect.background
                                      ? BoxDecoration(
                                          color: const Color(0xB8000000),
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        )
                                      : null,
                                  child: Text(
                                    _text.text.isEmpty
                                        ? 'Seu texto aparecerá aqui'
                                        : _text.text,
                                    textAlign: TextAlign.center,
                                    maxLines: 9,
                                    overflow: TextOverflow.ellipsis,
                                    style: _text.text.isEmpty
                                        ? _previewTextStyle.copyWith(
                                            color: Colors.white70,
                                          )
                                        : _previewTextStyle,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _buildTextTools(),
            ],
          );
        },
      ),
    ),
  );

  Widget _buildTextTools() => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _text,
            enabled: !_saving,
            maxLength: 280,
            maxLines: 2,
            style: const TextStyle(color: Colors.black),
            decoration: InputDecoration(
              hintText: 'Escreva no seu story...',
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Fonte',
            style: TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final font in _StoryFontPreset.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(font.label),
                      selected: _font == font,
                      onSelected: _saving
                          ? null
                          : (_) => setState(() => _font = font),
                    ),
                  ),
              ],
            ),
          ),
          Row(
            children: [
              const Text(
                'Tamanho',
                style: TextStyle(color: Colors.white, fontSize: 13),
              ),
              Expanded(
                child: Slider(
                  min: 24,
                  max: 58,
                  divisions: 17,
                  value: _fontSize,
                  label: '${_fontSize.round()}',
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _fontSize = value),
                ),
              ),
              const Text('Aa', style: TextStyle(color: Colors.white)),
            ],
          ),
          const Text(
            'Cor do texto',
            style: TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(
            height: 48,
            child: Row(
              children: [
                for (final color in _textColors)
                  IconButton(
                    tooltip: 'Cor do texto ${_colorName(color)}',
                    onPressed: _saving
                        ? null
                        : () => setState(() => _textColor = color),
                    icon: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _textColor == color
                              ? const Color(0xFF4B67CA)
                              : Colors.white54,
                          width: _textColor == color ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final effect in _StoryTextEffect.values)
                ChoiceChip(
                  label: Text(_effectName(effect)),
                  selected: _effect == effect,
                  onSelected: _saving
                      ? null
                      : (_) => setState(() => _effect = effect),
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: Color(0xFFFFA8A8))),
          ],
          if (_publishStatus != null) ...[
            const SizedBox(height: 8),
            Text(
              _publishStatus!,
              style: const TextStyle(color: Colors.white70),
            ),
          ],
        ],
      ),
    ),
  );

  String _colorName(Color color) => switch (color) {
    Colors.white => 'branca',
    const Color(0xFFFFD54F) => 'amarela',
    const Color(0xFFFF4F8B) => 'rosa',
    const Color(0xFF64B5F6) => 'azul',
    const Color(0xFF69D99A) => 'verde',
    Colors.black => 'preta',
    _ => 'selecionada',
  };

  String _effectName(_StoryTextEffect effect) => switch (effect) {
    _StoryTextEffect.plain => 'Simples',
    _StoryTextEffect.shadow => 'Sombra',
    _StoryTextEffect.background => 'Fundo',
  };
}
