import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../models/home_layout.dart';
import '../services/form_draft_storage.dart';
import '../services/layout_service.dart';
import '../utils/app_logger.dart';
import 'block_renderer.dart';

typedef ScreenAction = Future<void> Function(Map<String, dynamic> values);

/// Loads a registered screen layout and composes its blocks around native,
/// screen-owned widgets and callbacks.
class ScreenLayoutBody extends StatefulWidget {
  const ScreenLayoutBody({
    super.key,
    required this.screenKey,
    required this.tokenProvider,
    required this.child,
    this.client,
    this.actions = const {},
    this.controllers = const {},
    this.validators = const {},
    this.builders = const {},
    this.hiddenFields = const {},
    this.isAvailable = false,
    this.renderScreenTitle = true,
    this.expandNativeContent = true,
    this.requireDatabaseLayout,
    this.useChildWhenUnconfigured = false,
    this.onLayoutLoaded,
  });

  final String screenKey;
  final String? Function() tokenProvider;
  final Widget child;
  final http.Client? client;
  final Map<String, ScreenAction> actions;
  final Map<String, TextEditingController> controllers;
  final Map<String, String? Function(String?)> validators;
  final Map<String, BlockBuilder> builders;
  final Set<String> hiddenFields;
  final bool isAvailable;
  final bool renderScreenTitle;
  final bool expandNativeContent;
  final bool? requireDatabaseLayout;
  final bool useChildWhenUnconfigured;
  final ValueChanged<HomeLayout>? onLayoutLoaded;

  @override
  State<ScreenLayoutBody> createState() => _ScreenLayoutBodyState();
}

class _ScreenLayoutBodyState extends State<ScreenLayoutBody> {
  late final LayoutService _layouts;
  late Future<HomeLayout> _layout;
  final _formKey = GlobalKey<FormState>();
  final Map<String, String?> _values = {};
  final Map<String, TextEditingController> _generatedControllers = {};
  bool _actionBusy = false;

  bool get _requiresDatabaseLayout =>
      widget.requireDatabaseLayout ?? ApiConfig.requireDatabaseLayouts;

  @override
  void initState() {
    super.initState();
    _layouts = LayoutService(
      widget.client ?? http.Client(),
      tokenProvider: widget.tokenProvider,
    );
    _layout = _loadLayout();
  }

  Future<HomeLayout> _loadLayout() async {
    final layout = await _layouts.loadScreen(widget.screenKey);
    final savedDrafts = await FormDraftStorage.readScreen(widget.screenKey);
    if (mounted) {
      widget.onLayoutLoaded?.call(layout);
      if (savedDrafts.isNotEmpty) {
        setState(() {
          _values.addAll(savedDrafts);
        });
      }
    }
    return layout;
  }

