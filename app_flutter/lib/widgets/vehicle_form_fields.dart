import 'package:flutter/material.dart';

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
  VehicleFormValues({this.type, this.brand, this.model, this.color, this.year, this.plate});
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
  List<String> get _models =>
      VehicleCatalog.modelsForBrand(widget.values.brand, type: widget.values.type);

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
        const SizedBox(height: 12),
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
        const SizedBox(height: 12),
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
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue:
              VehicleCatalog.colorNames.contains(v.color) ? v.color : null,
          decoration: const InputDecoration(labelText: 'Cor'),
          items: VehicleCatalog.colors
              .map(
                (c) => DropdownMenuItem(
                  value: c.name,
                  child: Row(
                    children: [
                      Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: c.sample,
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0x33000000)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(c.name),
                    ],
                  ),
                ),
              )
              .toList(),

          onChanged: !widget.enabled
              ? null
              : (next) => setState(() {
                    v.color = next;
                    _emit();
                  }),
          validator: (val) => val == null ? 'Selecione a cor' : null,
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: VehicleCatalog.years().contains(v.year) ? v.year : null,
          decoration: const InputDecoration(labelText: 'Ano'),
          items: VehicleCatalog.years()
              .map((y) => DropdownMenuItem(value: y, child: Text(y)))
              .toList(),
          onChanged: !widget.enabled
              ? null
              : (next) => setState(() {
                    v.year = next;
                    _emit();
                  }),
          validator: (val) => val == null ? 'Selecione o ano' : null,
        ),
        if (widget.showPlate) ...[
          const SizedBox(height: 12),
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