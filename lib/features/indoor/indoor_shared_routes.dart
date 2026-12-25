import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/edition.dart';
import '../../services/ai/ai_client.dart';
import '../../services/providers.dart';
import '../../services/trainer/indoor_route_store.dart';
import '../../ui/components.dart';
import '../../ui/state_views.dart';
import '../account/account_views.dart';
import '../social/report_views.dart';
import 'indoor_providers.dart';
import 'indoor_route_views.dart';

/// Geteilte Strecken aller mit Konto (ohne Punkte, neueste zuerst); `null` ohne Konto.
final sharedRoutesProvider = FutureProvider.autoDispose<List<SharedRoute>?>((ref) async {
  final service = ref.watch(sharedRouteServiceProvider);
  if (!service.isAvailable) return null;
  return service.list();
});

/// Eigene Strecken teilen, die noch nicht geteilt sind (im Hintergrund). Klappt es nicht, beim nächsten Öffnen der
/// Strecken oder nach dem nächsten Import.
Future<void> shareOwnRoutes(WidgetRef ref) async {
  try {
    final service = ref.read(sharedRouteServiceProvider);
    if (!service.isAvailable) return;
    if (await service.shareOwn() > 0) {
      ref
        ..invalidate(indoorRoutesProvider)
        ..invalidate(sharedRoutesProvider);
    }
  } on Object {
    // Siehe oben: nächster Versuch später.
  }
}

/// Was ist passiert, was kann ich tun.
String sharedRouteError(Object error) => switch (error) {
  AINetworkError(:final message) => tr('{0}. Prüfe die Verbindung und versuche es noch einmal.', [message]),
  AIClientError(:final message) => message,
  _ => tr('Die geteilten Strecken sind gerade nicht erreichbar. Prüfe die Verbindung und versuche es noch einmal.'),
};

/// Wer eine Strecke geteilt hat, für die Zeile („von Anna“, „von dir“).
String sharedByLabel(SharedRoute route) => route.mine ? tr('von dir') : tr('von {0}', [route.byName]);

/// Geteilte Strecken, die du noch nicht hast: von anderen oder deine von einem anderen Gerät. Rennen, zu denen schon
/// eine Strecke gespeichert ist, fehlen – die öffnet das Rennen.
List<SharedRoute> missingSharedRoutes(List<SharedRoute> shared, List<SavedIndoorRoute> saved) {
  final have = {
    for (final route in saved) ...[route.id, ?route.sharedId],
  };
  final courses = IndoorRouteStore.byCourse(saved);
  return [
    for (final route in shared)
      if (!have.contains(route.id) && !courses.containsKey(route.courseId)) route,
  ];
}

/// AIronQuads › Strecken › Geteilte Strecken: was andere mit Konto geladen haben. Tippen lädt die Strecke ([onLoad]).
class SharedRoutesSection extends ConsumerStatefulWidget {
  const SharedRoutesSection({super.key, required this.saved, required this.onLoad, required this.onImport, this.busy});

  /// Gespeicherte Strecken (zum Ausblenden der vorhandenen).
  final List<SavedIndoorRoute> saved;
  final ValueChanged<SharedRoute>? onLoad;

  /// Eigene Datei laden (Knopf im leeren Zustand).
  final VoidCallback onImport;

  /// Kennung der Strecke, die gerade lädt.
  final String? busy;

  /// So viele zeigt die Liste, bevor „Alle anzeigen“ kommt.
  static const shown = 15;

  @override
  ConsumerState<SharedRoutesSection> createState() => _SharedRoutesSectionState();
}

class _SharedRoutesSectionState extends ConsumerState<SharedRoutesSection> {
  var _all = false;

  Widget _row(SharedRoute route) => ListTile(
    key: ValueKey('quads:geteilt:${route.id}'),
    enabled: widget.onLoad != null,
    leading: const Icon(Icons.public),
    title: Text(route.title),
    subtitle: Text(
      [
        sharedByLabel(route),
        routeFacts(
          length: route.length,
          gain: route.elevationGain,
          isLoop: route.isLoop,
          time: ref.watch(routeTimeProvider)(route.length, route.elevationGain),
        ),
      ].join(' · '),
    ),
    trailing: widget.busy == route.id
        ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
        : Icon(Icons.download, semanticLabel: tr('Laden')),
    onTap: widget.onLoad == null ? null : () => widget.onLoad!(route),
  );

