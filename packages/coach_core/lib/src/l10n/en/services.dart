/// Meldungen der Dienste: Abrufe, Senden, Sicherung, Mitteilungen.
const servicesEnglish = <String, String>{
  'Bitte aktualisiere die App': 'Please update the app',
  'Konto, KI und Teilen brauchen die neue Version. Deine Daten bleiben erhalten.':
      'Account, AI and sharing need the new version. Your data is kept.',
  'Zum Store': 'Go to the store',
  '{0} Krafteinheiten, {1} Mahlzeiten, {2} Lebensmittel und {3} Pläne, Übungen, Favoriten, Rezepte und Gewichte ergänzt.':
      'Added {0} strength sessions, {1} meals, {2} foods and {3} plans, exercises, favourites, recipes and weights.',
  '{0} Krafteinheiten, {1} Mahlzeiten{2} und {3} Lebensmittel ergänzt, {4} Einstellungen übernommen.':
      'Added {0} strength sessions, {1} meals{2} and {3} foods; {4} settings applied.',
  ', {0} Aktivitäten': ', {0} activities',
  'Erinnerungen': 'Reminders',
  'Training, Mahlzeiten, Wochenplanung und Morgenbericht': 'Training, meals, weekly planning and morning report',
  'Warnung, wenn du die Route verlässt, und Ankunft am Ziel':
      'Alert when you leave the route, and arrival at your destination',
  'Verschieben …': 'Reschedule …',
  'iPhone (iOS {0})': 'iPhone (iOS {0})',
  'Android (Android {0})': 'Android (Android {0})',
  'Unerwartete Antwort des Workers.': 'Unexpected response from the worker.',
  'Du wurdest abgemeldet (Passwort geändert, auf einem anderen Gerät abgemeldet oder lange nicht genutzt).':
      'You have been signed out (password changed, signed out on another device or not used for a long time).',
  'Netzwerkfehler: {0}': 'Network error: {0}',
  '{0} Weiter über den kostenlosen Standardweg.': '{0} Continuing with the free default option.',
  'Unbekannter Fehler (Fehlercode {0}).': 'Unknown error (error code {0}).',
  'Deine Wochenanalyse ist da': 'Your weekly analysis is here',
  'Wecker oder Mitteilungen sind nicht erlaubt.': 'Alarms or notifications are not allowed.',
  'Wecker oder Mitteilungen sind nicht erlaubt. Der bisherige Wecker bleibt gestellt.':
      'Alarms or notifications are not allowed. The previous alarm stays set.',
  'Wecker konnte nicht gestellt werden: {0}': 'The alarm could not be set: {0}',
  'Das hat leider nicht geklappt. Öffne AIronLudi und versuche es dort.':
      'Sorry, that didn’t work. Open AIronLudi and try it there.',
  'Kein API-Key von intervals.icu hinterlegt.': 'No intervals.icu API key saved.',
  'intervals.icu lehnt den API-Key ab – bitte prüfen.': 'intervals.icu rejected the API key – please check it.',
  'Athleten-ID bei intervals.icu nicht gefunden.': 'Athlete ID not found on intervals.icu.',
  'intervals.icu antwortet mit Status {0}.': 'intervals.icu responded with status {0}.',
  'Verbunden als {0}.': 'Connected as {0}.',
  'Uhr': 'Watch',
  'Zwift': 'Zwift',
  'Garmin-Kalender ist aktuell.': 'Garmin calendar is up to date.',
  '{0} aktualisiert': '{0} updated',
  '{0} fehlgeschlagen': '{0} failed',
  'Garmin-Kalender: {0}.': 'Garmin calendar: {0}.',
  'Dafür ist die Anmeldung mit dem Garmin-Konto nötig (Ich › Training und Fitness › Garmin-Konto).':
      'This requires signing in to your Garmin account (Me › Training and fitness › Garmin account).',
  'Ein Ruhetag wird nicht gesendet.': 'Rest days are not sent.',
  'Garmin hat die Einheit nicht angenommen.': 'Garmin did not accept the session.',
  'Im Garmin-Kalender am {0}. Auf die Uhr kommt es beim nächsten Synchronisieren.':
      'In your Garmin calendar on {0}. It will reach your watch at the next sync.',
  'Senden hat nicht geklappt: {0}': 'Sending failed: {0}',
  'Der Plan gehört einem anderen Benutzer.': 'The plan belongs to another user.',
  'Abgleich hat nicht geklappt: {0}': 'Sync failed: {0}',
  'Die Vorhersage reicht nur {0} Tage voraus.': 'The forecast only covers the next {0} days.',
  ', {0} % Luftfeuchte': ', {0}% humidity',
  'Wetter ab {0} Uhr: {1} °C{2}': 'Weather from {0}: {1} °C{2}',
  'Garmin blockiert die Anmeldung gerade ({0}). Bitte später erneut versuchen.':
      'Garmin is currently blocking sign-in ({0}). Please try again later.',
  'Garmin-Anmeldung fehlgeschlagen: {0}': 'Garmin sign-in failed: {0}',
  'Anmeldeseite HTTP {0}': 'Sign-in page HTTP {0}',
  'Token-Tausch HTTP 429': 'Token exchange HTTP 429',
  'Token-Tausch fehlgeschlagen': 'Token exchange failed',
  '{0} Tage, {1} Aktivitäten ({2} – {3})': '{0} days, {1} activities ({2} – {3})',
  ', {0} ausgewertet': ', {0} analysed',
  ', {0} mit Runden und Verlauf': ', {0} with laps and charts',
  ', {0} Fehler': ', {0} errors',
  'Garmin ist gerade nicht erreichbar. Die App versucht es später erneut.':
      'Garmin is currently unreachable. The app will try again later.',
  'Konto Profilname: {0}': 'Account profile name: {0}',
  'Konto: Profilname fehlt – Tageszusammenfassung nicht abrufbar':
      'Account: profile name missing – daily summary not available',
  'Konto {0}: {1}': 'Account {0}: {1}',
  'Wartet auf die Aufzeichnung der Uhr – die Sätze werden ergänzt, sobald sie in Garmin Connect ist.':
      'Waiting for the watch recording – the sets will be added once it is in Garmin Connect.',
  '{0} Sätze in die Garmin-Aufzeichnung der Uhr geschrieben – eine Aktivität mit Kalorien, Puls und Übungen.':
      '{0} sets written to the Garmin watch recording – one activity with calories, heart rate and exercises.',
  'Keine Sicherung vorhanden.': 'No backup available.',
  'Ursprüngliche Sätze der Uhr wiederhergestellt.': 'Original sets from the watch restored.',
  '{0} Einheiten übernommen ({1} im Backup, {2} Sätze)': '{0} sessions imported ({1} in the backup, {2} sets)',
  ', {0} Übungen neu angelegt': ', {0} exercises created',
  ', {0} schon vorhanden': ', {0} already there',
  'Weiter mit dem nächsten Satz.': 'On to the next set.',
  'Keine Berechtigung: {0}': 'No permission: {0}',
  'Aktivitäten': 'Activities',
  '{0} Tage, {1} neue Aktivitäten aus den Gesundheitsdaten': '{0} days, {1} new activities from health data',
  ', {0} mit Verlauf': ', {0} with charts',
  ' · nicht lesbar: {0}': ' · not readable: {0}',
  'Nicht lesbar: {0}': 'Not readable: {0}',
  'Zugriff auf die Gesundheitsdaten wurde nicht erlaubt.': 'Access to health data was not allowed.',
  'Dieser Installation fehlt die Berechtigung für Apple Health (SideStore mit kostenloser Apple-ID entfernt sie). Deshalb steht AIronLudi auch nicht in den Health-Einstellungen des Geräts. Die App funktioniert ohne Apple Health weiter.': 'This installation lacks the entitlement for Apple Health (SideStore with a free Apple ID removes it). That is why AIronLudi does not appear in the device’s Health settings. The app keeps working without Apple Health.',
  'Die Gesundheitsdaten des Telefons sind auf diesem Gerät nicht verfügbar.':
      'The phone’s health data is not available on this device.',
  'Keine Schreibberechtigung für Training, Strecke und Kalorien. In Health Connect die Berechtigungen von AIronLudi prüfen.':
      'No permission to write workouts, distance and calories. Check AIronLudi’s permissions in Health Connect.',
  'Keine Schreibberechtigung für Trainings. In den Einstellungen des Geräts › Apps › Health › Datenzugriff & Geräte › AIronLudi prüfen.':
      'No permission to write workouts. Check the device settings › Apps › Health › Data Access & Devices › AIronLudi.',
  'Dieser Installation fehlt die Berechtigung dafür (SideStore mit kostenloser Apple-ID entfernt sie).':
      'This installation lacks the entitlement for this (SideStore with a free Apple ID removes it).',
  'Zeitüberschreitung der Anfrage.': 'The request timed out.',
  'Keine Verbindung zum Server.': 'No connection to the server.',
  'Das Zertifikat des Servers ist ungültig.': 'The server’s certificate is invalid.',
  'Anfrage abgebrochen.': 'Request cancelled.',
  'Unbekannter Netzwerkfehler.': 'Unknown network error.',
  'Antwort des Workers unvollständig.': 'Incomplete response from the worker.',
  'Freigabe nicht lesbar.': 'Shared item could not be read.',
  'Geteilte Mahlzeit nicht lesbar.': 'Shared meal could not be read.',
  'Antwort {0}': 'Response {0}',
  'zu viele Suchen – bitte kurz warten': 'too many searches – please wait a moment',
  'Server antwortet mit Fehler {0}': 'server responded with error {0}',
  'unerwartete Antwort des Servers': 'unexpected response from the server',
  'Die KI hat keine Lebensmittel erkannt.': 'The AI did not recognise any food.',
  'Automatisch nachgetragen – bitte prüfen.': 'Added automatically – please check.',
  '{0} · {1} kcal · {2} um {3}': '{0} · {1} kcal · {2} at {3}',
  'Die Ortungsdienste sind ausgeschaltet. Schalte sie in den Einstellungen des Telefons ein.':
      'Location services are off. Turn them on in your phone’s settings.',
  'Ohne Standortfreigabe kann AIronLudi deine Strecke nicht aufzeichnen. Erlaube den Standort in den Einstellungen.':
      'AIronLudi can’t record your route without location access. Allow location in the settings.',
  'Aufzeichnung läuft': 'Recording',
  'AIronLudi zeichnet deine Strecke auf – auch bei gesperrtem Bildschirm.':
      'AIronLudi is recording your route – even with the screen locked.',
  'Aufzeichnung (Ortung)': 'Recording (location)',
  'Bald Schlafenszeit': 'Almost bedtime',
  'Um {0} ins Bett – dann reicht der Schlaf für morgen.': 'In bed by {0} and you’ll get enough sleep for tomorrow.',
  'Der Kurs ist in Garmin Connect (Training › Strecken). Dort „An Gerät senden“ – auf der Uhr dann unter Navigation › Kurse.': 'The course is in Garmin Connect (Training › Courses). Choose “Send to Device” there – on the watch you’ll find it under Navigation › Courses.',
  'Dafür ist die Anmeldung mit dem Garmin-Konto nötig (Ich › Training und Fitness › Garmin-Konto). Alternativ den FIT-Kurs teilen.': 'This requires signing in to your Garmin account (Me › Training and fitness › Garmin account). Alternatively, share the FIT course.',
  'Garmin hat den Kurs nicht angenommen. Teile ihn als FIT-Datei.':
      'Garmin did not accept the course. Share it as a FIT file.',
  'Ortungsdienste sind ausgeschaltet. Setze den Start alternativ auf der Karte.':
      'Location services are off. You can set the start on the map instead.',
  'Ohne Standortfreigabe: Setze den Start mit einem Pin auf der Karte.':
      'No location access: set the start with a pin on the map.',
  'Der Standort ist für AIronLudi gesperrt. Du kannst ihn in den Einstellungen freigeben oder den Start auf der Karte setzen.':
      'Location is blocked for AIronLudi. You can allow it in the settings or set the start on the map.',
  'Der Standort ließ sich gerade nicht bestimmen. Setze den Start auf der Karte.':
      'Your location could not be determined. Set the start on the map.',
  'AIronLudi zeigt dir den Weg – auch bei gesperrtem Bildschirm.':
      'AIronLudi shows you the way – even with the screen locked.',
  'Route folgen (Ortung)': 'Follow route (location)',
  'Auf diesem Gerät lässt sich nichts speichern.': 'Nothing can be saved on this device.',
  'Keine Kartenkacheln geladen. Prüfe die Verbindung und versuche es erneut.':
      'No map tiles loaded. Check your connection and try again.',
  '{0} von {1} Kacheln ließen sich nicht aktualisieren. Die bisherige Karte bleibt.':
      '{0} of {1} tiles could not be updated. The existing map is kept.',
  '{0} von {1} Kacheln fehlen. Erneut versuchen lädt nur die fehlenden.':
      '{0} of {1} tiles are missing. Trying again only loads the missing ones.',
  '1 Route neu berechnet.': '1 route recalculated.',
  '{0} Routen neu berechnet.': '{0} routes recalculated.',
  '{0} von {1} neu berechnet. Der Höhendienst hat nicht für alle geantwortet, versuche es später erneut.':
      '{0} of {1} recalculated. The elevation service did not respond for all of them, try again later.',
  'Für diese Strecke gibt es keine vollständigen Höhendaten.': 'There is no complete elevation data for this route.',
  'Open-Meteo antwortet {0}': 'Open-Meteo responded {0}',
  '{0} nicht erreichbar: {1}': '{0} unreachable: {1}',
  '{0}: zu viele Anfragen, bitte kurz warten.': '{0}: too many requests, please wait a moment.',
  '{0} ist gerade gestört.': '{0} is currently having problems.',
  '{0} antwortet mit Status {1}.': '{0} responded with status {1}.',
  'Höhendaten gerade nicht verfügbar ({0}).': 'Elevation data currently unavailable ({0}).',
  'BRouter ist gerade ausgelastet ({0}).': 'BRouter is currently overloaded ({0}).',
  'Kein Weg gefunden. Verschiebe einen Punkt.': 'No route found. Move a point.',
  'BRouter liefert keine Höhen einzeln.': 'BRouter does not provide separate elevations.',
  'Kein Router erreichbar.': 'No routing service reachable.',
  'Keine Höhendaten verfügbar.': 'No elevation data available.',
  'Die Wegdaten (Overpass) sind gerade nicht erreichbar.': 'The path data (Overpass) is currently unreachable.',
  'Koordinaten': 'Coordinates',
  'Adresssuche nicht erreichbar: {0}': 'Address search unreachable: {0}',
  'Adresssuche: zu viele Anfragen, bitte kurz warten.': 'Address search: too many requests, please wait a moment.',
  'Adresssuche gestört ({0}).': 'Address search is having problems ({0}).',
  'Punkte unterwegs sind gerade nicht abrufbar.': 'Points along the way are currently unavailable.',
  'Das Wegenetz (Overpass) ist gerade nicht erreichbar.': 'The path network (Overpass) is currently unreachable.',
  'Wegdaten nicht erreichbar: {0}': 'Path data unreachable: {0}',
  'Die Wegdaten sind gerade überlastet, bitte kurz warten.':
      'The path data service is overloaded, please wait a moment.',
  'Wegdaten: Status {0}.': 'Path data: status {0}.',
  'Abbiegehinweise nicht erreichbar: {0}': 'Turn directions unreachable: {0}',
  'Die Abbiegehinweise sind gerade überlastet.': 'The turn directions service is currently overloaded.',
  'Abbiegehinweise: Status {0}.': 'Turn directions: status {0}.',
  'Kein Startpunkt: Speichere einen Favoriten (z. B. „Zuhause“) oder erlaube den Standort.':
      'No starting point: save a favourite (e.g. “Home”) or allow location access.',
  'Variante {0} wird geplant …': 'Planning option {0} …',
  'Wegenetz wird geladen …': 'Loading path network …',
  'Paket für die Uhr wird gepackt …': 'Preparing package for the watch …',
  'Wird hochgeladen …': 'Uploading …',
  'Hochladen hat nicht geklappt: {0}': 'Upload failed: {0}',
  'Der Code hat sechs Zeichen.': 'The code has six characters.',
  'Code unbekannt oder abgelaufen – öffne das Datenfeld erneut.':
      'Code unknown or expired – open the data field again.',
  'Löschen hat nicht geklappt: {0}': 'Deleting failed: {0}',
  'Antwort des Workers unlesbar – später noch einmal versuchen.':
      'Response from the worker could not be read – try again later.',
  'Kein Ausweich-Router eingerichtet.': 'No fallback routing service set up.',
  'Kein Rundweg gefunden.': 'No loop found.',
  'Unerwartete Antwort für den Rundweg.': 'Unexpected response for the loop.',
  'Diese Einladung gehört zu einem anderen Server. Dein eigener Zugang bleibt unverändert, ein Beitritt ist so nicht möglich.':
      'This invitation belongs to a different server. Your own access stays unchanged; you can’t join this way.',
  'Der Worker kennt Meldungen noch nicht. Bitte den Worker aktualisieren (ab Version 0.17.0).':
      'The worker does not support reports yet. Please update the worker (version 0.17.0 or later).',
  'Spracherkennung ist gerade nicht verfügbar.': 'Speech recognition is currently unavailable.',
  'Mikrofon oder Spracherkennung nicht erlaubt – in den Einstellungen des Geräts › AIronLudi einschalten.':
      'Microphone or speech recognition not allowed – turn it on in the device settings › AIronLudi.',
  'Aufnahme ließ sich nicht starten: {0}': 'Recording could not be started: {0}',
  'Nichts verstanden – bitte noch einmal.': 'Didn’t catch that – please try again.',
  'Der Worker kennt Events noch nicht. Bitte den Worker aktualisieren (ab Version 0.10.0).':
      'The worker does not support events yet. Please update the worker (version 0.10.0 or later).',
  'Der Kauf ließ sich nicht starten. Bitte versuche es noch einmal.':
      'The purchase could not be started. Please try again.',
  'Für diese Strecke gibt es keinen direkten Download.': 'There is no direct download for this route.',
  'Der Anbieter der Datei antwortet nicht wie erwartet ({0}).':
      'The file’s provider did not respond as expected ({0}).',
  'Die Datei ist zu groß.': 'The file is too large.',
  'Im ZIP ist keine GPX-Datei': 'There is no GPX file in the ZIP',
  '{0} ist auf diesem Gerät nicht verfügbar.': '{0} is not available on this device.',
  'In {0} eingetragen.': 'Added to {0}.',
  'Zu intervals.icu hochgeladen.': 'Uploaded to intervals.icu.',
  'War bei intervals.icu schon vorhanden.': 'Was already on intervals.icu.',
  'intervals.icu: {0}': 'intervals.icu: {0}',
  'AIronQuads (zurückgeholt)': 'AIronQuads (recovered)',
  '{0} (zurückgeholt)': '{0} (recovered)',
  'Der Worker kennt geteilte Strecken noch nicht. Bitte den Worker aktualisieren (ab Version 0.9.0).':
      'The worker does not support shared routes yet. Please update the worker (version 0.9.0 or later).',
  'Die geteilte Strecke ist beschädigt.': 'The shared route is damaged.',
  'Der Worker kennt geteilte Workouts noch nicht. Bitte den Worker aktualisieren (ab Version 0.14.0).':
      'The worker does not support shared workouts yet. Please update the worker (version 0.14.0 or later).',
  'Smart-Trainer': 'Smart trainer',
  'Trittfrequenzsensor': 'Cadence sensor',
  'Unbekanntes Gerät': 'Unknown device',
  'Für WHOOP muss der KI-Worker eingerichtet sein (Ich › Technik › KI-Worker).':
      'WHOOP requires the AI worker to be set up (Me › Technical › AI worker).',
  'Die Anmeldung passt nicht zu diesem Gerät. Bitte erneut verbinden.':
      'The sign-in does not match this device. Please connect again.',
  'Antwort von WHOOP unvollständig.': 'Incomplete response from WHOOP.',
  'WHOOP ist nicht verbunden.': 'WHOOP is not connected.',
  'WHOOP-Zugang abgelaufen. Bitte neu verbinden.': 'WHOOP access has expired. Please reconnect.',
  'WHOOP nicht erreichbar: {0}': 'WHOOP unreachable: {0}',
  'WHOOP-Abruflimit erreicht. Später erneut versuchen.': 'WHOOP request limit reached. Try again later.',
  'WHOOP antwortet mit Fehler {0}.': 'WHOOP responded with error {0}.',
  '{0} Tage, {1} neue Trainings von WHOOP': '{0} days, {1} new workouts from WHOOP',
  '{0}: aktuell.': '{0}: up to date.',
  'KI-Worker ist nicht eingerichtet (Adresse und App-Token in den Einstellungen).':
      'The AI worker is not set up (address and app token in the settings).',
  'Die Worker-Adresse muss mit https:// beginnen.': 'The worker address must start with https://.',
  'Der Worker hat das App-Token abgelehnt.': 'The worker rejected the app token.',
  'Kein eigener Claude-Key hinterlegt (Ich › KI und Automatisierung › Eigener Claude-Key).':
      'No Claude key of your own saved (Me › AI and automation › Your own Claude key).',
  'Der KI-Worker unterstützt eigene Claude-Keys noch nicht. Bitte den Worker aktualisieren (ab Version 0.7.0).':
      'The AI worker does not support your own Claude keys yet. Please update the worker (version 0.7.0 or later).',
  'Deine Anmeldung gilt nicht mehr. Bitte unter Ich › Konto neu anmelden.':
      'Your sign-in is no longer valid. Please sign in again under Me › Account.',
  'Diese KI-Funktion gehört zum Abo.': 'This AI feature is part of the subscription.',
  'Ohne deine Einwilligung geht nichts an die KI. Du kannst sie unter Ich › Allgemein geben.':
      'Nothing is sent to the AI without your consent. You can give it under Me › General.',
  'E-Mail oder Passwort falsch.': 'Email or password incorrect.',
  'Garmin-Anmeldung abgelaufen. Bitte in den Einstellungen neu anmelden.':
      'Garmin sign-in expired. Please sign in again in the settings.',
  'Der Bestätigungscode wurde nicht akzeptiert.': 'The verification code was not accepted.',
  'Ungültiger Barcode (Prüfziffer stimmt nicht).': 'Invalid barcode (check digit doesn’t match).',
  'Produkt nicht bei Open Food Facts gefunden oder ohne Nährwerte.':
      'Product not found on Open Food Facts, or it has no nutrition data.',
  'zu viele Anmeldeversuche (HTTP {0})': 'too many sign-in attempts (HTTP {0})',
  'Garmin hat die Anmeldung blockiert (HTTP 403)': 'Garmin blocked the sign-in (HTTP 403)',
  'keine JSON-Antwort (HTTP {0})': 'no JSON response (HTTP {0})',
  'zu viele Anmeldeversuche': 'too many sign-in attempts',
  'Anmeldung ohne Ticket': 'sign-in without a ticket',
  'Garmin verlangt ein Captcha': 'Garmin asks for a captcha',
  'Garmin hat die Anfrage abgelehnt (HTTP {0}).': 'Garmin rejected the request (HTTP {0}).',
  'Garmin-Server-Fehler (HTTP {0}).': 'Garmin server error (HTTP {0}).',
  'Kein Garmin-API-Key hinterlegt.': 'No Garmin API key saved.',
  'Garmin hat den API-Key abgelehnt. Er ist falsch, abgelaufen oder wurde gelöscht – bitte in Garmin Connect einen neuen Key erzeugen.': 'Garmin rejected the API key. It is wrong, expired or has been deleted – please create a new key in Garmin Connect.',
  'Garmin hat die Anfrage nicht autorisiert.': 'Garmin did not authorise the request.',
  'Garmin begrenzt gerade die Anfragen. Bitte später erneut versuchen.':
      'Garmin is limiting requests right now. Please try again later.',
  'Unerwartete Antwort von Garmin.': 'Unexpected response from Garmin.',
  'Einrollen': 'Warm-up ride',
  'Einlaufen': 'Warm-up run',
  'Ausrollen': 'Cool-down ride',
  'Auslaufen': 'Cool-down run',
  'Diese Runde zählt: gleichmäßig weiter': 'This lap counts: keep it steady',
  'bis Runden-Taste': 'until lap button',
  'Ausklang: {0}': 'Cool-down: {0}',
  'Belastung: {0}': 'Work: {0}',
  'Pause: {0} s': 'Rest: {0} s',
  'Nicht verfügbar': 'Not available',
  'Berechtigung fehlt in der Signatur': 'Permission missing in the signature',
  'Zugriff abgelehnt': 'Access denied',
  'Noch nicht angefragt': 'Not requested yet',
  'HealthKit funktioniert': 'HealthKit works',
  'Auf diesem Gerät gibt es keine Health-Daten.': 'There is no Health data on this device.',
  'Die installierte App hat kein HealthKit-Entitlement (SideStore mit kostenloser Apple-ID entfernt es). Deshalb fehlt AIronLudi auch unter Health › Datenzugriff & Geräte. Die App läuft ohne HealthKit weiter; Daten anderer Quellen kommen weiter.': 'The installed app has no HealthKit entitlement (SideStore with a free Apple ID removes it). That is why AIronLudi is also missing under Health › Data Access & Devices. The app keeps working without HealthKit; data from other sources still arrives.',
  'Bitte in den Einstellungen des Geräts › Apps › Health › Datenzugriff & Geräte › AIronLudi freigeben.':
      'Please allow it in your device\'s Settings › Apps › Health › Data Access & Devices › AIronLudi.',
  'Tippe auf „HealthKit prüfen“.': 'Tap “Check HealthKit”.',
  'Schreiben erlaubt, {0} Workouts der letzten 30 Tage lesbar.':
      'Writing allowed, {0} workouts from the last 30 days readable.',
  'Schreiben erlaubt.': 'Writing allowed.',
  'Garmin-Konto (Connect) oder Personal API.': 'Garmin account (Connect) or Personal API.',
  'Über HealthKit auf dem iPhone, sofern SideStore die Berechtigung erhält.':
      'Via HealthKit on the iPhone, provided SideStore gets the permission.',
  'Offizielle API (v2, OAuth): Recovery, HRV, Ruhepuls, Schlaf, Kalorien, Schritte und Trainings. Braucht eine WHOOP-App im Developer-Dashboard, eingetragen im KI-Worker.': 'Official API (v2, OAuth): recovery, HRV, resting heart rate, sleep, calories, steps and workouts. Needs a WHOOP app in the developer dashboard, registered in the AI worker.',
  'Offizielle AccessLink-API (OAuth). Noch nicht eingebaut; braucht einen eigenen Polar-Client und den Worker. Bis dahin: Polar Flow schreibt Trainings in Apple Health.': 'Official AccessLink API (OAuth). Not built in yet; needs its own Polar client and the worker. Until then: Polar Flow writes workouts to Apple Health.',
  'Die Fitbit Web API wurde laut Google am 30.10.2026 abgeschaltet; Nachfolger ist die Google Health API (Google-OAuth, Prüfung durch Google). Fitbit schreibt nicht in Apple Health.': 'According to Google, the Fitbit Web API was shut down on 30 October 2026; its successor is the Google Health API (Google OAuth, reviewed by Google). Fitbit does not write to Apple Health.',
  'Sportaktivitäten': 'Sports activities',
  'Herzfrequenz im Training': 'Heart rate during training',
  'Belastung (Puls über den Tag)': 'Load (all-day heart rate)',
  'Erholung (Recovery)': 'Recovery',
  'Produktiv': 'Productive',
  'Erhaltend': 'Maintaining',
  'Unproduktiv': 'Unproductive',
  'Formverlust': 'Detraining',
  'Formhöhepunkt': 'Peaking',
  'Überlastung': 'Overreaching',
  'Überbeansprucht': 'Strained',
  'Kein Status': 'No status',
  'Pausiert': 'Paused',
  'Sauerstoff': 'Oxygen',
  'Strecke Gehen/Laufen': 'Walking/running distance',
  'Strecke Rad': 'Cycling distance',
  'Strecke Schwimmen': 'Swimming distance',
  'Gewicht {0} Pfund eingetragen.': 'Weight of {0} pounds logged.',
  '{0} Pfund weniger als {1}': '{0} pounds less than {1}',
  '{0} Pfund mehr als {1}': '{0} pounds more than {1}',
  'Der Server ist gerade nicht erreichbar. Bitte versuche es in ein paar Minuten noch einmal. (Fehlercode {0})':
      'The server cannot be reached right now. Please try again in a few minutes. (Error code {0})',
  'Nicht überall abgemeldet': 'Not signed out everywhere',
  'Beim Server ist ein Fehler aufgetreten. Bitte versuche es in ein paar Minuten noch einmal. (Fehlercode {0})':
      'Something went wrong on the server. Please try again in a few minutes. (Error code {0})',
  'Gerade kommen zu viele Anfragen. Bitte warte kurz und versuche es noch einmal.':
      'There are too many requests right now. Please wait a moment and try again.',
  'Aufnahme ließ sich nicht starten. Bitte versuche es noch einmal.':
      'Recording could not be started. Please try again.',
  'Bitte versuche es noch einmal.': 'Please try again.',
  'Das Speichern hat nicht geklappt. Bitte versuche es noch einmal.': 'Saving did not work. Please try again.',
  'Das hat nicht geklappt. Bitte versuche es noch einmal.': 'That did not work. Please try again.',
  'Der Import hat nicht geklappt. Bitte versuche es noch einmal.': 'The import did not work. Please try again.',
  'Die Datei enthält kein GymBook-Protokoll.': 'The file does not contain a GymBook log.',
  'Die Datei ließ sich nicht öffnen. Ist es ein GymBook-Backup?':
      'The file could not be opened. Is it a GymBook backup?',
  'Die Prüfung hat nicht geklappt. Erlaube den Zugriff in den Einstellungen des Geräts und prüfe noch einmal.':
      'The check did not work. Allow access in the device settings and check again.',
  'Die Sicherung hat nicht geklappt. Prüfe den Ordner oder wähle ihn neu.':
      'The backup did not work. Check the folder or choose it again.',
  'Die Verbindung ließ sich nicht prüfen. Bitte versuche es noch einmal.':
      'The connection could not be checked. Please try again.',
  'Erlaube den Zugriff in den Einstellungen des Geräts.': 'Allow access in the device settings.',
  'Laden hat nicht geklappt. Prüfe die Verbindung und versuche es noch einmal.':
      'Loading did not work. Check your connection and try again.',
  'Der Kurs kam nicht bei Garmin an.': 'The course didn’t reach Garmin.',
  '{0} Du kannst den Kurs auch als FIT-Datei teilen.': '{0} You can also share the course as a FIT file.',
  'Der Ordner ließ sich nicht beschreiben. Prüfe den freien Speicher oder wähle den Ordner neu.':
      'Couldn’t write to the folder. Check the free storage or choose the folder again.',
  'Die Auswertung hat nicht geklappt. Bitte versuche es noch einmal.': 'The analysis didn’t work. Please try again.',
  'Die Daten kamen nicht an.': 'The data didn’t arrive.',
  'Nicht eingetragen. Erlaube den Zugriff in den Einstellungen des Geräts.':
      'Not added. Allow access in your device settings.',
  'Nicht übertragen. Bitte versuche es noch einmal.': 'Not sent. Please try again.',
};
