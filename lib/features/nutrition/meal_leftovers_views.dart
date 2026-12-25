import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../services/providers.dart';
import 'capture_views.dart';
import 'nutrition_controller.dart';

/// Woher das Reste-Foto kommt (in Tests ersetzbar).
final leftoverPhotoProvider = Provider<Future<Uint8List?> Function(ImageSource source)>((ref) => pickMealPhoto);

/// „Reste fotografieren“ (Wunsch vom 21.12.2026): Nach dem Essen den Teller fotografieren; die KI schätzt, was übrig
/// ist, und die App zieht es von der ursprünglichen Menge ab. Mit „100 %“ darüber lässt es sich zurücknehmen.
class LeftoversTile extends ConsumerStatefulWidget {
  const LeftoversTile({super.key, required this.items, required this.controller, required this.onChanged});

  final List<MealItem> items;
  final NutritionController controller;
  final ValueChanged<List<MealItem>> onChanged;

  @override
  ConsumerState<LeftoversTile> createState() => _LeftoversTileState();
}

class _LeftoversTileState extends ConsumerState<LeftoversTile> {
  bool _working = false;
  String? _result;

  Future<void> _run(ImageSource source) async {
    final photo = await ref.read(leftoverPhotoProvider)(source);
    if (photo == null || !mounted) return;
    setState(() {
      _working = true;
      _result = null;
    });
    final result = await widget.controller.leftovers(widget.items, photo);
    if (!mounted) return;
    setState(() {
      _working = false;
      _result = result == null
          ? tr('Das hat nicht geklappt: {0}. Bitte erneut versuchen.', [
              widget.controller.errorMessage ?? tr('unbekannter Fehler'),
            ])
          : [result.summary, if (result.hint.isNotEmpty) result.hint].join(' ');
    });
    widget.controller.errorMessage = null;
    if (result != null) widget.onChanged(result.items);
  }

  Future<void> _choose() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(tr('Reste fotografieren')),
              onTap: () => Navigator.of(context).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(tr('Foto aus der Mediathek')),
              onTap: () => Navigator.of(context).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source != null) await _run(source);
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(aiClientProvider).allows('meal_leftovers')) return const SizedBox.shrink();
    return ListTile(
      key: const ValueKey('nutrition:reste'),
      leading: _working
          ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.no_food_outlined),
      title: Text(_working ? tr('Reste werden geschätzt …') : tr('Reste fotografieren')),
      subtitle: Text(
        _result ?? tr('Nicht aufgegessen? Foto vom Teller nach dem Essen – übrig Gebliebenes wird abgezogen.'),
      ),
      onTap: _working ? null : _choose,
    );
  }
}
