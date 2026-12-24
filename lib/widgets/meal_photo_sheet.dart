import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/sg_food_id_catalog.dart';
import '../models/nutrition_models.dart';
import '../services/image_thumbnail_compressor.dart';
import '../services/meal_photo_analyzer.dart';
import '../services/nutrition_store.dart';
import '../services/web_camera_bridge.dart';
import '../theme/app_theme.dart';

class MealPhotoSheet extends StatefulWidget {
  const MealPhotoSheet({
    super.key,
    required this.store,
    required this.initialMealType,
    this.initialPhotoBytes,
    this.initialPhotoHint = '',
  });

  final NutritionStore store;
  final MealType initialMealType;

  /// Optional pre-captured photo bytes (useful for share intents & widget tests).
  final Uint8List? initialPhotoBytes;
  final String initialPhotoHint;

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
  Uint8List? _analysisBytes;
  String _analysisMimeType = 'image/jpeg';
  String _photoDataUrl = '';
  String _photoHint = '';
  String? _photoNotice;
  double _servings = 1.0;
  bool _analyzing = false;
  bool _saving = false;
  int _analysisSeq = 0;
  MealPhotoAnalysisResult? _analysis;
  String _matchedSourceLabel = 'AI Meal Photo Analysis';
  List<FoodItem> _suggestions = SgFoodIdCatalog.items.take(6).toList();

