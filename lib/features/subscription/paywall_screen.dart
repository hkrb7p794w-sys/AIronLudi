import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/store/app_store.dart';
import '../../services/store/subscription_service.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';

/// Kaufbildschirm der Store-Ausgabe: ein Abo mit allem, jährlich oder monatlich. Die Überschrift nennt, was die Person
/// gerade angetippt hat.
class PaywallScreen extends ConsumerStatefulWidget {
  const PaywallScreen({super.key, this.feature});

  final PlusFeature? feature;

  /// Öffnet den Kaufbildschirm; `true`, wenn das Abo danach läuft.
  static Future<bool> show(BuildContext context, [PlusFeature? feature]) async =>
      await Navigator.of(
        context,
        rootNavigator: true,
      ).push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => PaywallScreen(feature: feature))) ??
      false;

  static String headline(PlusFeature? feature) => switch (feature) {
    PlusFeature.exercises => tr('Alle {0} Übungen freischalten', [ExerciseLibrary.all.length]),
    PlusFeature.motions => tr('Jede Übung in 3D ansehen'),
    PlusFeature.routines => tr('So viele Trainingspläne, wie du willst'),
    PlusFeature.customExercises => tr('So viele eigene Übungen, wie du willst'),
    PlusFeature.gymHistory => tr('Deinen ganzen Verlauf ansehen'),
    PlusFeature.progression => tr('Steigerung für jede Übung'),
    PlusFeature.muscleMap => tr('Muskelkarte freischalten'),
    PlusFeature.gymPlan => tr('Neue Trainingspläne von der KI'),
    PlusFeature.endurancePlan => tr('Ein Plan, der sich dir anpasst'),
    PlusFeature.trainingTargets => tr('Tagesziel passend zum Training'),
    PlusFeature.indoor => tr('{0} freischalten (Beta)', [AppTerms.indoor]),
    PlusFeature.coach => tr('Mehr aus der KI holen'),
    null => tr('Alles freischalten'),
  };

  static List<String> get benefits => [
    tr('Steigerung für jede Übung statt nur für eine'),
    tr('Unbegrenzt Pläne, kompletter Verlauf, Muskelkarte'),
    tr('Trainingsplan, der sich deiner Erholung anpasst'),
    tr('Kalorien und Makros passend zum Training'),
    tr('Bis zu 20 KI-Anfragen am Tag'),
    tr('{0}: Smart-Trainer steuern (Beta)', [AppTerms.indoor]),
  ];

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  /// `null`, solange der Store antwortet.
  List<PlanOffer>? _offers;
  String? _loadError;
  PlanPeriod _period = PlanPeriod.yearly;
  bool _working = false;
  String? _message;
  bool _messageIsError = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final offers = await ref.read(subscriptionProvider).offers();
      if (!mounted) return;
      setState(() {
        _offers = offers;
        if (!offers.any((offer) => offer.period == _period)) _period = offers.first.period;
      });
    } on Object catch (error) {
      if (mounted) setState(() => _loadError = _text(error));
    }
  }

  String _text(Object error) => error is StoreException
      ? error.message
      : tr('Der Store ist gerade nicht erreichbar. Prüfe deine Verbindung und versuche es noch einmal.');

  void _show(String? message, {bool error = false}) => setState(() {
    _working = false;
    _message = message;
    _messageIsError = error;
  });

  Future<void> _buy() async {
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      await ref.read(subscriptionProvider).buy(_period);
    } on Object catch (error) {
      if (mounted) _show(_text(error), error: true);
    }
  }

  Future<void> _restore() async {
    setState(() {
      _working = true;
      _message = null;
    });
    final active = await ref.read(subscriptionProvider).restore();
    // Gefunden: Der Bildschirm schließt über [_changed].
    if (!mounted || (active ?? false)) return;
    _show(
      active == null
          ? tr('Der Store hat nicht geantwortet. Bitte versuche es noch einmal.')
          : tr('Zu diesem Store-Konto gibt es kein laufendes Abo.'),
      error: active == null,
    );
  }

  /// Neuer Stand vom Store: Abo läuft, Kauf abgebrochen oder noch offen.
  void _changed(SubscriptionService service) {
    if (!mounted) return;
    if (service.plan == AppPlan.plus) {
      if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      unawaited(HapticFeedback.mediumImpact());
      Navigator.of(context).pop(true);
      messenger?.showSnackBar(SnackBar(content: Text(tr('Dein Abo läuft. Alles ist freigeschaltet.'))));
      return;
    }
    switch (service.lastEvent) {
      case StoreEvent.pending:
        _show(tr('Der Kauf wartet noch auf eine Freigabe. Sobald sie da ist, wird alles freigeschaltet.'));
      case StoreEvent.cancelled:
        _show(null);
      case StoreEvent.failed:
        _show(tr('Der Kauf hat nicht geklappt. Bitte versuche es noch einmal.'), error: true);
      case StoreEvent.purchased || null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(subscriptionProvider, (_, service) => _changed(service));
    final muted = AppColors.muted(context);
    final offers = _offers;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: tr('Schließen'),
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 4, LiquidSpacing.page, 16),
          children: [
            Semantics(
              header: true,
              // Wie Apples größte Überschrift wächst sie begrenzt mit, sonst zerfallen Wörter auf kleinen Telefonen.
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.6,
                child: Builder(
                  builder: (context) =>
                      Text(PaywallScreen.headline(widget.feature), style: AppText.largeTitle(context)),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              widget.feature == null
                  ? tr('Ein Abo, keine Zusatzkosten.')
                  : tr('Und alles andere gleich mit. Ein Abo, keine Zusatzkosten.'),
              style: AppText.body(context).copyWith(color: muted),
            ),
            const SizedBox(height: 16),
            const _Benefits(),
            const SizedBox(height: 16),
            if (_loadError case final error?)
              _LoadError(text: error, onRetry: () => unawaited(_load()))
            else if (offers == null)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: CircularProgressIndicator(semanticsLabel: tr('Preise werden geladen'))),
              )
            else
              ..._purchase(context, offers),
            if (_message case final message?)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: AppText.callout(context)
                        .copyWith(color: _messageIsError ? AppColors.of(context).alert : null),
                  ),
                ),
              ),
            const SizedBox(height: 4),
            _Links(onRestore: _working ? null : () => unawaited(_restore())),
          ],
        ),
      ),
    );
  }

  List<Widget> _purchase(BuildContext context, List<PlanOffer> offers) {
    final selected = offers.firstWhere((offer) => offer.period == _period);
    final price = '${selected.priceText} ${selected.period.per}';
    final trial = selected.trialDays;
    return [
      for (final offer in offers) ...[
        _OfferCard(
          offer: offer,
          selected: offer.period == _period,
          onTap: _working ? null : () => setState(() => _period = offer.period),
        ),
        const SizedBox(height: 10),
      ],
      const SizedBox(height: 4),
      FilledButton(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        onPressed: _working ? null : () => unawaited(_buy()),
        child: _working
            ? SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, semanticsLabel: tr('Bitte warten')),
              )
            : Text(
                trial > 0 ? tr('{0} Tage kostenlos testen', [trial]) : tr('{0} abonnieren', [selected.period.title]),
                textAlign: TextAlign.center,
              ),
      ),
      const SizedBox(height: 10),
      Text(
        tr(
          '{0} Verlängert sich automatisch, jederzeit in den '
          'Store-Einstellungen kündbar.',
          [
            trial > 0 ? tr('Danach {0}.', [price]) : '$price.',
          ],
        ),
        textAlign: TextAlign.center,
        style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
      ),
    ];
  }
}

