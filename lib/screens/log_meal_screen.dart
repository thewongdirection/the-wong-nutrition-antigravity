import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/sg_food_id_catalog.dart';
import '../models/nutrition_models.dart';
import '../services/nutrition_store.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';

class LogMealScreen extends StatefulWidget {
  const LogMealScreen({
    super.key,
    required this.store,
    required this.initialMealType,
    required this.onOpenBarcode,
    required this.onOpenPhoto,
    required this.onDone,
  });

  final NutritionStore store;
  final MealType initialMealType;
  final ValueChanged<MealType> onOpenBarcode;
  final ValueChanged<MealType> onOpenPhoto;
  final VoidCallback onDone;

  @override
  State<LogMealScreen> createState() => _LogMealScreenState();
}

class _LogMealScreenState extends State<LogMealScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  late MealType _mealType;
  FoodSource? _sourceFilter;
  List<FoodItem> _remoteResults = [];
  bool _searchingRemote = false;
  double _sessionCalories = 0;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _mealType = widget.initialMealType;
  }

  @override
  void didUpdateWidget(covariant LogMealScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialMealType != widget.initialMealType) {
      _mealType = widget.initialMealType;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    setState(() {});
    _debounce?.cancel();
    if (query.trim().length < 2 ||
        _sourceFilter == FoodSource.sgFoodId ||
        _sourceFilter == FoodSource.custom) {
      setState(() {
        _remoteResults = [];
        _searchingRemote = false;
      });
      return;
    }

    _debounce = Timer(const Duration(milliseconds: 420), () async {
      if (!mounted) return;
      setState(() => _searchingRemote = true);
      final results = await widget.store.foodDb.searchOpenFoodFacts(query);
      if (!mounted) return;
      setState(() {
        _remoteResults = results;
        _searchingRemote = false;
      });
    });
  }

  Future<void> _quickLog(FoodItem item, {double servings = 1.0}) async {
    final alerts = await widget.store.logFood(
      food: item,
      mealType: _mealType,
      servings: servings,
    );
    if (!mounted) return;
    setState(() => _sessionCalories += item.calories * servings);

    final layout = AdaptiveLayoutInfo.of(context);
    final bottomMargin = (!layout.useTwoPane && _sessionCalories > 0) ? 86.0 : 16.0;
    final hasExceeded = alerts.any((a) => a.severity == 'exceeded');
    final msg = alerts.isNotEmpty
        ? 'Logged ${item.name} · ${alerts.first.message}'
        : 'Added ${item.name} (${(item.calories * servings).round()} kcal) to ${_mealType.label}';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          margin: EdgeInsets.fromLTRB(18, 0, 18, bottomMargin),
          content: Text(
            msg,
            style: TextStyle(
              color: hasExceeded ? context.colors.onDangerContainer : context.colors.textPrimary,
            ),
          ),
          backgroundColor: hasExceeded ? context.colors.dangerContainer : null,
        ),
      );
  }

  void _openPortionSheet(FoodItem item) {
    double mult = 1.0;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.colors.surface,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${item.brand} · ${item.servingLabel}',
                    style: TextStyle(color: context.colors.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _PillStat('Calories', '${(item.calories * mult).round()}', context.colors.accent),
                      _PillStat('Protein', '${(item.proteinG * mult).round()}g', context.colors.protein),
                      _PillStat('Carbs', '${(item.carbsG * mult).round()}g', context.colors.carbs),
                      _PillStat('Fat', '${(item.fatG * mult).round()}g', context.colors.fat),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final v in [0.5, 0.75, 1.0, 1.5, 2.0])
                        ChoiceChip(
                          label: Text('${v}x'),
                          selected: mult == v,
                          onSelected: (_) => setSheetState(() => mult = v),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _quickLog(item, servings: mult);
                      },
                      icon: const Icon(Icons.add_rounded),
                      label: Text(
                        'Add ${(item.calories * mult).round()} kcal to ${_mealType.label}',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openCustomFoodDialog() {
    final nameCtrl = TextEditingController();
    final servingCtrl = TextEditingController(text: '1 serving');
    final calCtrl = TextEditingController();
    final proCtrl = TextEditingController(text: '0');
    final carbCtrl = TextEditingController(text: '0');
    final fatCtrl = TextEditingController(text: '0');

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.colors.surface,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            20 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Create Custom Food',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Food Name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: servingCtrl,
                  decoration: const InputDecoration(labelText: 'Serving Size'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: calCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Calories (kcal)'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: proCtrl,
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
                        controller: carbCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Carbs (g)'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: fatCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Fat (g)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      final name = InputSanitizer.cleanText(nameCtrl.text, maxLength: 160);
                      if (name.isEmpty) return;
                      final item = FoodItem(
                        id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                        name: name,
                        brand: 'Custom Food',
                        source: FoodSource.custom,
                        servingLabel: InputSanitizer.cleanText(
                          servingCtrl.text,
                          maxLength: 80,
                          fallback: '1 serving',
                        ),
                        calories: double.tryParse(calCtrl.text) ?? 0,
                        proteinG: double.tryParse(proCtrl.text) ?? 0,
                        carbsG: double.tryParse(carbCtrl.text) ?? 0,
                        fatG: double.tryParse(fatCtrl.text) ?? 0,
                      );
                      Navigator.of(ctx).pop();
                      await widget.store.saveCustomFood(item);
                      await _quickLog(item);
                    },
                    child: const Text('Save & Log Food'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openSgFoodIdImportSheet() {
    final csvCtrl = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: context.colors.surface,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            20 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Import HPB SG FoodID CSV',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Paste downloaded CSV rows from HPB SG FoodID (Food Name, Energy (kcal), Protein, Carbohydrate, Total Fat) to auto-sync into your saved library.',
                  style: TextStyle(fontSize: 12.5, color: context.colors.textSecondary),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: csvCtrl,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    hintText:
                        'Food Name,Serving,Energy (kcal),Protein (g),Carbohydrate (g),Total Fat (g)\nFish Soup Bee Hoon,1 bowl,390,27,55,6.2',
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      final imported = SgFoodIdCatalog.parseSgFoodIdCsv(csvCtrl.text);
                      Navigator.of(ctx).pop();
                      if (imported.isEmpty) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('No valid SG FoodID rows found in CSV.'),
                          ),
                        );
                        return;
                      }
                      final savedItems = imported.take(25).toList();
                      for (final f in savedItems) {
                        await widget.store.saveCustomFood(f);
                      }
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Imported ${savedItems.length} SG FoodID items to your synced library.',
                          ),
                        ),
                      );
                    },
                    child: const Text('Import to Library'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = AdaptiveLayoutInfo.of(context);
    final localItems = widget.store.foodDb.searchLocal(
      query: _searchCtrl.text,
      savedFoods: widget.store.savedFoods,
      sourceFilter: _sourceFilter == FoodSource.openFoodFacts ? null : _sourceFilter,
    );

    final displayed = _sourceFilter == FoodSource.openFoodFacts
        ? _remoteResults
        : [...localItems, ..._remoteResults];

    final controlsPane = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'THE WONG NUTRITION',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            color: context.colors.accent,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Log Meal',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 14),
        // Meal Type Segmented Pills
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final mt in MealType.values)
              ChoiceChip(
                label: Text(mt.label),
                selected: _mealType == mt,
                selectedColor: context.colors.accent,
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: _mealType == mt
                      ? context.colors.onAccent
                      : context.colors.textPrimary,
                ),
                backgroundColor: context.colors.surface,
                side: BorderSide(color: context.colors.border),
                showCheckmark: false,
                onSelected: (_) => setState(() => _mealType = mt),
              ),
          ],
        ),
        const SizedBox(height: 14),
        // Unified Search + Barcode + Meal Photo Bar
        TextField(
          controller: _searchCtrl,
          onChanged: _onSearchChanged,
          decoration: InputDecoration(
            hintText: 'Search SG FoodID, groceries, or saved...',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Log by meal photo',
                  onPressed: () => widget.onOpenPhoto(_mealType),
                  icon: Icon(
                    Icons.camera_alt_outlined,
                    color: context.colors.protein,
                  ),
                ),
                IconButton(
                  tooltip: 'Scan barcode',
                  onPressed: () => widget.onOpenBarcode(_mealType),
                  icon: Icon(
                    Icons.qr_code_scanner_rounded,
                    color: context.colors.accent,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Source Filter Chips
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _SourceChip(
              label: 'All Sources',
              selected: _sourceFilter == null,
              onTap: () => setState(() => _sourceFilter = null),
            ),
            _SourceChip(
              label: 'HPB SG FoodID',
              selected: _sourceFilter == FoodSource.sgFoodId,
              onTap: () => setState(() => _sourceFilter = FoodSource.sgFoodId),
            ),
            _SourceChip(
              label: 'Global / Barcode',
              selected: _sourceFilter == FoodSource.openFoodFacts,
              onTap: () {
                setState(() => _sourceFilter = FoodSource.openFoodFacts);
                if (_searchCtrl.text.trim().length >= 2) {
                  _onSearchChanged(_searchCtrl.text);
                }
              },
            ),
            _SourceChip(
              label: 'My Saved',
              selected: _sourceFilter == FoodSource.custom,
              onTap: () => setState(() => _sourceFilter = FoodSource.custom),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _openSgFoodIdImportSheet,
              icon: const Icon(Icons.upload_file_outlined, size: 17),
              label: const Text('Import CSV'),
            ),
            OutlinedButton.icon(
              onPressed: _openCustomFoodDialog,
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('Custom Food'),
            ),
          ],
        ),
        if (layout.useTwoPane && _sessionCalories > 0) ...[
          const SizedBox(height: 16),
          _SessionSummaryCard(
            mealLabel: _mealType.label,
            calories: _sessionCalories,
            onDone: () {
              setState(() => _sessionCalories = 0);
              widget.onDone();
            },
          ),
        ],
      ],
    );

    final resultsPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _searchCtrl.text.trim().isEmpty
                    ? 'SG FoodID & Saved'
                    : 'Results (${displayed.length})',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_searchingRemote)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: LinearProgressIndicator(
              minHeight: 2,
              color: context.colors.accent,
            ),
          ),
        if (displayed.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Text(
                    'No matching foods yet. Try searching any brand, scan a barcode, or create a custom food.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.colors.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: () => widget.onOpenBarcode(_mealType),
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('Scan Product Barcode'),
                  ),
                ],
              ),
            ),
          )
        else
          for (final item in displayed.take(40))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _openPortionSheet(item),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.name,
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (item.nutriGrade.isNotEmpty)
                                    Container(
                                      margin: const EdgeInsets.only(left: 6),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: context.colors.accentSoft,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        item.nutriGrade,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          color: context.colors.accent,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    '${item.calories.round()} kcal',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: context.colors.textSecondary,
                                    ),
                                  ),
                                  _MacroDot(
                                    color: context.colors.protein,
                                    text: '${item.proteinG.round()}g P',
                                  ),
                                  _MacroDot(
                                    color: context.colors.carbs,
                                    text: '${item.carbsG.round()}g C',
                                  ),
                                  _MacroDot(
                                    color: context.colors.fat,
                                    text: '${item.fatG.round()}g F',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${item.servingLabel} · ${item.source.label}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: context.colors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          tooltip: 'Quick add ${item.name}',
                          onPressed: () => _quickLog(item),
                          style: IconButton.styleFrom(
                            backgroundColor: context.colors.accent,
                            foregroundColor: context.colors.onAccent,
                            minimumSize: const Size(48, 48),
                          ),
                          icon: const Icon(Icons.add_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
      ],
    );

    if (layout.useTwoPane) {
      return Padding(
        padding: layout.pagePadding,
        child: AdaptiveTwoPane(
          info: layout,
          primaryFlex: 5,
          secondaryFlex: 6,
          fillHeight: true,
          primary: SingleChildScrollView(child: controlsPane),
          secondary: SingleChildScrollView(child: resultsPane),
        ),
      );
    }

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            if (layout.useNavigationRail)
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      controlsPane,
                      const SizedBox(height: 16),
                      resultsPane,
                    ],
                  ),
                ),
              )
            else ...[
              controlsPane,
              const SizedBox(height: 16),
              resultsPane,
            ],
          ],
        ),
        if (_sessionCalories > 0)
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: _SessionSummaryCard(
              mealLabel: _mealType.label,
              calories: _sessionCalories,
              onDone: () {
                setState(() => _sessionCalories = 0);
                widget.onDone();
              },
            ),
          ),
      ],
    );
  }
}

class _SessionSummaryCard extends StatelessWidget {
  const _SessionSummaryCard({
    required this.mealLabel,
    required this.calories,
    required this.onDone,
  });

  final String mealLabel;
  final double calories;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: context.colors.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: context.colors.accent,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$mealLabel · ${calories.round()} kcal added',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
            ),
          ),
          FilledButton(
            onPressed: onDone,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            ),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}

class _SourceChip extends StatelessWidget {
  const _SourceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      selectedColor: context.colors.accentSoft,
      checkmarkColor: context.colors.accent,
      side: BorderSide(
        color: selected ? context.colors.accent : context.colors.border,
      ),
      onSelected: (_) => onTap(),
    );
  }
}

class _MacroDot extends StatelessWidget {
  const _MacroDot({required this.color, required this.text});
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(fontSize: 12, color: context.colors.textSecondary),
        ),
      ],
    );
  }
}

class _PillStat extends StatelessWidget {
  const _PillStat(this.label, this.value, this.color);
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color),
        ),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: context.colors.textSecondary),
        ),
      ],
    );
  }
}