  @override
  void initState() {
    super.initState();
    _mealType = widget.initialMealType;
    if (widget.initialPhotoBytes != null && widget.initialPhotoBytes!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _ingestPhoto(widget.initialPhotoBytes!, hint: widget.initialPhotoHint);
      });
    }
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

  /// Directly launches the camera (in-app live WebRTC rear camera on Web,
  /// native rear camera shutter on Android 15/16 and iOS 17/18).
  Future<void> _takePhotoDirect() async {
    try {
      if (kIsWeb) {
        final captured = await captureLiveWebCameraPhoto();
        if (captured != null) {
          await _acceptPhotoBytes(
            analysisBytes: captured.analysisBytes,
            thumbnailBytes: captured.thumbnailBytes,
            mimeType: captured.mimeType,
          );
        }
        // Web bridge already handles getUserMedia + capture="environment" fallback internally.
        return;
      }
      await _pickFromImagePicker(ImageSource.camera);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Camera unavailable. Try uploading a photo from Gallery.'),
        ),
      );
    }
  }

  Future<void> _pickFromImagePicker(ImageSource source) async {
    try {
      final file = await _picker.pickImage(
        source: source,
        preferredCameraDevice: CameraDevice.rear,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 80,
      );
      if (file == null) return;
      final fullBytes = await file.readAsBytes();
      if (fullBytes.isEmpty) return;

      await _ingestPhoto(fullBytes, hint: file.name);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not access camera or selected image.')),
      );
    }
  }

  static const String _unreadablePhotoNotice =
      'This photo could not be read, so it was not attached or analyzed. '
      'Try another photo, or enter the meal by hand below.';

  /// Re-encodes a raw camera, gallery or shared photo and takes it into the
  /// form. Only re-encoded bytes are analyzed or attached, so a file that
  /// cannot be re-encoded (and may still carry its metadata) goes nowhere.
  Future<void> _ingestPhoto(Uint8List rawBytes, {String hint = ''}) async {
    final analysisBytes = await _createAnalysisImage(rawBytes);
    if (!mounted) return;
    if (analysisBytes == null) {
      _rejectUnreadablePhoto();
      return;
    }
    final thumbBytes = await _createCompactThumbnail(analysisBytes);
    await _acceptPhotoBytes(
      analysisBytes: analysisBytes,
      thumbnailBytes: thumbBytes ?? Uint8List(0),
      hint: hint,
    );
  }

  void _rejectUnreadablePhoto() {
    _analysisSeq++;
    setState(() {
      _analysisBytes = null;
      _photoBytes = null;
      _photoDataUrl = '';
      _photoHint = '';
      _photoNotice = _unreadablePhotoNotice;
      _analyzing = false;
      _analysis = null;
    });
  }

  /// Compresses raw multi-MB camera/gallery photos to a crisp 1024px JPEG (<= 550 KB)
  /// so Gemini Vision uploads reliably and fast on mobile networks.
  /// Null when the photo cannot be re-encoded.
  Future<Uint8List?> _createAnalysisImage(Uint8List rawBytes) => _reencode(
        rawBytes,
        maxRawBytes: ImageThumbnailCompressor.analysisMaxRawBytes,
        webStartMaxDim: 1024,
        compress: ImageThumbnailCompressor.compressForAnalysis,
      );

  /// Adaptively compresses any camera or gallery photo into a crisp EXIF-stripped JPEG
  /// thumbnail guaranteed <= 74 KB so cloud sync always succeeds cleanly.
  /// Null when the photo cannot be re-encoded.
  Future<Uint8List?> _createCompactThumbnail(Uint8List rawBytes) => _reencode(
        rawBytes,
        maxRawBytes: ImageThumbnailCompressor.defaultMaxRawBytes,
        webStartMaxDim: 520,
        compress: ImageThumbnailCompressor.compressToJpeg,
      );

  Future<Uint8List?> _reencode(
    Uint8List rawBytes, {
    required int maxRawBytes,
    required int webStartMaxDim,
    required Future<Uint8List> Function(Uint8List, {int maxRawBytes}) compress,
  }) async {
    if (kIsWeb) {
      final webJpeg = await compressWebImageToJpegThumbnail(
        rawBytes,
        mimeType: _detectImageMime(rawBytes),
        maxRawBytes: maxRawBytes,
        startMaxDim: webStartMaxDim,
      );
      if (webJpeg != null && webJpeg.isNotEmpty) return webJpeg;
    }
    final jpeg = await compress(rawBytes, maxRawBytes: maxRawBytes);
    return ImageThumbnailCompressor.isReencoded(rawBytes, jpeg) ? jpeg : null;
  }

  Future<void> _acceptPhotoBytes({
    required Uint8List analysisBytes,
    required Uint8List thumbnailBytes,
    String mimeType = 'image/jpeg',
    String hint = '',
  }) async {
    final thumbMime = _detectImageMime(thumbnailBytes, fallback: mimeType);
    final detectedAnalysisMime = _detectImageMime(analysisBytes, fallback: mimeType);
    final candidateUrl = 'data:$thumbMime;base64,${base64Encode(thumbnailBytes)}';
    final safeUrl = InputSanitizer.sanitizePhotoDataUrl(candidateUrl);

    if (!mounted) return;
    setState(() {
      _analysisBytes = analysisBytes;
      _analysisMimeType = detectedAnalysisMime;
      _photoBytes = thumbnailBytes.isEmpty ? analysisBytes : thumbnailBytes;
      _photoDataUrl = safeUrl;
      _photoHint = hint;
      _photoNotice = safeUrl.isEmpty
          ? 'Photo analyzed, but its thumbnail could not be attached (unreadable or over the ~80 KB cloud cap). Nutrition macros will still sync.'
          : null;
    });

    await _runAutoAnalysis(
      analysisBytes: analysisBytes,
      mimeType: detectedAnalysisMime,
      hint: hint,
    );
  }

  static String _detectImageMime(Uint8List bytes, {String fallback = 'image/jpeg'}) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    return fallback;
  }

  Future<void> _runAutoAnalysis({
    required Uint8List analysisBytes,
    String mimeType = 'image/jpeg',
    String hint = '',
  }) async {
    final seq = ++_analysisSeq;
    setState(() {
      _analyzing = true;
      _analysis = null;
    });

    try {
      String? idToken;
      try {
        idToken = await widget.store.user?.getIdToken();
      } catch (_) {}

      final result = await widget.store.photoAnalyzer.analyzePhoto(
        imageBytes: analysisBytes,
        mealType: _mealType,
        mimeType: mimeType,
        filenameHint: hint,
        idToken: idToken,
      );

      if (!mounted || seq != _analysisSeq) return;
      setState(() {
        _analysis = result;
        _nameCtrl.text = result.dishName;
        _calCtrl.text = result.calories.round().toString();
        _proCtrl.text = result.proteinG.round().toString();
        _carbCtrl.text = result.carbsG.round().toString();
        _fatCtrl.text = result.fatG.round().toString();
        _matchedSourceLabel = result.sourceLabel;
        if (result.alternatives.isNotEmpty) {
          _suggestions = result.alternatives;
        }
      });
    } catch (_) {
      if (!mounted || seq != _analysisSeq) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not auto-analyze photo. Pick an SG FoodID dish or edit macros below.'),
        ),
      );
    } finally {
      if (mounted && seq == _analysisSeq) {
        setState(() => _analyzing = false);
      }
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
      _analysis = null;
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
    try {
      final food = FoodItem(
        id: 'photo_${DateTime.now().millisecondsSinceEpoch}',
        name: name,
        brand: _matchedSourceLabel,
        source: FoodSource.photo,
        servingLabel: _analysis?.servingLabel ?? '1 meal photo',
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
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save meal entry right now.')),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final liveKcal = InputSanitizer.clampInt(
      InputSanitizer.clampDouble(double.tryParse(_calCtrl.text), 0, 10000) * _servings,
      0,
      15000,
    );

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
                'Snap & Analyze Meal Photo',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                'Take a photo directly with your camera or upload from gallery — dishes and nutrition are identified automatically.',
                style: TextStyle(fontSize: 13, color: context.colors.textSecondary),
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
                        height: 180,
                        fit: BoxFit.cover,
                      ),
                      Positioned(
                        left: 10,
                        right: 10,
                        top: 10,
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (_analysisBytes != null && !_analyzing)
                              FilledButton.tonalIcon(
                                onPressed: () => _runAutoAnalysis(
                                  analysisBytes: _analysisBytes!,
                                  mimeType: _analysisMimeType,
                                  hint: _photoHint,
                                ),
                                icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                                label: const Text('Re-analyze'),
                              ),
                            FilledButton.tonalIcon(
                              onPressed: _takePhotoDirect,
                              icon: const Icon(Icons.camera_alt_rounded, size: 16),
                              label: const Text('Retake'),
                            ),
                            IconButton.filledTonal(
                              tooltip: 'Choose from Gallery',
                              onPressed: () => _pickFromImagePicker(ImageSource.gallery),
                              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                              icon: const Icon(Icons.photo_library_outlined, size: 18),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ] else
                Row(
                  children: [
                    Expanded(
                      flex: 6,
                      child: FilledButton.icon(
                        onPressed: _takePhotoDirect,
                        icon: const Icon(Icons.camera_alt_rounded),
                        label: const Text('Take Photo'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 5,
                      child: OutlinedButton.icon(
                        onPressed: () => _pickFromImagePicker(ImageSource.gallery),
                        icon: Icon(
                          Icons.photo_library_outlined,
                          color: context.colors.accent,
                        ),
                        label: const Text('Gallery'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                        ),
                      ),
                    ),
                  ],
                ),

              if (_photoNotice != null) ...[
                const SizedBox(height: 8),
                Text(
                  _photoNotice!,
                  style: TextStyle(fontSize: 12, color: context.colors.warning),
                ),
              ],

              // Automatic AI Meal Analysis Status & Breakdown Card
              if (_analyzing) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: context.colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.colors.accent.withValues(alpha: 0.45)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.auto_awesome_rounded, size: 16, color: context.colors.accent),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Analyzing meal photo & estimating nutrition...',
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      LinearProgressIndicator(
                        minHeight: 3,
                        color: context.colors.accent,
                      ),
                    ],
                  ),
                ),
              ] else if (_analysis != null) ...[
                const SizedBox(height: 12),
                _AnalysisSummaryCard(result: _analysis!),
              ],

              const SizedBox(height: 14),
              TextField(
                controller: _nameCtrl,
                onChanged: _onNameChanged,
                decoration: const InputDecoration(
                  labelText: 'Identified Dish (editable · HPB SG FoodID)',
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
                          backgroundColor: context.colors.surfaceElevated,
                          side: BorderSide(color: context.colors.border),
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
                  Text(
                    'Portion:',
                    style: TextStyle(fontSize: 12.5, color: context.colors.textSecondary),
                  ),
                  for (final mult in [0.5, 1.0, 1.5, 2.0])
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
                  onPressed: (_saving || _analyzing) ? null : _submit,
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

class _AnalysisSummaryCard extends StatelessWidget {
  const _AnalysisSummaryCard({required this.result});
  final MealPhotoAnalysisResult result;

  @override
  Widget build(BuildContext context) {
    final hasDiagnostic = !result.isCloudAi && (result.diagnosticMessage?.isNotEmpty ?? false);
    final accentColor = result.isCloudAi
        ? context.colors.accent
        : (hasDiagnostic ? context.colors.warning : context.colors.textSecondary);

    final badgeLabel = result.isCloudAi
        ? 'Gemini Vision · ${result.modelUsed.isNotEmpty ? result.modelUsed : 'gemini-2.5-flash'} · ${result.confidence.toUpperCase()} confidence'
        : (hasDiagnostic
            ? 'Gemini Vision Error · Showing Offline Estimate'
            : 'Offline Color Estimate · No Gemini Key Active');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: result.isCloudAi
              ? context.colors.accent.withValues(alpha: 0.55)
              : (hasDiagnostic
                  ? context.colors.warning.withValues(alpha: 0.65)
                  : context.colors.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                result.isCloudAi
                    ? Icons.auto_awesome_rounded
                    : (hasDiagnostic
                        ? Icons.warning_amber_rounded
                        : Icons.insights_rounded),
                size: 16,
                color: accentColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  badgeLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: accentColor,
                  ),
                ),
              ),
            ],
          ),
          if (result.isCloudAi && result.items.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in result.items.take(6))
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: context.colors.background,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: context.colors.border),
                    ),
                    child: Text(
                      '${item.name} · ${item.calories.round()} kcal',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
          ] else if (result.visualCues.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final cue in result.visualCues)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: context.colors.background,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: context.colors.border),
                    ),
                    child: Text(
                      cue,
                      style: TextStyle(fontSize: 11.5, color: context.colors.textSecondary),
                    ),
                  ),
              ],
            ),
          ],
          if (result.notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              result.notes,
              style: TextStyle(
                fontSize: 11.5,
                color: hasDiagnostic ? context.colors.warning : context.colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
