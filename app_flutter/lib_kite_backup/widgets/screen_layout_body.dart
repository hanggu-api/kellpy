import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_appearance.dart';
import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../models/home_layout.dart';
import '../services/form_draft_storage.dart';
import '../services/layout_service.dart';
import '../utils/app_logger.dart';
import 'block_renderer.dart';
import 'layout_document_renderer.dart';
import 'app_ui/app_page_content.dart';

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
    this.bindings = const {},
    this.inputFormatters = const {},
    this.validators = const {},
    this.builders = const {},
    this.nativeSlots = const {},
    this.states = const {},
    this.hiddenFields = const {},
    this.isAvailable = false,
    this.renderScreenTitle = true,
    this.expandNativeContent = true,
    this.applyPageGutter = true,
    this.requireDatabaseLayout,
    this.useChildWhenUnconfigured = false,
    this.useChildForConfiguredLayout = false,
    this.useChildForLegacyLayout = false,
    this.onLayoutLoaded,
    this.loadingWidget,
  });

  final String screenKey;
  final String? Function() tokenProvider;
  final Widget child;
  final http.Client? client;
  final Map<String, ScreenAction> actions;
  final Map<String, TextEditingController> controllers;
  final Map<String, dynamic> bindings;
  final Map<String, List<TextInputFormatter>> inputFormatters;
  final Map<String, String? Function(String?)> validators;
  final Map<String, BlockBuilder> builders;
  final Map<String, NativeLayoutSlotBuilder> nativeSlots;
  final Map<String, bool> states;
  final Set<String> hiddenFields;
  final bool isAvailable;
  final bool renderScreenTitle;
  final bool expandNativeContent;
  final bool applyPageGutter;
  final bool? requireDatabaseLayout;
  final bool useChildWhenUnconfigured;
  final bool useChildForConfiguredLayout;
  final bool useChildForLegacyLayout;
  final ValueChanged<HomeLayout>? onLayoutLoaded;
  final Widget? loadingWidget;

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

  Widget _pageContent(Widget child) =>
      widget.applyPageGutter ? AppPageContent(child: child) : child;

  @override
  void initState() {
    super.initState();
    _layouts = LayoutService(
      widget.client ?? http.Client(),
      tokenProvider: widget.tokenProvider,
      requireDatabaseLayouts: _requiresDatabaseLayout,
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
            padding: const EdgeInsets.only(bottom: AppAppearance.spacing12),
            child: Text(
              block.title ?? block.textOr(widget.screenKey, 'text'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          )
        : const SizedBox.shrink(),
    'text_block': (_, block) =>
        LayoutBlocks.text(context, block, text: _boundText(block, 'text')),
    'banner': LayoutBlocks.banner,
    'list_row': LayoutBlocks.listRow,
    'spacer': (_, block) => LayoutBlocks.spacer(block),
    'divider': LayoutBlocks.divider,
    'section': LayoutBlocks.section,
    'card': (_, block) =>
        LayoutBlocks.card(context, block, text: _boundText(block, 'text')),
    'key_value': (_, block) => LayoutBlocks.keyValue(
      context,
      block,
      value: _boundText(block, 'value'),
    ),
    'status_badge': (_, block) => LayoutBlocks.statusBadge(
      context,
      block,
      text: _boundText(block, 'text'),
    ),
    'field': (_, block) => _field(block),
    'select': (_, block) => _select(block),
    'action_button': (_, block) => _actionButton(block),
    ...widget.builders,
  };

  String? _boundText(LayoutBlock block, String fallbackKey) {
    final path = block.props['binding'];
    if (path is! String || path.isEmpty) return null;
    dynamic value = widget.bindings;
    for (final segment in path.split('.')) {
      if (value is! Map<String, dynamic> || !value.containsKey(segment)) {
        return null;
      }
      value = value[segment];
    }
    if (value is String || value is num || value is bool) {
      return value.toString();
    }
    return block.props[fallbackKey] is String
        ? block.props[fallbackKey] as String
        : null;
  }

  Widget _field(LayoutBlock block) {
    final name = block.props['name'];
    if (name is! String || name.isEmpty || widget.hiddenFields.contains(name)) {
      return const SizedBox.shrink();
    }
    final initialValue =
        _values[name] ??
        (block.props['defaultValue'] is String
            ? block.props['defaultValue'] as String
            : '');
    final controller =
        widget.controllers[name] ??
        _generatedControllers.putIfAbsent(
          name,
          () => TextEditingController(text: initialValue),
        );
    if (controller.text != initialValue && initialValue.isNotEmpty) {
      controller.text = initialValue;
      controller.selection = TextSelection.collapsed(
        offset: controller.text.length,
      );
    }
    return TextFormField(
      controller: controller,
      inputFormatters: widget.inputFormatters[name],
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
    final route = actionId is String ? _navigationRoutes[actionId] : null;
    final style = block.props['style'];
    final label = _actionLabel(block);
    final button = switch (style) {
      'outlined' => OutlinedButton(
        onPressed: _actionCallback(handler, actionId, route),
        child: Text(label),
      ),
      'text' => TextButton(
        onPressed: _actionCallback(handler, actionId, route),
        child: Text(label),
      ),
      _ => FilledButton(
        onPressed: _actionCallback(handler, actionId, route),
        child: Text(label),
      ),
    };
    return button;
  }

  String _actionLabel(LayoutBlock block) => _actionBusy
      ? block.textOr('Aguarde…', 'labelSaving')
      : block.textOr('Continuar', 'label');

  VoidCallback? _actionCallback(
    ScreenAction? handler,
    Object? actionId,
    String? route,
  ) {
    if ((handler == null && route == null) || _actionBusy) return null;
    return () async {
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
        if (handler != null) {
          await handler(Map.unmodifiable(values));
        } else {
          GoRouter.of(context).go(route!);
        }
      } catch (error) {
        AppLogger.warn('ScreenLayoutBody', 'Ação $actionId falhou: $error');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(error.toString().replaceFirst('Exception: ', '')),
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _actionBusy = false);
      }
    };
  }

  // Rotas são mapeadas no app, nunca aceitas diretamente do servidor.
  static const Map<String, String> _navigationRoutes = {
    'navigation.login': '/login',
    'navigation.register': '/register',
    'navigation.client.home': '/client/home',
    'navigation.client.profile': '/client/profile',
    'navigation.client.history': '/client/history',
    'navigation.client.notifications': '/client/notifications',
    'navigation.client.verification': '/client/verification',
    'navigation.client.food': '/client/food',
    'navigation.client.pharmacies': '/client/pharmacies',
    'navigation.provider.home': '/provider/home',
    'navigation.provider.wallet': '/provider/wallet',
    'navigation.provider.activity': '/provider/activity',
    'navigation.provider.settings': '/provider/settings',
    'navigation.provider.profile': '/provider/profile',
    'navigation.provider.verification': '/provider/verification',
  };

  @override
  Widget build(BuildContext context) {
    if (!ApiConfig.serverDrivenLayoutsEnabled) {
      return widget.child;
    }
    return FutureBuilder<HomeLayout>(
      future: _layout,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return widget.loadingWidget ??
              const Center(child: CircularProgressIndicator());
        }
        final layout = snapshot.data;
        if (!_requiresDatabaseLayout &&
            widget.useChildWhenUnconfigured &&
            (snapshot.hasError || layout == null || layout.source == 'none')) {
          return widget.child;
        }
        if (snapshot.hasError ||
            layout == null ||
            (_requiresDatabaseLayout &&
                (layout.source != 'db' ||
                    (layout.blocks.isEmpty && layout.document == null))) ||
            (layout.blocks.isEmpty &&
                layout.document == null &&
                !_requiresDatabaseLayout &&
                !(widget.useChildWhenUnconfigured && layout.source == 'none') &&
                !widget.useChildForLegacyLayout)) {
          return _pageContent(
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Esta tela não está configurada para a versão atual.',
                  ),
                  TextButton(
                    onPressed: () => setState(
                      () => _layout = _layouts.loadScreen(widget.screenKey),
                    ),
                    child: const Text('Tentar novamente'),
                  ),
                ],
              ),
            ),
          );
        }
        if (widget.useChildForConfiguredLayout) return widget.child;
        if (widget.useChildForLegacyLayout && layout.document == null) {
          return widget.child;
        }
        if (layout.document case final document?) {
          return _pageContent(
            LayoutDocumentRenderer(
              document: document,
              expandNativeContent: widget.expandNativeContent,
              nativeSlots: {
                ...widget.nativeSlots,
                'native_content': (_, _) => widget.child,
              },
              states: widget.states,
            ),
          );
        }
        if (layout.blocks.isEmpty && !_requiresDatabaseLayout) {
          return widget.child;
        }
        return _pageContent(
          Form(
            key: _formKey,
            child: BlockRenderer(
              layout: layout,
              builders: _blockBuilders,
              isAvailable: widget.isAvailable,
            ),
          ),
        );
      },
    );
  }
}