class _Benefits extends StatelessWidget {
  const _Benefits();

  @override
  Widget build(BuildContext context) => LiquidSurface(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        children: [
          for (final text in PaywallScreen.benefits)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Icon(Icons.check, size: 22, color: Theme.of(context).colorScheme.primary),
                  Expanded(child: Text(text, style: AppText.body(context))),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

/// Eine Laufzeit mit Preis. Bei großer Schrift steht der Preis unter dem Text statt daneben.
class _OfferCard extends StatelessWidget {
  const _OfferCard({required this.offer, required this.selected, required this.onTap});

  final PlanOffer offer;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = AppText.footnote(context).copyWith(color: scheme.onSurfaceVariant);
    final strong = AppText.headline(context).copyWith(fontWeight: FontWeight.w600);
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 13;
    final detail = switch (offer) {
      PlanOffer(:final trialDays) when trialDays > 0 => tr('{0} Tage kostenlos, danach {1} {2}', [
        trialDays,
        offer.priceText,
        offer.period.per,
      ]),
      PlanOffer(period: PlanPeriod.monthly) => tr('Ohne Testphase'),
      _ => tr('Eine Zahlung im Jahr'),
    };
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(offer.period.title, style: strong),
        const SizedBox(height: 2),
        Text(detail, style: small),
      ],
    );
    final price = Column(
      crossAxisAlignment: stacked ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        Text(offer.priceText, style: strong),
        if (offer.perMonth case final perMonth?) ...[
          const SizedBox(height: 2),
          Text(tr('{0} im Monat', [perMonth]), style: small),
        ],
      ],
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(LiquidRadii.card),
            onTap: onTap,
            child: LiquidSurface(
              shadow: false,
              child: Container(
                constraints: const BoxConstraints(minHeight: 64),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(LiquidRadii.card),
                  border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant, width: 2),
                ),
                child: stacked
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [text, const SizedBox(height: 8), price],
                      )
                    : Row(
                        children: [
                          Expanded(child: text),
                          const SizedBox(width: 12),
                          price,
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => LiquidSurface(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Text(text, textAlign: TextAlign.center, style: AppText.body(context)),
          const SizedBox(height: 8),
          TextButton(onPressed: onRetry, child: Text(tr('Erneut versuchen'))),
        ],
      ),
    ),
  );
}

/// Wiederherstellen, Nutzungsbedingungen und Datenschutz; Apple verlangt alle drei auf diesem Bildschirm.
class _Links extends ConsumerWidget {
  const _Links({required this.onRestore});

  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final links = ref.watch(legalLinksProvider);
    void open(String url) => unawaited(launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication));
    final style = TextButton.styleFrom(
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      textStyle: AppText.footnote(context),
    );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      children: [
        TextButton(style: style, onPressed: onRestore, child: Text(tr('Käufe wiederherstellen'))),
        if (links.terms.isNotEmpty)
          TextButton(style: style, onPressed: () => open(links.terms), child: Text(tr('Nutzungsbedingungen'))),
        if (links.privacy.isNotEmpty)
          TextButton(style: style, onPressed: () => open(links.privacy), child: Text(tr('Datenschutz'))),
      ],
    );
  }
}
