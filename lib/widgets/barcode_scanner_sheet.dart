import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../models/nutrition_models.dart';
import '../services/food_database_service.dart';
import '../services/nutrition_store.dart';
import '../theme/app_theme.dart';

class BarcodeScannerSheet extends StatefulWidget {
  const BarcodeScannerSheet({
    super.key,
    required this.store,
    required this.initialMealType,
  });

  final NutritionStore store;
  final MealType initialMealType;

  @override
  State<BarcodeScannerSheet> createState() => _BarcodeScannerSheetState();
}

class _BarcodeScannerSheetState extends State<BarcodeScannerSheet> {
  final TextEditingController _barcodeCtrl = TextEditingController();
  late MealType _mealType;
  double _servings = 1.0;
  bool _loading = false;
  bool _saving = false;
  bool _cameraEnabled = !kIsWeb;
  bool _torchOn = false;
  String? _error;
  FoodItem? _foundItem;
  bool _fromCache = false;
  MobileScannerController? _scannerController;

  @override
  void initState() {
    super.initState();
    _mealType = widget.initialMealType;
    if (_cameraEnabled) {
      _scannerController = MobileScannerController(
        detectionSpeed: DetectionSpeed.noDuplicates,
      );
    }
  }

  @override
  void dispose() {
    _barcodeCtrl.dispose();
    _scannerController?.dispose();
    super.dispose();
  }

  Future<void> _lookup(String rawCode) async {
    final code = InputSanitizer.sanitizeBarcode(rawCode);
    if (code.isEmpty) {
      setState(() => _error = 'Please enter a valid barcode (4–64 digits).');
      return;
    }
    _barcodeCtrl.text = code;
    setState(() {
      _loading = true;
      _error = null;
      _foundItem = null;
    });

    final result = await widget.store.foodDb.lookupBarcode(
      code,
      savedFoods: widget.store.savedFoods,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _foundItem = result.item;
      _fromCache = result.fromCache;
      _error = result.error;
    });
  }

  Future<void> _logFoundItem() async {
    final item = _foundItem;
    if (item == null || _saving) return;
    setState(() => _saving = true);
    try {
      final alerts = await widget.store.logFood(
        food: item,
        mealType: _mealType,
        servings: _servings,
        cacheFoodInLibrary: true,
      );
      if (!mounted) return;
      Navigator.of(context).pop((alerts: alerts, mealType: _mealType));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save meal entry right now.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Scan Barcode',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  if (!kIsWeb)
                    IconButton.outlined(
                      tooltip: _cameraEnabled ? 'Switch to manual entry' : 'Use camera',
                      onPressed: () => setState(() => _cameraEnabled = !_cameraEnabled),
                      icon: Icon(
                        _cameraEnabled ? Icons.keyboard_alt_outlined : Icons.qr_code_scanner,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Instant lookup from your saved barcodes & Open Food Facts (Singapore + Global).',
                style: TextStyle(fontSize: 13, color: context.colors.textSecondary),
              ),
              const SizedBox(height: 14),
              if (_cameraEnabled && _scannerController != null && _foundItem == null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(
                    height: 210,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MobileScanner(
                          controller: _scannerController!,
                          errorBuilder: (context, error) => Container(
                            color: context.colors.surfaceElevated,
                            padding: const EdgeInsets.all(16),
                            alignment: Alignment.center,
                            child: Text(
                              'Camera permission needed to scan barcodes. You can also enter a barcode manually below.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: context.colors.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          onDetect: (capture) {
                            if (_loading) return;
                            for (final barcode in capture.barcodes) {
                              final value = barcode.rawValue;
                              if (value != null && value.isNotEmpty) {
                                _lookup(value);
                                break;
                              }
                            }
                          },
                        ),
                        Center(
                          child: Container(
                            width: 220,
                            height: 100,
                            decoration: BoxDecoration(
                              border: Border.all(color: context.colors.accent, width: 2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 10,
                          top: 10,
                          child: IconButton.filledTonal(
                            tooltip: _torchOn ? 'Turn flashlight off' : 'Turn flashlight on',
                            onPressed: () {
                              _scannerController?.toggleTorch();
                              setState(() => _torchOn = !_torchOn);
                            },
                            icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _barcodeCtrl,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.search,
                      onSubmitted: _lookup,
                      decoration: const InputDecoration(
                        hintText: 'Enter EAN / UPC barcode...',
                        prefixIcon: Icon(Icons.qr_code_2_rounded),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: _loading ? null : () => _lookup(_barcodeCtrl.text),
                    child: const Text('Lookup'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Quick Test Barcodes',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: context.colors.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final sample in FoodDatabaseService.sampleBarcodes)
                    ActionChip(
                      backgroundColor: context.colors.surfaceElevated,
                      side: BorderSide(color: context.colors.border),
                      label: Text(
                        sample.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                      onPressed: _loading ? null : () => _lookup(sample.barcode),
                    ),
                ],
              ),
              if (_loading) ...[
                const SizedBox(height: 18),
                const Center(child: CircularProgressIndicator()),
              ],
              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.colors.dangerSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.colors.danger.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: context.colors.danger, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error!,
                          style: TextStyle(fontSize: 12.5, color: context.colors.textPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_foundItem != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: context.colors.accent.withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _foundItem!.name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (_foundItem!.nutriGrade.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: context.colors.accentSoft,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'Grade ${_foundItem!.nutriGrade}',
                                style: TextStyle(
                                  color: context.colors.accent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_foundItem!.brand} · ${_foundItem!.servingLabel}'
                        '${_fromCache ? ' · Cached' : ''}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _MacroStat(
                            label: 'Calories',
                            value: '${(_foundItem!.calories * _servings).round()}',
                            color: context.colors.accent,
                          ),
                          _MacroStat(
                            label: 'Protein',
                            value: '${(_foundItem!.proteinG * _servings).round()}g',
                            color: context.colors.protein,
                          ),
                          _MacroStat(
                            label: 'Carbs',
                            value: '${(_foundItem!.carbsG * _servings).round()}g',
                            color: context.colors.carbs,
                          ),
                          _MacroStat(
                            label: 'Fat',
                            value: '${(_foundItem!.fatG * _servings).round()}g',
                            color: context.colors.fat,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final mult in [0.5, 1.0, 1.5, 2.0])
                            ChoiceChip(
                              label: Text('${mult}x'),
                              selected: _servings == mult,
                              onSelected: (_) => setState(() => _servings = mult),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final mt in MealType.values)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text(mt.label),
                                  selected: _mealType == mt,
                                  showCheckmark: false,
                                  onSelected: (_) => setState(() => _mealType = mt),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          OutlinedButton(
                            onPressed: _saving
                                ? null
                                : () => setState(() {
                                      _foundItem = null;
                                      _barcodeCtrl.clear();
                                    }),
                            child: const Text('Scan Again'),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _saving ? null : _logFoundItem,
                              icon: const Icon(Icons.add_rounded),
                              label: Text(
                                'Log ${(_foundItem!.calories * _servings).round()} kcal',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MacroStat extends StatelessWidget {
  const _MacroStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: context.colors.textSecondary),
        ),
      ],
    );
  }
}
