import 'package:flutter/material.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../data/vehicle_catalog.dart';

/// Formulário de veículo compartilhado (cadastro, verificação, perfil).
/// Marca filtra modelos; cor mostra nome + bolinha; ano cobre ~15 anos.
class VehicleFormValues {
  String? type;
  String? brand;
  String? model;
  String? color;
  String? year;
  String? plate;
  VehicleFormValues({
    this.type,
    this.brand,
    this.model,
    this.color,
    this.year,
    this.plate,
  });
}

class VehicleFormFields extends StatefulWidget {
  final VehicleFormValues values;
  final ValueChanged<VehicleFormValues>? onChanged;
  final bool showPlate;
  final bool enabled;

  const VehicleFormFields({
    super.key,
    required this.values,
    this.onChanged,
    this.showPlate = true,
    this.enabled = true,
  });

  @override
  State<VehicleFormFields> createState() => _VehicleFormFieldsState();
}

class _VehicleFormFieldsState extends State<VehicleFormFields> {
  late final TextEditingController _plateCtrl;

  @override
  void initState() {
    super.initState();
    _plateCtrl = TextEditingController(text: widget.values.plate ?? '');
  }

  @override
  void dispose() {
    _plateCtrl.dispose();
    super.dispose();
  }

  void _emit() => widget.onChanged?.call(widget.values);

  List<String> get _brands => VehicleCatalog.brandsForType(widget.values.type);
  List<String> get _models => VehicleCatalog.modelsForBrand(
    widget.values.brand,
    type: widget.values.type,
  );

  @override
  Widget build(BuildContext context) {
    final v = widget.values;
    return Column(
      children: [
        DropdownButtonFormField<String>(
          initialValue: v.type,
          decoration: const InputDecoration(labelText: 'Tipo de veículo'),
          items: const [
            DropdownMenuItem(value: 'carro', child: Text('Carro')),
            DropdownMenuItem(value: 'moto', child: Text('Moto')),
          ],
          onChanged: !widget.enabled
              ? null
              : (next) => setState(() {
                  v.type = next;
                  v.brand = null;
                  v.model = null;
                  _emit();
                }),
          validator: (val) => val == null ? 'Selecione carro ou moto' : null,
        ),
        const SizedBox(height: AppAppearance.layoutSize12),
        DropdownButtonFormField<String>(
          key: ValueKey('brand-${v.type}'),
          initialValue: _brands.contains(v.brand) ? v.brand : null,
          decoration: const InputDecoration(labelText: 'Marca'),
          items: _brands
              .map((b) => DropdownMenuItem(value: b, child: Text(b)))
              .toList(),
          onChanged: !widget.enabled
              ? null
              : (next) => setState(() {
                  v.brand = next;
                  v.model = null;
                  _emit();
                }),
          validator: (val) => val == null ? 'Selecione a marca' : null,
        ),
        const SizedBox(height: AppAppearance.layoutSize12),
        DropdownButtonFormField<String>(
          key: ValueKey('model-${v.brand}-${v.type}'),
          initialValue: _models.contains(v.model) ? v.model : null,
          decoration: InputDecoration(
            labelText: 'Modelo',
            helperText: v.brand == null
                ? 'Escolha a marca primeiro'
                : _models.isEmpty
                ? 'Sem modelos para esta marca'
                : null,
          ),
          items: _models
              .map((m) => DropdownMenuItem(value: m, child: Text(m)))
              .toList(),
          onChanged: (!widget.enabled || v.brand == null)
              ? null
              : (next) => setState(() {
                  v.model = next;
                  _emit();
                }),
          validator: (val) => val == null ? 'Selecione o modelo' : null,
        ),
        const SizedBox(height: AppAppearance.layoutSize12),
        VehicleColorField(
          selectedColor: v.color,
          enabled: widget.enabled,
          onChanged: (next) => setState(() {
            v.color = next;
            _emit();
          }),
        ),
        const SizedBox(height: AppAppearance.layoutSize12),
        VehicleYearField(
          selectedYear: v.year,
          motorcycle: v.type == 'moto',
          enabled: widget.enabled,
          onChanged: (next) => setState(() {
            v.year = next;
            _emit();
          }),
        ),
        if (widget.showPlate) ...[
          const SizedBox(height: AppAppearance.layoutSize12),
          TextFormField(
            controller: _plateCtrl,
            enabled: widget.enabled,
            maxLength: 10,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Placa'),
            validator: (val) =>
                RegExp(r'^[A-Za-z0-9-]{4,10}$').hasMatch((val ?? '').trim())
                ? null
                : 'Informe uma placa válida',
            onChanged: (next) {
              v.plate = next;
              _emit();
            },
          ),
        ],
      ],
    );
  }
}

class VehicleColorField extends StatelessWidget {
  const VehicleColorField({
    super.key,
    required this.selectedColor,
    required this.onChanged,
    this.enabled = true,
  });

  final String? selectedColor;
  final ValueChanged<String?> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      key: ValueKey('vehicle-color-$selectedColor'),
      initialValue: VehicleCatalog.colorNames.contains(selectedColor)
          ? selectedColor
          : null,
      decoration: const InputDecoration(labelText: 'Cor'),
      items: VehicleCatalog.colors
          .map(
            (color) => DropdownMenuItem(
              value: color.name,
              child: Row(
                children: [
                  Container(
                    width: AppAppearance.layoutSize18,
                    height: AppAppearance.layoutSize18,
                    decoration: BoxDecoration(
                      color: color.sample,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppAppearance.color55000000),
                    ),
                  ),
                  const SizedBox(width: AppAppearance.layoutSize12),
                  Text(color.name),
                ],
              ),
            ),
          )
          .toList(),
      onChanged: enabled ? onChanged : null,
      validator: (value) => value == null ? 'Selecione a cor' : null,
    );
  }
}

