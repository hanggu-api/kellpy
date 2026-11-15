import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flowai/theme/app_appearance.dart';

typedef FreshBuyerSearchResultsBuilder =
    Widget Function(BuildContext context, String query, VoidCallback onRetry);

Future<T?> showFreshBuyerSearch<T>({
  required BuildContext context,
  required TextEditingController controller,
  required String hint,
  required FreshBuyerSearchResultsBuilder resultsBuilder,
  FutureOr<void> Function(String query)? onChanged,
  IconData leadingIcon = Icons.search_rounded,
}) {
  return Navigator.of(context).push<T>(
    MaterialPageRoute<T>(
      fullscreenDialog: true,
      builder: (_) => FreshBuyerSearchOverlay<T>(
        controller: controller,
        hint: hint,
        resultsBuilder: resultsBuilder,
        onChanged: onChanged,
        leadingIcon: leadingIcon,
      ),
    ),
  );
}

class FreshBuyerSearchOverlay<T> extends StatefulWidget {
  const FreshBuyerSearchOverlay({
    super.key,
    required this.controller,
    required this.hint,
    required this.resultsBuilder,
    this.onChanged,
    this.leadingIcon = Icons.search_rounded,
  });

  final TextEditingController controller;
  final String hint;
  final FreshBuyerSearchResultsBuilder resultsBuilder;
  final FutureOr<void> Function(String query)? onChanged;
  final IconData leadingIcon;

  @override
  State<FreshBuyerSearchOverlay<T>> createState() =>
      _FreshBuyerSearchOverlayState<T>();
}

class _FreshBuyerSearchOverlayState<T>
    extends State<FreshBuyerSearchOverlay<T>> {
  late final FocusNode _focusNode;
  late String _query;
  int _changeGeneration = 0;
  bool _updatingResults = false;

  @override
  void initState() {
    super.initState();
    _query = widget.controller.text;
    _focusNode = FocusNode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
      if (widget.onChanged != null) unawaited(_handleChanged(_query));
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _handleChanged(String query) async {
    final generation = ++_changeGeneration;
    setState(() {
      _query = query;
      _updatingResults = widget.onChanged != null;
    });
    try {
      await widget.onChanged?.call(query);
    } finally {
      if (mounted && generation == _changeGeneration) {
        setState(() => _updatingResults = false);
      }
    }
  }

  void _retrySearch() {
    unawaited(_handleChanged(_query));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppAppearance.paletteWhite,
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppAppearance.spacing8,
              AppAppearance.spacing8,
              AppAppearance.spacing16,
              AppAppearance.spacing8,
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Fechar busca',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
                Expanded(
                  child: TextField(
                    controller: widget.controller,
                    focusNode: _focusNode,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    onChanged: _handleChanged,
                    onSubmitted: (_) => _focusNode.unfocus(),
                    decoration: InputDecoration(
                      hintText: widget.hint,
                      prefixIcon: Icon(widget.leadingIcon),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Limpar busca',
                              onPressed: () {
                                widget.controller.clear();
                                _handleChanged('');
                              },
                              icon: const Icon(Icons.close_rounded),
                            ),
                      filled: true,
                      fillColor: AppAppearance.paletteWhite,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                        borderSide: const BorderSide(
                          color: AppAppearance.colorFFE7E7E7,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                        borderSide: const BorderSide(
                          color: AppAppearance.colorFFE7E7E7,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                        borderSide: const BorderSide(
                          color: AppAppearance.colorFF777777,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing16,
                AppAppearance.spacing4,
                AppAppearance.spacing16,
                AppAppearance.spacing16,
              ),
              child: Card(
                color: AppAppearance.paletteWhite,
                elevation: AppAppearance.layoutSize1,
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusXLarge,
                  ),
                  side: const BorderSide(color: AppAppearance.colorFFE7E7E7),
                ),
                child: Column(
                  children: [
                    if (_updatingResults)
                      const LinearProgressIndicator(minHeight: 2),
                    Expanded(
                      child: widget.resultsBuilder(
                        context,
                        _query,
                        _retrySearch,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