  @override
  Widget build(BuildContext context) {
    final shared = ref.watch(sharedRoutesProvider);
    return FormSection(
      header: tr('Geteilte Strecken'),
      footer: ref.watch(editionProvider).sharesRoutesByDefault
          ? tr(
              'Strecken, die du lädst, sehen alle mit AIronLudi-Konto – samt Start und Ziel. Einzelne stellst du in der '
              'Vorschau der Strecke auf „Nur für mich“.',
            )
          : tr(
              'Deine Strecken siehst nur du. In der Vorschau einer Strecke kannst du sie für alle mit Konto teilen – samt '
              'Start und Ziel.',
            ),
      children: switch (shared) {
        AsyncData(value: null) => [
          EmptyNotice(
            text: tr('Mit einem Konto siehst du die Strecken der anderen und teilst deine.'),
            action: tr('Anmelden'),
            icon: Icons.public,
            onAction: () => presentAccountAuth(context, AccountAuthMode.login),
          ),
        ],
        AsyncData(:final value?) => switch (missingSharedRoutes(value, widget.saved)) {
          final missing when missing.isEmpty => [
            EmptyNotice(
              text: tr('Keine neuen Strecken von anderen.'),
              action: tr('Eigene Datei laden'),
              icon: Icons.public,
              onAction: widget.onImport,
            ),
          ],
          final missing => [
            for (final route in _all ? missing : missing.take(SharedRoutesSection.shown)) _row(route),
            if (!_all && missing.length > SharedRoutesSection.shown)
              ListTile(
                key: const ValueKey('quads:geteilt-alle'),
                leading: const Icon(Icons.expand_more),
                title: Text(tr('Alle anzeigen ({0})', [missing.length])),
                onTap: () => setState(() => _all = true),
              ),
          ],
        },
        AsyncError(:final error) => [
          ErrorNotice(
            title: tr('Geteilte Strecken nicht geladen'),
            message: sharedRouteError(error),
            onRetry: () => ref.invalidate(sharedRoutesProvider),
          ),
        ],
        _ => [const LoadingNotice()],
      },
    );
  }
}

/// Vorschau einer Strecke › Teilen: bei eigenen Strecken der Schalter „Nur für mich“, sonst wer sie geteilt hat.
class SharedRouteSection extends StatelessWidget {
  const SharedRouteSection({
    super.key,
    required this.saved,
    required this.signedIn,
    required this.onPrivate,
    this.busy = false,
    this.error,
  });

  final SavedIndoorRoute saved;

  /// Mit Konto angemeldet.
  final bool signedIn;
  final ValueChanged<bool> onPrivate;
  final bool busy;
  final String? error;

  String get _status => switch (saved) {
    SavedIndoorRoute(private: true) => tr('Nur auf diesem Telefon'),
    SavedIndoorRoute(sharedId: _?) => tr('Alle mit AIronLudi-Konto sehen und fahren sie'),
    _ when !signedIn => tr('Mit Konto sehen sie alle mit AIronLudi-Konto'),
    _ => tr('Wird geteilt, sobald die Verbindung steht'),
  };

  @override
  Widget build(BuildContext context) => FormSection(
    header: tr('Teilen'),
    children: [
      if (saved.sharedBy case final by?)
        ListTile(
          key: const ValueKey('quads:geteilt-von'),
          leading: const Icon(Icons.public),
          title: Text(by.isEmpty ? tr('Geteilt von jemand anderem') : tr('Geteilt von {0}', [by])),
          subtitle: Text(tr('Löschen entfernt sie nur von diesem Telefon.')),
        )
      else
        SwitchListTile.adaptive(
          key: const ValueKey('quads:nur-fuer-mich'),
          secondary: busy
              ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.lock_outline),
          title: Text(tr('Nur für mich')),
          subtitle: Text(_status),
          value: saved.private,
          onChanged: busy ? null : onPrivate,
        ),
      if (saved.sharedId case final id? when signedIn && !saved.isOwn)
        ListTile(
          key: const ValueKey('quads:strecke-melden'),
          leading: const Icon(Icons.flag_outlined),
          title: Text(tr('Strecke melden')),
          onTap: () => showReportSheet(context, kind: ReportKind.route, id: id),
        ),
      if (error case final error?)
        ErrorNotice(title: tr('Nicht geändert'), message: error, onRetry: () => onPrivate(!saved.private)),
    ],
  );
}
