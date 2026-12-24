import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../models/nutrition_models.dart';
import '../theme/app_theme.dart';

/// One logged food on the Today screen, led by its photo when it has one.
///
/// Foods logged without a photo (barcode, search, saved) show a tinted icon
/// tile in the photo's place so the list keeps one rhythm.
class MealEntryCard extends StatefulWidget {
  const MealEntryCard({
    super.key,
    required this.entry,
    required this.tint,
    required this.onDelete,
  });

  final MealEntry entry;

  /// Colour of the meal this food belongs to; tints the icon tile.
  final Color tint;
  final VoidCallback onDelete;

  /// Decodes a `data:` URL into image bytes, or null when it is not one.
  @visibleForTesting
  static Uint8List? decodePhoto(String dataUrl) {
    final comma = dataUrl.indexOf(',');
    if (comma == -1) return null;
    try {
      final bytes = base64Decode(dataUrl.substring(comma + 1));
      return bytes.isEmpty ? null : bytes;
    } on FormatException {
      return null;
    }
  }

  @override
  State<MealEntryCard> createState() => _MealEntryCardState();
}

class _MealEntryCardState extends State<MealEntryCard> {
  Uint8List? _photo;

  @override
  void initState() {
    super.initState();
    _photo = MealEntryCard.decodePhoto(widget.entry.photoDataUrl);
  }

  @override
  void didUpdateWidget(MealEntryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.photoDataUrl != widget.entry.photoDataUrl) {
      _photo = MealEntryCard.decodePhoto(widget.entry.photoDataUrl);
    }
  }

  IconData get _sourceIcon {
    switch (widget.entry.source) {
      case FoodSource.photo:
        return Icons.camera_alt_outlined;
      case FoodSource.barcode:
      case FoodSource.openFoodFacts:
        return Icons.qr_code_2_rounded;
      case FoodSource.custom:
        return Icons.bookmark_outline_rounded;
      case FoodSource.sgFoodId:
        return Icons.restaurant_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final entry = widget.entry;
    final photo = _photo;

    final details = Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      child: Row(
        children: [
          if (photo == null) ...[
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: widget.tint.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(_sourceIcon, color: widget.tint, size: 24),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.foodName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${entry.calories.round()} kcal',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: colors.accent,
                      ),
                    ),
                    _MacroTag(
                      color: colors.protein,
                      text: 'P ${entry.proteinG.round()}g',
                    ),
                    _MacroTag(
                      color: colors.carbs,
                      text: 'C ${entry.carbsG.round()}g',
                    ),
                    _MacroTag(
                      color: colors.fat,
                      text: 'F ${entry.fatG.round()}g',
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove meal',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: widget.onDelete,
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 20,
              color: colors.textMuted,
            ),
          ),
        ],
      ),
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (photo != null)
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Image.memory(
                photo,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                semanticLabel: 'Photo of ${entry.foodName}',
                errorBuilder: (context, error, stack) => ColoredBox(
                  color: colors.surfaceElevated,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: colors.textMuted,
                  ),
                ),
              ),
            ),
          details,
        ],
      ),
    );
  }
}

class _MacroTag extends StatelessWidget {
  const _MacroTag({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: context.colors.textSecondary,
          ),
        ),
      ],
    );
  }
}
