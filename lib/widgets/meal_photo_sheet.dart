import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/sg_food_id_catalog.dart';
import '../models/nutrition_models.dart';
import '../services/nutrition_store.dart';
import '../theme/app_theme.dart';

class MealPhotoSheet extends StatefulWidget {
  const MealPhotoSheet({
    super.key,
    required this.store,
    required this.initialMealType,
  });

  final NutritionStore store;
  final MealType initialMealType;

  @override
  State<MealPhotoSheet> createState() => _MealPhotoSheetState();
}

class _MealPhotoSheetState extends State<MealPhotoSheet> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _calCtrl = TextEditingController(text: '525');
  final TextEditingController _proCtrl = TextEditingController(text: '24');
  final TextEditingController _carbCtrl = TextEditingController(text: '62');
  final TextEditingController _fatCtrl = TextEditingController(text: '18');

  late MealType _mealType;
  Uint8List? _photoBytes;
  String _photoDataUrl = '';
  String? _photoNotice;
  double _servings = 1.0;
  bool _saving = false;
  String _matchedSourceLabel = 'HPB SG FoodID Smart Match';
  List<FoodItem> _suggestions = SgFoodIdCatalog.items.take(6).toList();

  @override
  void initState() {
    super.initState();
    _mealType = widget.initialMealType;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _calCtrl.dispose();
    _proCtrl.dispose();
    _carbCtrl.dispose();
    _fatCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 420,
        maxHeight: 420,
        imageQuality: 50,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final encoded = base64Encode(bytes);
      final candidateUrl = 'data:image/jpeg;base64,$encoded';
      final safeUrl = InputSanitizer.sanitizePhotoDataUrl(candidateUrl);

      if (!mounted) return;
      setState(() {
        _photoBytes = bytes;
        _photoDataUrl = safeUrl;
        _photoNotice = safeUrl.isEmpty
            ? 'Image exceeded cloud thumbnail cap (~80 KB). Nutrition macros will still sync.'
            : null;
        if (_nameCtrl.text.trim().isEmpty) {
          final stem = file.name
              .replaceAll(RegExp(r'\.[^.]+$'), '')
              .replaceAll(RegExp(r'[_-]+'), ' ')
              .trim();
          final matches = SgFoodIdCatalog.search(stem);
          if (stem.length >= 3 && matches.isNotEmpty) {
            _applySuggestion(matches.first);
          }
        }
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not access selected image.')),
      );
    }
  }

  void _onNameChanged(String value) {
    final matches = SgFoodIdCatalog.search(value);
    setState(() {
      _suggestions = (matches.isEmpty ? SgFoodIdCatalog.items : matches).take(6).toList();
    });
  }

  void _applySuggestion(FoodItem item) {
    setState(() {
      _nameCtrl.text = item.name;
      _calCtrl.text = item.calories.round().toString();
      _proCtrl.text = item.proteinG.round().toString();
      _carbCtrl.text = item.carbsG.round().toString();
      _fatCtrl.text = item.fatG.round().toString();
      _matchedSourceLabel = '${item.source.label} · ${item.servingLabel}';
    });
  }

  Future<void> _submit() async {
    final name = InputSanitizer.cleanText(
      _nameCtrl.text,
      maxLength: 160,
      fallback: 'Photo Meal',
    );
    final kcal = InputSanitizer.clampDouble(double.tryParse(_calCtrl.text), 0, 10000);
    final pro = InputSanitizer.clampDouble(double.tryParse(_proCtrl.text), 0, 1000);
    final carb = InputSanitizer.clampDouble(double.tryParse(_carbCtrl.text), 0, 2000);
    final fat = InputSanitizer.clampDouble(double.tryParse(_fatCtrl.text), 0, 1000);

    setState(() => _saving = true);
    final food = FoodItem(
      id: 'photo_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      brand: _matchedSourceLabel,
      source: FoodSource.photo,
      servingLabel: '1 meal photo',
      calories: kcal,
      proteinG: pro,
      carbsG: carb,
      fatG: fat,
    );
    final alerts = await widget.store.logFood(
      food: food,
      mealType: _mealType,
      servings: _servings,
      photoDataUrl: _photoDataUrl,
    );
    if (!mounted) return;
    Navigator.of(context).pop((alerts: alerts, mealType: _mealType));
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final liveKcal =
        ((double.tryParse(_calCtrl.text) ?? 0) * _servings).round().clamp(0, 15000);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Log Meal by Photo',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              const Text(
                'Snap or upload your meal, pick a 1-tap SG FoodID nutrition match, and tweak portions.',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              if (_photoBytes != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(
                    children: [
                      Image.memory(
                        _photoBytes!,
                        width: double.infinity,
                        height: 170,
                        fit: BoxFit.cover,
                      ),
                      Positioned(
                        right: 10,
                        top: 10,
                        child: FilledButton.tonalIcon(
                          onPressed: () => setState(() {
                            _photoBytes = null;
                            _photoDataUrl = '';
                            _photoNotice = null;
                          }),
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Retake'),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_photoNotice != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _photoNotice!,
                    style: const TextStyle(fontSize: 12, color: AppColors.warningAmber),
                  ),
                ],
              ] else
                Row(
                  children: [
                    if (!kIsWeb) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _pickPhoto(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt_outlined, color: AppColors.emerald),
                          label: const Text('Camera'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickPhoto(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined, color: AppColors.emerald),
                        label: Text(kIsWeb ? 'Upload Meal Photo' : 'Gallery'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 14),
              TextField(
                controller: _nameCtrl,
                onChanged: _onNameChanged,
                decoration: const InputDecoration(
                  labelText: 'Dish Name (auto-matches HPB SG FoodID)',
                  hintText: 'e.g., Chicken Rice, Laksa, Cai Fan, Poke Bowl...',
                  prefixIcon: Icon(Icons.restaurant_rounded),
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final item in _suggestions)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          backgroundColor: AppColors.surfaceElevated,
                          side: const BorderSide(color: AppColors.border),
                          label: Text(
                            '${item.name.split('(').first.trim()} · ${item.calories.round()}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          onPressed: () => _applySuggestion(item),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _calCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'Calories (kcal)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _proCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Protein (g)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _carbCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Carbs (g)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _fatCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Fat (g)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  const Text(
                    'Portion:',
                    style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                  ),
                  for (final mult in const [0.5, 1.0, 1.5, 2.0])
                    ChoiceChip(
                      label: Text('${mult}x'),
                      selected: _servings == mult,
                      onSelected: (_) => setState(() => _servings = mult),
                    ),
                ],
              ),
              const SizedBox(height: 10),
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
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _submit,
                  icon: const Icon(Icons.check_rounded),
                  label: Text(
                    _saving
                        ? 'Saving...'
                        : 'Log $liveKcal kcal to ${_mealType.label}',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
