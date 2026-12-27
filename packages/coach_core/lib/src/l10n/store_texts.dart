/// Eigene Fassungen der Store-Ausgabe für Texte, die in der privaten App den Betrieb (Worker, App-Token, SideStore)
/// erklären: Schlüssel ist der deutsche Text der privaten App. `store_texts_test.dart` prüft, dass keiner fehlt.
const storeTexts = <String, ({String de, String en})>{
  'Drei Ringe mit Ampelfarben; Belastung auf einer Skala von 0 bis {0}.': (
    de: 'Schlaf, Erholung und Belastung mit Ampelfarben; Belastung auf einer Skala von 0 bis {0}.',
    en: 'Sleep, recovery and load in traffic-light colours; load on a scale from 0 to {0}.',
  ),
  // Anmeldung und Server
  'KI-Worker ist nicht eingerichtet (Adresse und App-Token in den Einstellungen).': _account,
  'Der Worker hat das App-Token abgelehnt.': (
    de: 'Deine Anmeldung gilt nicht mehr. Bitte melde dich unter „Ich“ neu an.',
    en: 'You are no longer signed in. Please sign in again under “Me”.',
  ),
  'Die Worker-Adresse muss mit https:// beginnen.': (
    de: 'Die Serveradresse ist ungültig.',
    en: 'The server address is not valid.',
  ),
  'Unerwartete Antwort des Workers.': _unexpected,
  'Antwort des Workers unvollständig.': _unexpected,
  'Antwort des Workers unlesbar – später noch einmal versuchen.': _unexpected,
  'Der Worker kennt Meldungen noch nicht. Bitte den Worker aktualisieren (ab Version 0.17.0).': _later,
  'Der Worker kennt Events noch nicht. Bitte den Worker aktualisieren (ab Version 0.10.0).': _later,
  'Der Worker kennt geteilte Strecken noch nicht. Bitte den Worker aktualisieren (ab Version 0.9.0).': _later,
  'Der Worker kennt geteilte Workouts noch nicht. Bitte den Worker aktualisieren (ab Version 0.14.0).': _later,
  'Der KI-Worker unterstützt eigene Claude-Keys noch nicht. Bitte den Worker aktualisieren (ab Version 0.7.0).': _later,
  'Der KI-Worker kennt die automatische Suche noch nicht. Bitte den Worker aktualisieren (ab Version 0.8.0).': _later,
  'Worker ist nicht konfiguriert (COACH_APP_TOKEN fehlt)': _later,
  'Rundwege sind im Worker nicht eingerichtet (ORS_API_KEY fehlt)': _later,
  'Kartenkacheln sind im Worker nicht eingerichtet': _later,
  'Der Worker meldet keine Anbieterliste (ältere Version).': _later,
  // KI und Funktionen mit Konto
  'Für die KI-Analyse den KI-Worker in den Einstellungen einrichten.': _account,
  'Für den Chat brauche ich den KI-Worker – richte ihn in den Einstellungen ein.': _account,
  'Dafür den KI-Worker in den Einstellungen einrichten.': _account,
  'Dafür ist der eigene Worker nötig (Ich › Technik › KI-Worker).': _account,
  'Dafür muss der KI-Worker eingerichtet sein (Ich › Technik › KI-Worker).': _account,
  'Für Rezeptideen muss der KI-Worker eingerichtet sein (Ich › Technik › KI-Worker).': _account,
  'Für die Rangliste muss der KI-Worker eingerichtet sein (Ich › Technik › KI-Worker).': _account,
  'Für WHOOP muss der KI-Worker eingerichtet sein (Ich › Technik › KI-Worker).': _account,
  'Dafür muss der KI-Worker eingerichtet und die KI für Pläne und Rezepte erlaubt sein (Ich › KI und Automatisierung).':
      (
        de:
            'Dafür brauchst du ein Konto (unter „Ich“), und die KI muss für Pläne und Rezepte erlaubt sein '
            '(Ich › KI und Automatisierung).',
        en:
            'This needs an account (under “Me”), and AI must be allowed for plans and recipes '
            '(Me › AI and automation).',
      ),
  'Ohne KI-Worker gibt es den Regel-Vorschlag passend zu deinen Krafttagen.': (
    de: 'Ohne Konto gibt es den Vorschlag nach festen Regeln, passend zu deinen Krafttagen.',
    en: 'Without an account you get the rule-based suggestion that fits your strength days.',
  ),
  'Foto von Kühlschrank, Vorratsschrank oder Arbeitsplatte. Ernährungsweise, Allergene und dein Vorrat aus der Einkaufsliste werden berücksichtigt; das Foto geht ohne Metadaten an deinen KI-Worker.':
      (
        de:
            'Foto von Kühlschrank, Vorratsschrank oder Arbeitsplatte. Ernährungsweise, Allergene und dein Vorrat aus '
            'der Einkaufsliste werden berücksichtigt; das Foto geht ohne Metadaten an unseren Server.',
        en:
            'A photo of your fridge, pantry or worktop. Your diet, allergens and the stock from your shopping list are '
            'taken into account; the photo is sent to our server without metadata.',
      ),
  'Gültig 7 Tage. Zurückziehen löscht die Mahlzeit sofort beim Worker.': (
    de: 'Gültig 7 Tage. Zurückziehen löscht die Mahlzeit sofort vom Server.',
    en: 'Valid for 7 days. Withdrawing deletes the meal from the server at once.',
  ),
  'Jeden Montag (beim ersten Öffnen oder im Hintergrund) wertet die KI deine Woche aus; neue Empfehlungen {0}. Kostenlos über die Anbieter im Worker.':
      (
        de: 'Jeden Montag (beim ersten Öffnen oder im Hintergrund) wertet die KI deine Woche aus; neue Empfehlungen {0}.',
        en: 'Every Monday (when you first open the app or in the background) AI reviews your week; new recommendations {0}.',
      ),
  // Rangliste
  'Geteilt werden nur Name, Symbol und Punkte – keine Gesundheitsdaten. Jeder Einladungslink enthält einen eigenen Gastzugang zu deinem Worker (KI, Rangliste, geteilte Mahlzeiten), nicht dein App-Token. Erstelle für jede Person einen eigenen Link. Jede Person richtet in ihrer App eigenes Profil und eigene Datenquellen ein.':
      _league,
  'Geteilt werden nur Name, Symbol und Punkte – keine Gesundheitsdaten. Gib zum Einladen den Code weiter; Einladungslinks erstellt, wer den Worker betreibt.':
      _league,
  'Tritt nur bei, wenn du die Person kennst und der Server stimmt. Die App nutzt den KI-Worker aus der Einladung. Dein Profil, deine Zugänge und alle Daten bleiben auf deinem Gerät; geteilt werden nur Name und Punkte.':
      (
        de:
            'Tritt nur bei, wenn du die Person kennst. Dein Profil und alle Daten bleiben auf deinem Gerät; geteilt '
            'werden nur Name und Punkte.',
        en:
            'Only join if you know the person. Your profile and all your data stay on your device; only your name and '
            'points are shared.',
      ),
  // Installation und Health
  'Dieser Installation fehlt die Berechtigung für Apple Health (SideStore mit kostenloser Apple-ID entfernt sie). Deshalb steht AIronLudi auch nicht in den Health-Einstellungen des Geräts. Die App funktioniert ohne Apple Health weiter.':
      _health,
  'Dieser Installation fehlt die Berechtigung dafür (SideStore mit kostenloser Apple-ID entfernt sie).': _health,
  'Die installierte App hat kein HealthKit-Entitlement (SideStore mit kostenloser Apple-ID entfernt es). Deshalb fehlt AIronLudi auch unter Health › Datenzugriff & Geräte. Die App läuft ohne HealthKit weiter; Daten anderer Quellen kommen weiter.':
      _health,
  'Über HealthKit auf dem iPhone, sofern SideStore die Berechtigung erhält.': (
    de: 'Schlaf, Puls, HRV, Schritte und Trainings deiner Uhr, soweit ihre App sie dort ablegt.',
    en: 'Sleep, heart rate, HRV, steps and workouts from your watch, as far as its app stores them there.',
  ),
  'Die App-Gruppe fehlt (Installation über SideStore prüfen).': (
    de: 'Die Widgets sind gerade nicht verfügbar. Bitte installiere die App neu.',
    en: 'Widgets are not available right now. Please reinstall the app.',
  ),
  // Fremde KI-Apps
  'Aus einer Datei, als Text oder als Antwort von Claude, ChatGPT & Co. Vor dem Übernehmen siehst du jede Änderung; ein Plan als Tabelle ersetzt deinen Wochenplan ganz.':
      (
        de:
            'Aus einer Datei, als Text oder als Antwort einer KI-App. Vor dem Übernehmen siehst du jede Änderung; ein '
            'Plan als Tabelle ersetzt deinen Wochenplan ganz.',
        en:
            'From a file, as text or as the answer of an AI app. You see every change before applying it; a plan as a '
            'table replaces your whole weekly plan.',
      ),
  'ChatGPT, Gemini, Le Chat …': (de: 'In einer anderen KI-App', en: 'In another AI app'),
  'Tipp: Ein stärkeres Modell (Claude, ChatGPT) kann diese Empfehlung prüfen. „Daten für KI exportieren“ unter Ich › KI legt sie mit Prüfauftrag bei; die Antwort übernimmst du über „KI-Antwort importieren“.':
      (
        de:
            'Tipp: Eine andere KI-App kann diese Empfehlung prüfen. „Daten für KI exportieren“ unter Ich › KI legt sie '
            'mit Prüfauftrag bei; die Antwort übernimmst du über „KI-Antwort importieren“.',
        en:
            'Tip: another AI app can check this recommendation. “Export data for AI” under Me › AI includes it with a '
            'request to review; you apply the answer with “Import AI answer”.',
      ),
  'Von Claude oder ChatGPT prüfen lassen': (de: 'Von einer anderen KI prüfen lassen', en: 'Have another AI check it'),
  'Die ganze Antwort einfügen oder als Datei laden (z. B. aus Claude heruntergeladen). Die App findet den Plan auch, wenn die KI vom Format abweicht – was sie übernimmt, siehst du vor dem Übernehmen.':
      (
        de:
            'Die ganze Antwort einfügen oder als Datei laden. Die App findet den Plan auch, wenn die KI vom Format '
            'abweicht – was sie übernimmt, siehst du vor dem Übernehmen.',
        en:
            'Paste the whole answer or load it as a file. The app finds the plan even if the AI deviates from the '
            'format – you see what it will apply before you confirm.',
      ),
  'In ChatGPT, Gemini, Claude oder ein lokales Modell einfügen. Enthält Gesundheitsdaten.': (
    de: 'In eine KI-App deiner Wahl einfügen. Enthält Gesundheitsdaten.',
    en: 'Paste it into an AI app of your choice. Contains health data.',
  ),
  'Trag Läufe, Radrennen oder Triathlons ein, die du dir vorgenommen hast – Plan, KI und Export für Claude berücksichtigen sie.':
      (
        de:
            'Trag Läufe, Radrennen oder Triathlons ein, die du dir vorgenommen hast – Plan, KI und Export '
            'berücksichtigen sie.',
        en: 'Add runs, bike races or triathlons you are planning – the plan, AI and export take them into account.',
      ),
  'A = Saisonhöhepunkt mit Taper, B = wichtig mit kurzer Entlastung, C = aus dem Training heraus. Der Ausdauerplan bietet sie als Ziel an; KI und Export für Claude berücksichtigen alle.':
      (
        de:
            'A = Saisonhöhepunkt mit Taper, B = wichtig mit kurzer Entlastung, C = aus dem Training heraus. Der '
            'Ausdauerplan bietet sie als Ziel an; KI und Export berücksichtigen alle.',
        en:
            'A = highlight of the season with a taper, B = important with a short easing-off, C = raced out of '
            'training. The endurance plan offers them as goals; AI and export take all of them into account.',
      ),
  'Gemini Flash bekommt passende Quellen bei Coach-Notiz, Gym-Tipps, KI-Trainingsplan, Ernährungsauswertung, Rezeptideen und im Chat zusätzlich zu den Regeln der App (höchstens {0} je Anfrage) und darf sie zitieren. Tagesampel, Ziele, Gewichtssteigerung und Schutzgrenzen bleiben bei den geprüften Regeln der App. Am besten Übersichtsarbeiten oder Meta-Analysen eintragen.':
      (
        de:
            'Die KI bekommt passende Quellen bei Coach-Notiz, Gym-Tipps, KI-Trainingsplan, Ernährungsauswertung, '
            'Rezeptideen und im Chat zusätzlich zu den Regeln der App (höchstens {0} je Anfrage) und darf sie '
            'zitieren. Tagesampel, Ziele, Gewichtssteigerung und Schutzgrenzen bleiben bei den geprüften Regeln der '
            'App. Am besten Übersichtsarbeiten oder Meta-Analysen eintragen.',
        en:
            'AI receives matching sources for the coach note, gym tips, AI training plan, nutrition review, recipe '
            'ideas and chat in addition to the app’s rules (no more than {0} per request) and may cite them. '
            'Readiness, goals, weight progression and safety limits stay with the app’s tested rules. Reviews or '
            'meta-analyses work best.',
      ),
  // Datenquellen
  'Verbinde in den Einstellungen eine Datenquelle (Uhr, WHOOP oder {0}) und ziehe nach unten zum Abrufen.': (
    de: 'Verbinde in den Einstellungen {0} und ziehe nach unten zum Abrufen.',
    en: 'Connect {0} in the settings and pull down to refresh.',
  ),
  'Verbinde in den Einstellungen eine Datenquelle – deine Uhr, WHOOP oder {0} –, damit die App deine Erholung einordnen kann.':
      (
        de: 'Verbinde in den Einstellungen {0}, damit die App deine Erholung einordnen kann.',
        en: 'Connect {0} in the settings so the app can assess your recovery.',
      ),
  'Uhr, WHOOP und {0} verbindest du unter Ich › Training und Fitness.': (
    de: '{0} verbindest du unter Ich › Training und Fitness.',
    en: 'You connect {0} under Me › Training and fitness.',
  ),
  'Führt zusammen: Vorhandene Krafteinheiten, Mahlzeiten und eigene Aktivitäten (nachgetragen oder in AIronQuads gefahren) bleiben, fehlende kommen dazu. Die Einstellungen werden durch die der Sicherung ersetzt. Nicht enthalten sind Zugangsdaten (Uhr, WHOOP, App-Token) – die gibst du nach einer Neuinstallation neu ein –, der Sekundenverlauf der Fahrten, Einstellungen und Strecken von AIronQuads sowie aktuelle Rezeptideen und Angebote. Werte deiner Datenquellen kommen beim nächsten Abruf von selbst wieder.':
      (
        de:
            'Führt zusammen: Vorhandene Krafteinheiten, Mahlzeiten und eigene Aktivitäten (nachgetragen oder in '
            'AIronQuads gefahren) bleiben, fehlende kommen dazu. Die Einstellungen werden durch die der Sicherung '
            'ersetzt. Nicht enthalten sind deine Anmeldung, der Sekundenverlauf der Fahrten, Einstellungen und '
            'Strecken von AIronQuads sowie aktuelle Rezeptideen. Werte deiner Datenquellen kommen beim nächsten Abruf '
            'von selbst wieder.',
        en:
            'Merges: existing strength sessions, meals and your own activities (added by hand or ridden in AIronQuads) '
            'stay, missing ones are added. Settings are replaced by those from the backup. Not included are your '
            'sign-in, the second-by-second data of rides, settings and routes from AIronQuads, and current recipe '
            'ideas. Values from your data sources come back on their own with the next sync.',
      ),
};

const _account = (
  de: 'Dafür brauchst du ein Konto. Melde dich unter „Ich“ an.',
  en: 'This needs an account. Sign in under “Me”.',
);
const _unexpected = (
  de: 'Der Server hat unerwartet geantwortet. Bitte versuche es später noch einmal.',
  en: 'The server gave an unexpected answer. Please try again later.',
);
const _later = (
  de: 'Das ist gerade nicht verfügbar. Bitte versuche es später noch einmal.',
  en: 'This is not available right now. Please try again later.',
);
const _league = (
  de: 'Geteilt werden nur Name, Symbol und Punkte – keine Gesundheitsdaten. Gib zum Einladen den Code weiter.',
  en: 'Only your name, symbol and points are shared – no health data. Pass on the code to invite others.',
);
const _health = (
  de: 'Der Zugriff auf Health ist auf diesem Gerät gerade nicht möglich. Die App funktioniert ohne Health weiter.',
  en: 'Health access is not possible on this device right now. The app keeps working without Health.',
);
