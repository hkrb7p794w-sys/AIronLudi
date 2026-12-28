import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/error_text.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';

String _errorText(Object error) => userErrorText(error, tr('Das hat nicht geklappt. Bitte versuche es noch einmal.'));

/// Fragt nach dem Grund und meldet den Inhalt. `true`, wenn die Meldung angekommen ist.
Future<bool> showReportSheet(BuildContext context, {required ReportKind kind, required String id}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _ReportSheet(kind: kind, id: id),
  );
  if (sent != true) return false;
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(tr('Gemeldet. Danke, wir prüfen das.'))));
  }
  return true;
}

class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet({required this.kind, required this.id});

  final ReportKind kind;
  final String id;

  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  ReportReason? _sending;
  String? _error;

  Future<void> _send(ReportReason reason) async {
    setState(() {
      _sending = reason;
      _error = null;
    });
    try {
      await ref.read(reportServiceProvider).report(widget.kind, widget.id, reason);
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = null;
        _error = userErrorText(error, tr('Bitte versuche es noch einmal.'));
      });
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 0, LiquidSpacing.page, LiquidSpacing.s),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: LiquidSpacing.xs,
              children: [
                Text(tr('{0} melden', [widget.kind.title]), style: AppText.title(context)),
                Text(
                  tr('Was stimmt nicht? Die andere Person erfährt nichts davon.'),
                  style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                ),
                if (_error case final notice?)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      tr('Nicht gemeldet. {0}', [notice]),
                      style: AppText.footnote(context).copyWith(color: AppColors.of(context).alert),
                    ),
                  ),
              ],
            ),
          ),
          for (final reason in ReportReason.values)
            ListTile(
              key: ValueKey('melden:${reason.name}'),
              enabled: _sending == null,
              title: Text(reason.title),
              trailing: _sending == reason
                  ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : null,
              onTap: () => _send(reason),
            ),
        ],
      ),
    ),
  );
}

/// Offene Meldungen für das Konto des Betreibers: Inhalt entfernen oder behalten.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  List<ContentReport>? _reports;
  String? _error;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() => _run(() async {});

  Future<void> _resolve(ContentReport report, {required bool remove, bool suspend = false}) =>
      _run(() => ref.read(reportServiceProvider).resolve(report, remove: remove, suspend: suspend));

  Future<void> _confirmSuspend(ContentReport report) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('@{0} sperren?', [report.author.username])),
        content: Text(
          tr('Der gemeldete Inhalt wird entfernt. Die Person wird abgemeldet und kann sich nicht mehr anmelden.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Konto sperren'), style: TextStyle(color: AppColors.of(context).alert)),
          ),
        ],
      ),
    );
    if (ok ?? false) await _resolve(report, remove: true, suspend: true);
  }

  /// Führt [action] aus und lädt die Liste neu.
  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      final reports = await ref.read(reportServiceProvider).open();
      if (mounted) setState(() => _reports = reports);
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmRemove(ContentReport report) async {
    final isPerson = report.kind == ReportKind.person;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isPerson ? tr('Namen zurücksetzen?') : tr('{0} für alle entfernen?', [report.kind.title])),
        content: isPerson ? Text(tr('Statt des Anzeigenamens erscheint der Benutzername. Das Konto bleibt.')) : null,
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              isPerson ? tr('Zurücksetzen') : tr('Entfernen'),
              style: TextStyle(color: AppColors.of(context).alert),
            ),
          ),
        ],
      ),
    );
    if (ok ?? false) await _resolve(report, remove: true);
  }

  Widget _section(ContentReport report) => FormSection(
    children: [
      ListTile(
        title: Text(report.excerpt.isEmpty ? tr('{0} ohne Text', [report.kind.title]) : report.excerpt),
        subtitle: Text(
          [
            tr('{0} von {1} (@{2})', [report.kind.title, report.author.displayName, report.author.username]),
            '${report.count == 1 ? tr('1 Meldung') : tr('{0} Meldungen', [report.count])}: '
                '${report.reasons.map((reason) => reason.title).join(', ')}',
          ].join('\n'),
        ),
      ),
      ListTile(
        enabled: !_busy,
        title: Text(
          report.kind == ReportKind.person ? tr('Namen zurücksetzen') : tr('Für alle entfernen'),
          style: TextStyle(color: AppColors.of(context).alert),
        ),
        onTap: () => _confirmRemove(report),
      ),
      ListTile(
        enabled: !_busy,
        title: Text(tr('Konto sperren'), style: TextStyle(color: AppColors.of(context).alert)),
        onTap: () => _confirmSuspend(report),
      ),
      ListTile(enabled: !_busy, title: Text(tr('Ist in Ordnung')), onTap: () => _resolve(report, remove: false)),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Meldungen'))),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (_error case final error?)
          FormSection(
            children: [ErrorNotice(title: tr('Das hat nicht geklappt'), message: error, busy: _busy, onRetry: _load)],
          ),
        ...switch (_reports) {
          null when _error != null => const [],
          null => [
            FormSection(children: [LoadingNotice(text: tr('Meldungen werden geladen …'))]),
          ],
          [] => [
            FormSection(
              children: [
                EmptyNotice(
                  text: tr('Keine offenen Meldungen.'),
                  action: tr('Aktualisieren'),
                  icon: Icons.refresh,
                  onAction: _load,
                ),
              ],
            ),
          ],
          final reports => reports.map(_section),
        },
      ],
    ),
  );
}