  @override
  void didUpdateWidget(covariant ScreenLayoutBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.screenKey != widget.screenKey) {
      _values.clear();
      for (final controller in _generatedControllers.values) {
        controller.dispose();
      }
      _generatedControllers.clear();
      _layout = _loadLayout();
    }
  }

  void _persistDraft(String fieldName, String value) {
    _values[fieldName] = value;
    unawaited(FormDraftStorage.save(widget.screenKey, fieldName, value));
  }

  @override
  void dispose() {
    for (final controller in _generatedControllers.values) {
      controller.dispose();
    }
    _layouts.dispose();
    super.dispose();
  }

  Map<String, BlockBuilder> get _blockBuilders => {
    'native_content': (_, _) => widget.expandNativeContent
        ? Expanded(child: widget.child)
        : widget.child,
    'screen_title': (_, block) => widget.renderScreenTitle
        ? Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              block.title ?? block.textOr(widget.screenKey, 'text'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          )
        : const SizedBox.shrink(),
    'text_block': LayoutBlocks.text,
    'banner': LayoutBlocks.banner,
    'list_row': LayoutBlocks.listRow,
    'spacer': (_, block) => LayoutBlocks.spacer(block),
    'divider': LayoutBlocks.divider,
    'field': (_, block) => _field(block),
    'select': (_, block) => _select(block),
    'action_button': (_, block) => _actionButton(block),
    ...widget.builders,
  };

  Widget _field(LayoutBlock block) {
    final name = block.props['name'];
    if (name is! String || name.isEmpty || widget.hiddenFields.contains(name)) {
      return const SizedBox.shrink();
    }
    final initialValue =
        _values[name] ??
        (block.props['defaultValue'] is String ? block.props['defaultValue'] as String : '');
    final controller =
        widget.controllers[name] ??
        _generatedControllers.putIfAbsent(
          name,
          () => TextEditingController(text: initialValue),
        );
    if (controller.text != initialValue && initialValue.isNotEmpty) {
      controller.text = initialValue;
      controller.selection = TextSelection.collapsed(offset: controller.text.length);
    }
    return TextFormField(
      controller: controller,
      maxLength: (block.props['maxLength'] as num?)?.toInt(),
      maxLines: (block.props['maxLines'] as num?)?.toInt() ?? 1,
      obscureText: block.props['obscureText'] == true,
      keyboardType: LayoutBlocks.keyboardOf(block),
      textCapitalization: LayoutBlocks.capitalizationOf(block),
      onChanged: (value) => _persistDraft(name, value),
      decoration: InputDecoration(
        labelText: block.textOr('', 'label'),
        helperText: block.props['helper'] as String?,
      ),
      validator:
          widget.validators[name] ??
          (value) =>
              block.props['required'] == true && (value?.trim().isEmpty ?? true)
              ? block.textOr('Campo obrigatório', 'error')
              : null,
    );
  }

  Widget _select(LayoutBlock block) {
    final name = block.props['name'];
    if (name is! String || widget.hiddenFields.contains(name)) {
      return const SizedBox.shrink();
    }
    final options = RideOption.listFrom(block.props, 'options');
    if (options.isEmpty) return const SizedBox.shrink();
    final enabledOptions = options;
    if (enabledOptions.isEmpty) return const SizedBox.shrink();
    final configuredDefault = block.props['defaultValue'];
    final value =
        _values[name] ??
        (configuredDefault is String ? configuredDefault : null);
    return DropdownButtonFormField<String>(
      initialValue: enabledOptions.any((option) => option.key == value)
          ? value
          : null,
      decoration: InputDecoration(labelText: block.textOr('', 'label')),
      items: [
        for (final option in enabledOptions)
          DropdownMenuItem(value: option.key, child: Text(option.label)),
      ],
      onChanged: (next) {
        if (next == null) return;
        setState(() {
          _values[name] = next;
          if (_generatedControllers[name] case final controller?) {
            controller.text = next;
          }
        });
        unawaited(FormDraftStorage.save(widget.screenKey, name, next));
      },
      validator: (selected) =>
          selected == null && block.props['required'] == true
          ? block.textOr('Selecione uma opção', 'error')
          : null,
    );
  }

  Widget _actionButton(LayoutBlock block) {
    final actionId = block.props['actionId'] ?? block.props['action'];
    final handler = actionId is String ? widget.actions[actionId] : null;
    return FilledButton(
      onPressed: handler == null || _actionBusy
          ? null
          : () async {
              if (!_formKey.currentState!.validate()) return;
              setState(() => _actionBusy = true);
              try {
                final values = <String, dynamic>{
                  ..._values,
                  for (final entry in widget.controllers.entries)
                    entry.key: entry.value.text,
                  for (final entry in _generatedControllers.entries)
                    entry.key: entry.value.text,
                };
                await handler(Map.unmodifiable(values));
              } catch (error) {
                AppLogger.warn(
                  'ScreenLayoutBody',
                  'Ação $actionId falhou: $error',
                );
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        error.toString().replaceFirst('Exception: ', ''),
                      ),
                    ),
                  );
                }
              } finally {
                if (mounted) setState(() => _actionBusy = false);
              }
            },
      child: Text(
        _actionBusy
            ? block.textOr('Aguarde…', 'labelSaving')
            : block.textOr('Continuar', 'label'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<HomeLayout>(
    future: _layout,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError ||
          snapshot.data == null ||
          (_requiresDatabaseLayout &&
            (snapshot.data!.source != 'db' ||
              snapshot.data!.blocks.isEmpty)) ||
          (snapshot.data!.blocks.isEmpty &&
            !_requiresDatabaseLayout &&
            !(widget.useChildWhenUnconfigured &&
              snapshot.data!.source == 'none'))) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Esta tela não está configurada para a versão atual.'),
              TextButton(
                onPressed: () => setState(
                  () => _layout = _layouts.loadScreen(widget.screenKey),
                ),
                child: const Text('Tentar novamente'),
              ),
            ],
          ),
        );
      }
      if (snapshot.data!.blocks.isEmpty && !_requiresDatabaseLayout) {
        return widget.child;
      }
      return Form(
        key: _formKey,
        child: BlockRenderer(
          layout: snapshot.data!,
          builders: _blockBuilders,
          isAvailable: widget.isAvailable,
        ),
      );
    },
  );
}
