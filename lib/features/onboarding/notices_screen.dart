import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';

/// Die Hinweise selbst, auch zum Nachlesen unter „Rechtliches“. Ändert sich ihr Inhalt, `ConsentKind.notices` erhöhen:
/// Dann zeigt die App sie allen noch einmal.
class NoticesList extends StatelessWidget {
  const NoticesList({super.key});

  static List<(String symbol, Color color, String title, String text)> get notices => [
    (
      'heart.fill',
      AppPalette.teal,
      tr('Kein ärztlicher Rat'),
      tr(
        'Die App ist ein Tagebuch mit Empfehlungen für gesunde Erwachsene. Sie ist kein Medizinprodukt und stellt keine '
        'Diagnosen. Puls, Schlaf und andere Messwerte können ungenau sein. Frag bei Beschwerden, Vorerkrankungen, '
        'Medikamenten, Schwangerschaft oder einer Essstörung zuerst ärztlich nach.',
      ),
    ),
    (
      'figure.run',
      AppPalette.deepOrange,
      tr('Training abbrechen, wenn etwas nicht stimmt'),
      tr(
        'Hör bei Schmerzen, Schwindel, Atemnot oder Druck in der Brust sofort auf. Im Notfall wähle 112. Pläne und '
        'Gewichte sind Vorschläge: Du entscheidest, was du dir zutraust.',
      ),
    ),
    (
      'fork.knife',
      AppPalette.purple,
      tr('Bei Allergien die Packung lesen'),
      tr(
        'Nährwerte, Zutaten und Rezepte können falsch oder unvollständig sein, auch nach dem Scannen eines Barcodes. '
        'Verlass dich bei Allergien und Unverträglichkeiten nur auf die Packung.',
      ),
    ),
    (
      'bicycle',
      AppPalette.indigo,
      tr('Auf den Verkehr achten'),
      tr(
        'Karten, Strecken und Ansagen können Fehler haben. Es gelten die Verkehrsregeln und was du vor Ort siehst. Bedien '
        'das Telefon nur im Stehen.',
      ),
    ),
    (
      'wand.and.stars',
      AppPalette.teal,
      tr('Die KI kann sich irren'),
      tr('Antworten, Pläne und Schätzungen der KI entstehen automatisch. Prüfe sie, bevor du dich darauf verlässt.'),
    ),
  ];

  @override
  Widget build(BuildContext context) => FormSection(
    children: [
      for (final (symbol, color, title, text) in notices)
        ListTile(
          leading: ExcludeSemantics(
            child: SportIcon(symbol: symbol, color: color, size: 32),
          ),
          title: Text(title),
          subtitle: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
    ],
  );
}

/// „Wichtige Hinweise“ vor der ersten Nutzung, in jeder Ausgabe. Weiter geht es erst am Ende des Textes: Bis dahin blättert
/// der Knopf nur, so klappt es auch mit VoiceOver und großer Schrift.
class NoticesScreen extends ConsumerStatefulWidget {
  const NoticesScreen({super.key});

  @override
  ConsumerState<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends ConsumerState<NoticesScreen> {
  final _scroll = ScrollController();
  bool _read = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _check(ScrollMetrics metrics) {
    if (!_read && metrics.extentAfter < 8) {
      // Meldungen kommen auch während des Layouts.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _read = true);
      });
    }
    return false;
  }

  void _next() {
    if (_read) {
      ref.read(coachSettingsProvider).grant(ConsentKind.notices);
      return;
    }
    final position = _scroll.position;
    final target = (position.pixels + position.viewportDimension * 0.8).clamp(0.0, position.maxScrollExtent);
    _scroll.animateTo(target, duration: LiquidMotion.medium, curve: Curves.easeInOut);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Wichtige Hinweise')), automaticallyImplyLeading: false),
    body: NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) => _check(notification.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) => _check(notification.metrics),
        // Keine faule Liste: Ihre geschätzte Länge könnte das Ende zu früh melden.
        child: SingleChildScrollView(
          controller: _scroll,
          child: const Padding(
            padding: EdgeInsets.only(bottom: LiquidSpacing.l),
            child: NoticesList(),
          ),
        ),
      ),
    ),
    bottomNavigationBar: SafeArea(
      minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        onPressed: _next,
        child: Text(_read ? tr('Gelesen und verstanden') : tr('Weiterlesen')),
      ),
    ),
  );
}