class VehicleYearField extends StatelessWidget {
  const VehicleYearField({
    super.key,
    required this.selectedYear,
    required this.onChanged,
    this.motorcycle = false,
    this.enabled = true,
  });

  final String? selectedYear;
  final ValueChanged<String?> onChanged;
  final bool motorcycle;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final years = VehicleCatalog.years(
      minimumYear: motorcycle ? DateTime.now().year : null,
    );
    return DropdownButtonFormField<String>(
      key: ValueKey('vehicle-year-$selectedYear'),
      initialValue: years.contains(selectedYear) ? selectedYear : null,
      decoration: const InputDecoration(labelText: 'Ano'),
      items: years
          .map((year) => DropdownMenuItem(value: year, child: Text(year)))
          .toList(),
      onChanged: enabled ? onChanged : null,
      validator: (value) => value == null ? 'Selecione o ano' : null,
    );
  }
}

class VehicleBrandModelFields extends StatefulWidget {
  const VehicleBrandModelFields({
    super.key,
    required this.type,
    required this.brandController,
    required this.modelController,
    required this.onChanged,
    this.enabled = true,
  });

  final String? type;
  final TextEditingController brandController;
  final TextEditingController modelController;
  final VoidCallback onChanged;
  final bool enabled;

  @override
  State<VehicleBrandModelFields> createState() =>
      _VehicleBrandModelFieldsState();
}

class _VehicleBrandModelFieldsState extends State<VehicleBrandModelFields> {
  static const _other = '__other_vehicle_value__';

  bool _customBrand = false;
  bool _customModel = false;

  @override
  void didUpdateWidget(covariant VehicleBrandModelFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.type != widget.type) {
      final brands = VehicleCatalog.brandsForType(widget.type);
      _customBrand =
          widget.brandController.text.isNotEmpty &&
          !brands.contains(widget.brandController.text);
      final models = VehicleCatalog.modelsForBrand(
        _customBrand ? null : widget.brandController.text,
        type: widget.type,
      );
      _customModel =
          widget.modelController.text.isNotEmpty &&
          !models.contains(widget.modelController.text);
    }
  }

  String? _selectedValue(List<String> values, String text) {
    if (text.isEmpty) return null;
    return values.contains(text) ? text : _other;
  }

  String? _validate(String? value, String label) =>
      (value?.trim().length ?? 0) < 2 ? 'Informe $label' : null;

  @override
  Widget build(BuildContext context) {
    final brands = VehicleCatalog.brandsForType(widget.type);
    final isBicycle = widget.type == 'bicicleta';
    final brandSelection = _selectedValue(brands, widget.brandController.text);
    final customBrand = _customBrand || brandSelection == _other;
    final models = VehicleCatalog.modelsForBrand(
      customBrand ? null : widget.brandController.text,
      type: widget.type,
    );
    final modelSelection = _selectedValue(models, widget.modelController.text);
    final customModel = customBrand || _customModel || modelSelection == _other;

    return Column(
      children: [
        if (isBicycle || customBrand)
          TextFormField(
            controller: widget.brandController,
            enabled: widget.enabled,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Marca'),
            validator: (value) => _validate(value, 'a marca'),
            onChanged: (_) => widget.onChanged(),
          )
        else
          DropdownButtonFormField<String>(
            key: ValueKey(
              'vehicle-brand-${widget.type}-${widget.brandController.text}',
            ),
            initialValue: brandSelection,
            decoration: const InputDecoration(labelText: 'Marca'),
            items: [
              ...brands.map(
                (brand) => DropdownMenuItem(value: brand, child: Text(brand)),
              ),
              const DropdownMenuItem(value: _other, child: Text('Outro')),
            ],
            onChanged: widget.enabled
                ? (value) {
                    setState(() {
                      if (value == _other) {
                        _customBrand = true;
                        widget.brandController.clear();
                      } else {
                        _customBrand = false;
                        widget.brandController.text = value ?? '';
                      }
                      _customModel = false;
                      widget.modelController.clear();
                    });
                    widget.onChanged();
                  }
                : null,
            validator: (value) => value == null ? 'Selecione a marca' : null,
          ),
        const SizedBox(height: AppAppearance.layoutSize8),
        if (isBicycle || customModel)
          TextFormField(
            controller: widget.modelController,
            enabled: widget.enabled,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Modelo'),
            validator: (value) => _validate(value, 'o modelo'),
            onChanged: (_) => widget.onChanged(),
          )
        else
          DropdownButtonFormField<String>(
            key: ValueKey(
              'vehicle-model-${widget.brandController.text}-$modelSelection',
            ),
            initialValue: modelSelection,
            decoration: InputDecoration(
              labelText: 'Modelo',
              helperText: widget.brandController.text.isEmpty
                  ? 'Escolha a marca primeiro'
                  : null,
            ),
            items: [
              ...models.map(
                (model) => DropdownMenuItem(value: model, child: Text(model)),
              ),
              const DropdownMenuItem(value: _other, child: Text('Outro')),
            ],
            onChanged: !widget.enabled || models.isEmpty
                ? null
                : (value) {
                    setState(() {
                      _customModel = value == _other;
                      widget.modelController.text = _customModel
                          ? ''
                          : value ?? '';
                    });
                    widget.onChanged();
                  },
            validator: (value) => value == null ? 'Selecione o modelo' : null,
          ),
      ],
    );
  }
}
