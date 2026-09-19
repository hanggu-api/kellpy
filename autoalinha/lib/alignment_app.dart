import 'package:flutter/material.dart';
import 'alignment_screen.dart';
import 'inclination_meter.dart';
import 'toe_screen.dart';

class AlignmentApp extends StatelessWidget {
  const AlignmentApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'AutoAlinha',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.green,
        brightness: Brightness.dark,
      ),
      scaffoldBackgroundColor: const Color(0xFF121212),
    ),
    home: const VehicleSelectionScreen(),
  );
}

class VehicleSelectionScreen extends StatefulWidget {
  const VehicleSelectionScreen({super.key});
  @override
  State<VehicleSelectionScreen> createState() => _VehicleSelectionScreenState();
}

class _VehicleSelectionScreenState extends State<VehicleSelectionScreen> {
  VehicleModel? _selected;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('AutoAlinha • Veículos')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Medidor experimental de inclinação',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          const Text(
            'Use somente com o veículo parado e apoiado com segurança. '
            'Os alvos abaixo são simulados, não especificações de fábrica. '
            'Não mede cáster ou convergência nem substitui alinhamento profissional.',
          ),
          const SizedBox(height: 24),
          Autocomplete<VehicleModel>(
            displayStringForOption: (v) => v.name,
            optionsBuilder: (text) => text.text.trim().isEmpty
                ? const Iterable<VehicleModel>.empty()
                : vehicles.where(
                    (v) => v.name.toLowerCase().contains(
                      text.text.trim().toLowerCase(),
                    ),
                  ),
            onSelected: (v) => setState(() => _selected = v),
            fieldViewBuilder: (context, controller, focusNode, submit) =>
                TextField(
                  controller: controller,
                  focusNode: focusNode,
                  onSubmitted: (_) => submit(),
                  onChanged: (value) {
                    if (_selected != null && value != _selected!.name) {
                      setState(() => _selected = null);
                    }
                  },
                  decoration: const InputDecoration(
                    labelText: 'Digite o modelo do carro',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                  ),
                ),
          ),
          const SizedBox(height: 24),
          if (_selected != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text(_selected!.name, style: const TextStyle(fontSize: 20)),
                    Text('Alvo demonstrativo: ${_selected!.targetCamber}°'),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 24),
          FilledButton.icon(
            icon: const Icon(Icons.play_arrow),
            label: const Text('INICIAR MEDICAO'),
            onPressed: _selected == null
                ? null
                : () {
                    FocusScope.of(context).unfocus();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            AlignmentProcessScreen(vehicle: _selected!),
                      ),
                    );
                  },
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.compare_arrows),
            label: const Text('PARALELISMO HORIZONTAL'),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ToeProcessScreen(),
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
}
