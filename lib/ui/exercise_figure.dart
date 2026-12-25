import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'figure_renderer.dart';
import 'liquid.dart';

/// Animierte 3D-Figur zu einer Kraftübung. Seitlich wischen dreht die Ansicht, ein Knopf hält an. Nach [cycles]
/// Wiederholungen bleibt sie stehen (schont den Akku); bei „Bewegung reduzieren“ läuft sie nur auf Knopfdruck.
class ExerciseFigure extends StatefulWidget {
  const ExerciseFigure({
    super.key,
    required this.motion,
    required this.involvement,
    required this.label,
    this.height = 280,
    this.cycles = 10,
    this.color,
  });

  final ExerciseMotion motion;

  /// Beanspruchung je Muskel (0–1) für die Einfärbung.
  final Map<Muscle, double> involvement;

  /// Beschreibung für Bildschirmleser.
  final String label;

  /// Höhe; `null`: füllt den Platz, den der umgebende Baustein vorgibt.
  final double? height;
  final int cycles;

  /// Farbe der hervorgehobenen Muskeln, sonst die der Kraftübungen.
  final Color? color;

  @override
  State<ExerciseFigure> createState() => _ExerciseFigureState();
}

class _ExerciseFigureState extends State<ExerciseFigure> with TickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late final AnimationController _turning = AnimationController(vsync: this, duration: LiquidMotion.medium)
    ..addListener(_turn);
  late FigureRenderer _renderer = FigureRenderer(widget.motion, widget.involvement);

  /// Verstrichene Zeit im Ablauf (Sekunden); `null`: Standbild in der Schlüsselhaltung.
  final _time = ValueNotifier<double?>(null);
  late final _view = ValueNotifier<double>(widget.motion.view);
  double _from = 0;
  double _to = 0;
  double _start = 0;
  bool _begun = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _ticker.stop();
      if (!_begun) _time.value = null;
    } else if (!_begun) {
      _play();
    }
    _begun = true;
  }

  @override
  void didUpdateWidget(ExerciseFigure old) {
    super.didUpdateWidget(old);
    final changed = !identical(old.motion, widget.motion);
    if (changed || !_same(old.involvement, widget.involvement)) {
      _renderer = FigureRenderer(widget.motion, widget.involvement);
    }
    if (!changed) return;
    _view.value = widget.motion.view;
    _ticker.stop();
    _time.value = null;
    if (!MediaQuery.disableAnimationsOf(context)) _play();
  }

  static bool _same(Map<Muscle, double> a, Map<Muscle, double> b) =>
      a.length == b.length && a.entries.every((entry) => b[entry.key] == entry.value);

  @override
  void dispose() {
    _ticker.dispose();
    _turning.dispose();
    _time.dispose();
    _view.dispose();
    super.dispose();
  }

  double get _length => widget.motion.tempo.cycle * widget.cycles;

  void _tick(Duration elapsed) {
    final time = _start + elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (time >= _length) {
      _ticker.stop();
      // Am Ende die Schlüsselhaltung zeigen: Sie erklärt die Übung auch als Standbild.
      setState(() => _time.value = null);
    } else {
      _time.value = time;
    }
  }

  void _play() {
    _start = _time.value ?? 0;
    _ticker.start();
  }

  void _toggle() => setState(() => _ticker.isActive ? _ticker.stop() : _play());

  void _turn() => _view.value = _from + (_to - _from) * Curves.easeInOut.transform(_turning.value);

  void _quarter() {
    // Während einer laufenden Vierteldrehung vom geplanten Ende aus weiter.
    _to = (_turning.isAnimating ? _to : _view.value) + 90;
    _from = _view.value;
    MediaQuery.disableAnimationsOf(context) ? _view.value = _to : _turning.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final running = _ticker.isActive;
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      // Hohe Geräte (Kabelturm) enden am Rand der Fläche, statt in den Text darüber zu ragen.
      child: Stack(
        children: [
          Positioned.fill(
            child: Semantics(
              label: widget.label,
              image: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onHorizontalDragStart: (_) => _turning.stop(),
                onHorizontalDragUpdate: (details) => _view.value -= details.delta.dx * 0.6,
                // Rechts bleibt Platz für die Knöpfe.
                child: ClipRect(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12, right: 48),
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _FigurePainter(
                          renderer: _renderer,
                          time: _time,
                          view: _view,
                          colors: FigureColors.of(context, effort: widget.color),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 4,
            bottom: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(onPressed: _quarter, tooltip: tr('Ansicht drehen'), icon: const Icon(Icons.threesixty)),
                IconButton(
                  onPressed: _toggle,
                  tooltip: running ? tr('Animation anhalten') : tr('Animation abspielen'),
                  icon: Icon(running ? Icons.pause_circle_outline : Icons.play_circle_outline),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FigurePainter extends CustomPainter {
  _FigurePainter({required this.renderer, required this.time, required this.view, required this.colors})
    : super(repaint: Listenable.merge([time, view]));

  final FigureRenderer renderer;
  final ValueNotifier<double?> time;
  final ValueNotifier<double> view;
  final FigureColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final tempo = renderer.motion.tempo;
    renderer.paint(
      canvas,
      size,
      phase: switch (time.value) {
        final seconds? => tempo.phase(seconds),
        null => tempo.key,
      },
      view: view.value,
      colors: colors,
    );
  }

  @override
  bool shouldRepaint(_FigurePainter old) => old.renderer != renderer || old.colors != colors;
}

/// Kleines Standbild der Übung für Listen. Die Bilder entstehen nacheinander über mehrere Einzelbilder verteilt, damit
/// lange Listen beim Öffnen nicht stocken, und bleiben danach im Speicher.
class ExerciseThumbnail extends StatefulWidget {
  const ExerciseThumbnail({super.key, required this.motion, required this.involvement, this.size = 52, this.color});

  final ExerciseMotion motion;
  final Map<Muscle, double> involvement;
  final double size;
  final Color? color;

  @override
  State<ExerciseThumbnail> createState() => _ExerciseThumbnailState();
}

class _ExerciseThumbnailState extends State<ExerciseThumbnail> {
  ui.Image? _image;
  (ExerciseMotion, FigureColors, double)? _key;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _request();
  }

  @override
  void didUpdateWidget(ExerciseThumbnail old) {
    super.didUpdateWidget(old);
    _request();
  }

  @override
  void dispose() {
    _Thumbnails.waiting.remove(this);
    super.dispose();
  }

  void _request() {
    final pixels = widget.size * math.min(3, MediaQuery.devicePixelRatioOf(context));
    final key = (widget.motion, FigureColors.of(context, effort: widget.color), pixels);
    if (key == _key) return;
    _key = key;
    _image = _Thumbnails.images[key];
    if (_image == null) _Thumbnails.enqueue(this);
  }

  Future<void> _render() async {
    final key = _key!;
    final (motion, colors, pixels) = key;
    final recorder = ui.PictureRecorder();
    FigureRenderer(motion, widget.involvement).paint(
      Canvas(recorder),
      Size.square(pixels),
      phase: motion.tempo.key,
      view: motion.view,
      colors: colors,
      shadow: false,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(pixels.round(), pixels.round());
    picture.dispose();
    _Thumbnails.images[key] = image;
    if (mounted && _key == key) setState(() => _image = image);
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: widget.size,
      child: _image == null ? null : RawImage(image: _image, fit: BoxFit.contain),
    ),
  );
}

/// Warteschlange und Speicher der Vorschaubilder. Der Inhalt hängt nur an der Bibliothek, nicht am Benutzer.
abstract final class _Thumbnails {
  static final images = <(ExerciseMotion, FigureColors, double), ui.Image>{};
  static final waiting = LinkedHashSet<_ExerciseThumbnailState>.identity();
  static bool _scheduled = false;

  /// Rechenzeit je Einzelbild.
  static const _budget = Duration(milliseconds: 5);

  static void enqueue(_ExerciseThumbnailState state) {
    waiting.add(state);
    _schedule();
  }

  static void _schedule() {
    if (_scheduled || waiting.isEmpty) return;
    _scheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _scheduled = false;
      final watch = Stopwatch()..start();
      while (waiting.isNotEmpty && watch.elapsed < _budget) {
        final next = waiting.first;
        waiting.remove(next);
        next._render();
      }
      _schedule();
    });
  }
}
