/// Fehlermeldungen des Workers (worker/src), übersetzt in worker_errors.dart
const workerEnglish = <String, String>{
  'Dieses Konto ist gesperrt. Fragen dazu beantworten wir unter „Hilfe und Kontakt“.':
      'This account is suspended. For questions, see “Help and contact”.',
  'Das Konto des Betreibers lässt sich nicht sperren.': 'The operator’s account can’t be suspended.',
  'Anfrage zu groß': 'Request too large',
  'Ungültiges JSON': 'Invalid JSON',
  'Benutzername oder Passwort falsch.': 'Wrong username or password.',
  'Zu viele Fehlversuche. Bitte in {0} Minuten erneut versuchen.':
      'Too many failed attempts. Please try again in {0} minutes.',
  'Anzeigename: 1–40 Zeichen.': 'Display name: 1–40 characters.',
  'Mit diesem Zugang wurde schon ein Konto angelegt. Bitte anmelden.':
      'An account has already been created with this access. Please sign in.',
  'Zum Registrieren brauchst du eine Einladung.': 'You need an invitation to sign up.',
  'Die Einladung ist ungültig, abgelaufen oder schon benutzt.': 'The invitation is invalid, expired or already used.',
  'Dieser Benutzername ist schon vergeben.': 'This username is already taken.',
  'Benutzername und Passwort angeben.': 'Enter your username and password.',
  'Diese Anmeldung ist auf diesem Server nicht eingerichtet.': 'This sign-in method isn’t set up on this server.',
  'Die Anmeldung wurde nicht bestätigt. Bitte noch einmal versuchen.':
      'The sign-in wasn’t confirmed. Please try again.',
  'Die Anmeldung ist abgelaufen. Bitte noch einmal anmelden.': 'The sign-in has expired. Please sign in again.',
  'Der Anmeldedienst antwortet gerade nicht. Bitte später erneut.':
      'The sign-in service isn’t responding. Please try again later.',
  'Zu dieser Anmeldung gibt es noch kein Konto. Wähle einen Benutzernamen.':
      'There’s no account for this sign-in yet. Choose a username.',
  'Benutzername oder Wiederherstellungscode falsch.': 'Wrong username or recovery code.',
  'Dieses Konto hat kein Passwort. Du meldest dich mit Apple oder Google an.':
      'This account has no password. You sign in with Apple or Google.',
  'Das bisherige Passwort stimmt nicht.': 'The current password is wrong.',
  'Diese Anmeldung gehört zu einem anderen Konto.': 'This sign-in belongs to a different account.',
  'Bestätige das Löschen mit einer Anmeldung bei Apple oder Google.':
      'Confirm the deletion by signing in with Apple or Google.',
  'Das Passwort stimmt nicht.': 'The password is wrong.',
  'Einladungen braucht es hier nicht: Alle können sich selbst anmelden.':
      'No invitations needed here: everyone can sign up themselves.',
  'Du hast schon {0} offene Einladungen. Lösche eine oder warte, bis sie benutzt ist.':
      'You already have {0} open invitations. Delete one or wait until it’s used.',
  'Konto nicht gefunden.': 'Account not found.',
  'Konten sind auf diesem Server nicht eingerichtet (D1 fehlt).':
      'Accounts aren’t set up on this server (D1 is missing).',
  'Du bist schon angemeldet.': 'You’re already signed in.',
  'Bitte anmelden.': 'Please sign in.',
  'Das waren heute zu viele Versuche. Morgen geht es weiter.':
      'That was too many attempts today. You can carry on tomorrow.',
  'Nicht gefunden': 'Not found',
  'Noch keine Android-Version hochgeladen': 'No Android version uploaded yet',
  'Download nicht eingerichtet (RELEASES_READ_TOKEN fehlt)': 'Download isn’t set up (RELEASES_READ_TOKEN is missing)',
  'Download gerade nicht erreichbar – bitte später noch einmal':
      'Download isn’t available right now – please try again later',
  'Eigener KI-Key: ungültige Angaben.': 'Your own AI key: invalid details.',
  'Eigener KI-Key: nur Anthropic (Claude) wird unterstützt.': 'Your own AI key: only Anthropic (Claude) is supported.',
  'Das sieht nicht wie ein Anthropic-API-Key aus (beginnt mit „sk-ant-“). Bitte den Key aus der Claude Console vollständig einfügen.': 'That doesn’t look like an Anthropic API key (they start with “sk-ant-”). Please paste the complete key from the Claude Console.',
  'Dieses Claude-Modell kennt der Worker nicht. Bitte in den Einstellungen ein anderes Modell wählen.':
      'The server doesn’t know this Claude model. Please choose another model in settings.',
  'Claude kann dieses Bildformat nicht lesen (nur JPEG, PNG, GIF, WebP).':
      'Claude can’t read this image format (only JPEG, PNG, GIF, WebP).',
  'Anthropic hat deinen Claude-API-Key abgelehnt (ungültig, widerrufen oder abgelaufen). Bitte unter Einstellungen › KI › Eigener Claude-Key einen gültigen Key hinterlegen.': 'Anthropic rejected your Claude API key (invalid, revoked or expired). Please add a valid key under Settings › AI › Your own Claude key.',
  'Dein Anthropic-Guthaben ist aufgebraucht oder es gibt ein Zahlungsproblem. Lade in der Claude Console unter „Billing“ Guthaben auf.':
      'Your Anthropic credit is used up or there’s a payment problem. Top up under “Billing” in the Claude Console.',
  'Dieser Claude-Key darf diese Anfrage nicht stellen (Rechte des Workspaces in der Claude Console prüfen).':
      'This Claude key isn’t allowed to make this request (check the workspace permissions in the Claude Console).',
  'Das gewählte Claude-Modell ist für deinen Key nicht verfügbar. Bitte ein anderes Modell wählen.':
      'The chosen Claude model isn’t available for your key. Please choose another model.',
  'Die Anfrage ist für Claude zu groß (z. B. zu große Fotos).':
      'The request is too large for Claude (e.g. photos that are too big).',
  'Das monatliche Ausgabenlimit deines Anthropic-Kontos ist erreicht. Bis es wieder freigegeben ist, nutzt du besser den Standardweg (eigenen Claude-Key ausschalten).': 'Your Anthropic account has reached its monthly spending limit. Until it’s lifted, it’s best to use the standard route (turn off your own Claude key).',
  'Zu viele Anfragen an Claude in kurzer Zeit (Rate-Limit deines Anthropic-Kontos). Bitte in einer Minute erneut versuchen.': 'Too many requests to Claude in a short time (your Anthropic account’s rate limit). Please try again in a minute.',
  'Claude hat die Anfrage abgelehnt. Häufige Ursachen: kein Guthaben mehr oder ein selbst gesetztes Ausgabenlimit in der Claude Console.':
      'Claude rejected the request. Common causes: no credit left or a spending limit you set in the Claude Console.',
  'Claude ist gerade überlastet oder nicht erreichbar (Fehlercode {0}). Bitte gleich noch einmal versuchen.':
      'Claude is overloaded or unavailable right now (error code {0}). Please try again in a moment.',
  'Claude hat diese Anfrage aus Sicherheitsgründen abgelehnt. Bitte anders formulieren.':
      'Claude declined this request for safety reasons. Please word it differently.',
  'Die Antwort von Claude war zu lang und wurde abgeschnitten. Bitte erneut versuchen oder für diese Aufgabe ein schnelleres Modell wählen.':
      'Claude’s answer was too long and got cut off. Please try again or choose a faster model for this task.',
  'Claude hat keine Antwort geliefert.': 'Claude didn’t return an answer.',
  'Claude hat nicht rechtzeitig geantwortet. Für lange Aufgaben ein schnelleres Modell wählen oder erneut versuchen.':
      'Claude didn’t answer in time. Choose a faster model for long tasks or try again.',
  'Die Anthropic-API ist gerade nicht erreichbar.': 'The Anthropic API isn’t available right now.',
  'Claude hat keine lesbare Antwort geliefert.': 'Claude didn’t return a readable answer.',
  'Claude hat nicht rechtzeitig geantwortet. Bitte erneut versuchen oder ein schnelleres Modell wählen.':
      'Claude didn’t answer in time. Please try again or choose a faster model.',
  'Auf diesem Server nicht eingerichtet (D1 fehlt).': 'Not set up on this server (D1 is missing).',
  'Dafür brauchst du ein Konto. Bitte anmelden.': 'You need an account for this. Please sign in.',
  'Woche fehlt (yyyy-MM-dd).': 'Week is missing (yyyy-MM-dd).',
  'Ungültige Werte.': 'Invalid values.',
  'Unbekannte Messgröße.': 'Unknown metric.',
  'Zu viele laufende Challenges.': 'Too many challenges in progress.',
  'Lade mindestens eine befreundete Person ein.': 'Invite at least one friend.',
  'Challenge nicht gefunden.': 'Challenge not found.',
  'Die Challenge ist vorbei.': 'The challenge is over.',
  'Die Challenge ist abgeschlossen.': 'The challenge is finished.',
  'Ungültiger Wert.': 'Invalid value.',
  'images muss eine Liste sein': 'images must be a list',
  'Der Speicher des Servers ist gerade nicht verfügbar. Bitte später erneut versuchen.':
      'The server’s storage isn’t available right now. Please try again later.',
  'Worker ist nicht konfiguriert (COACH_APP_TOKEN fehlt)': 'The server isn’t configured (COACH_APP_TOKEN is missing)',
  'Nicht autorisiert': 'Not authorised',
  'Unbekannte Aufgabe': 'Unknown task',
  'input muss ein Objekt sein': 'input must be an object',
  'Diese Aufgabe nimmt keine Bilder an': 'This task doesn’t accept images',
  'KI-Antwort war nicht brauchbar': 'The AI’s answer wasn’t usable',
  'KI-Anbieter nicht erreichbar': 'AI provider not available',
  'Interner Fehler': 'Internal error',
  'Die Antwort von Claude war nicht brauchbar.': 'Claude’s answer wasn’t usable.',
  'Zahlen ungültig': 'Invalid numbers',
  'Ungültiger Ranglisten-Code': 'Invalid leaderboard code',
  'Rangliste nicht eingerichtet (KV LEAGUE fehlt)': 'Leaderboard isn’t set up (KV LEAGUE is missing)',
  'Ungültige Mitglieds-ID': 'Invalid member ID',
  'Eintrag gehört jemand anderem': 'This entry belongs to someone else',
  'Eintrag zu groß': 'Entry too large',
  'Rangliste ist voll': 'The leaderboard is full',
  'Start fehlt oder ist ungültig': 'Start is missing or invalid',
  'Länge muss zwischen 500 m und 100 km liegen': 'Length must be between 500 m and 100 km',
  'Unbekannte Disziplin': 'Unknown discipline',
  'Rundwege sind im Worker nicht eingerichtet (ORS_API_KEY fehlt)':
      'Loops aren’t set up on the server (ORS_API_KEY is missing)',
  'Tageslimit für Rundwege erreicht – morgen geht es weiter.':
      'Daily limit for loops reached – you can carry on tomorrow.',
  'Kein Rundweg gefunden': 'No loop found',
  'Unerwartete Antwort von openrouteservice': 'Unexpected response from openrouteservice',
  'openrouteservice ist ausgelastet': 'openrouteservice is busy',
  'openrouteservice ist gerade nicht erreichbar': 'openrouteservice isn’t available right now',
  'openrouteservice antwortet {0}': 'openrouteservice returned {0}',
  'Kartenkacheln sind im Worker nicht eingerichtet': 'Map tiles aren’t set up on the server',
  'Unbekannter Kartenstil': 'Unknown map style',
  'Kachel außerhalb der Karte': 'Tile outside the map',
  'Kartendienst nicht erreichbar': 'Map service not available',
  'Kartendienst antwortet {0}': 'Map service returned {0}',
  'Unbekannter Store.': 'Unknown store.',
  'Dieser Kauf ist ungültig.': 'This purchase is invalid.',
  'Käufe lassen sich hier noch nicht prüfen.': 'Purchases can’t be checked here yet.',
  'Der Store antwortet gerade nicht. Bitte versuche es später noch einmal.':
      'The store isn’t responding right now. Please try again later.',
  'Der Store kennt diesen Kauf nicht.': 'The store doesn’t recognise this purchase.',
  'Dieses Abo gehört schon zu einem anderen Konto. Melde dich dort an, um es zu nutzen.':
      'This subscription already belongs to another account. Sign in there to use it.',
  'Die KI ist heute ausgelastet. Morgen geht es weiter.': 'The AI is at capacity today. You can carry on tomorrow.',
  'Dein kostenloser KI-Trainingsplan ist schon erstellt. Weitere gibt es im Abo.':
      'You’ve already created your free AI training plan. More are available with the subscription.',
  'Weitere Berichtigungen per KI gibt es diese Woche nur im Abo. Von Hand geht es immer.':
      'More AI corrections this week need the subscription. Editing by hand always works.',
  'Deine {0} kostenlosen KI-Mahlzeiten für diese Woche sind verbraucht. Mehr gibt es im Abo. Suchen und Scannen geht immer.':
      'You’ve used your {0} free AI meals for this week. Get more with the subscription. Search and scan always work.',
  'Diesen Monat hast du schon {0} Trainingspläne erstellt. Im nächsten geht es weiter.':
      'You’ve already created {0} training plans this month. You can carry on next month.',
  'Dein KI-Tagesbudget ist aufgebraucht. Morgen geht es weiter.':
      'Your AI budget for today is used up. You can carry on tomorrow.',
  'Dein KI-Tageslimit ({0} Anfragen) ist erreicht. Morgen geht es weiter.':
      'You’ve reached your daily AI limit ({0} requests). You can carry on tomorrow.',
  'Melden ist auf diesem Server nicht eingerichtet (D1 fehlt).':
      'Reporting isn’t set up on this server (D1 is missing).',
  'Zum Melden brauchst du ein Konto. Bitte anmelden.': 'You need an account to report something. Please sign in.',
  'Ungültige Anfrage': 'Invalid request',
  'Das darf nur der Betreiber.': 'Only the operator can do this.',
  'Unbekannter Inhalt.': 'Unknown content.',
  'Diese Meldung ist schon erledigt.': 'This report has already been dealt with.',
  'Höchstens {0} Meldungen am Tag.': '{0} reports a day at most.',
  'Der Inhalt ist nicht mehr da.': 'This content is no longer there.',
  'Mahlzeit ohne Positionen': 'Meal without items',
  'Name fehlt': 'Name is missing',
  'Freigabe zu groß': 'Shared data too large',
  'Ungültiger Code': 'Invalid code',
  'Freigabe unbekannt oder zurückgezogen': 'Shared link unknown or withdrawn',
  'Nur wer freigegeben hat, kann das ändern': 'Only the person who shared this can change it',
  'Teilen nicht eingerichtet (KV fehlt)': 'Sharing isn’t set up (KV is missing)',
  'Mahlzeit zu groß': 'Meal too large',
  'Code unbekannt oder abgelaufen': 'Code unknown or expired',
  'Nur wer geteilt hat, kann zurückziehen': 'Only the person who shared this can withdraw it',
  'Die Strecke ist zu groß.': 'The route is too large.',
  'Geteilte Strecken sind auf diesem Server nicht eingerichtet (D1 fehlt).':
      'Shared routes aren’t set up on this server (D1 is missing).',
  'Für geteilte Strecken brauchst du ein Konto. Bitte anmelden.':
      'You need an account for shared routes. Please sign in.',
  'Strecke nicht gefunden': 'Route not found',
  'Die Strecke fehlt, ist kaputt oder zu groß.': 'The route is missing, damaged or too large.',
  'Diese Strecke hat schon jemand geteilt.': 'Someone has already shared this route.',
  'Du teilst schon {0} Strecken. Lösche alte zuerst.': 'You’re already sharing {0} routes. Delete old ones first.',
  'Die Strecke ließ sich nicht speichern.': 'The route couldn’t be saved.',
  'Nur wer die Strecke geteilt hat, kann sie entfernen.': 'Only the person who shared the route can remove it.',
  'Methode nicht erlaubt': 'Method not allowed',
  'Geteilte Workouts sind auf diesem Server nicht eingerichtet (D1 fehlt).':
      'Shared workouts aren’t set up on this server (D1 is missing).',
  'Für geteilte Workouts brauchst du ein Konto. Bitte anmelden.':
      'You need an account for shared workouts. Please sign in.',
  'Workout nicht gefunden': 'Workout not found',
  'Das Workout ist zu groß.': 'The workout is too large.',
  'Das Workout fehlt, ist kaputt oder zu groß.': 'The workout is missing, damaged or too large.',
  'Du teilst schon {0} Workouts. Beende das Teilen bei alten zuerst.':
      'You’re already sharing {0} workouts. Stop sharing old ones first.',
  'Unbekannte Art von Beitrag': 'Unknown type of post',
  'Titel fehlt': 'Title is missing',
  'Freunde sind auf diesem Server nicht eingerichtet (D1 fehlt).':
      'Friends aren’t set up on this server (D1 is missing).',
  'Für Freunde brauchst du ein Konto. Bitte anmelden.': 'You need an account for friends. Please sign in.',
  'Anfrage nicht möglich.': 'Request not possible.',
  'Du hast schon {0} offene Anfragen.': 'You already have {0} open requests.',
  'Höchstens {0} Beiträge am Tag.': '{0} posts a day at most.',
  'Beitrag nicht gefunden.': 'Post not found.',
  'Nur eigene Beiträge löschen.': 'You can only delete your own posts.',
  'Unbekannte Reaktion.': 'Unknown reaction.',
  'Kommentar ist leer.': 'The comment is empty.',
  'Zu viele Kommentare.': 'Too many comments.',
  'Kommentar nicht gefunden.': 'Comment not found.',
  'Squads sind auf diesem Server nicht eingerichtet (D1 fehlt).':
      'Squads aren’t set up on this server (D1 is missing).',
  'Für Squads brauchst du ein Konto. Bitte anmelden.': 'You need an account for squads. Please sign in.',
  'Die Strecke fehlt oder ist zu groß.': 'The route is missing or too large.',
  'Das Workout ist ungültig oder zu lang.': 'The workout is invalid or too long.',
  'Der Start muss zwischen einer Minute und 14 Tagen voraus liegen.':
      'The start must be between one minute and 14 days ahead.',
  'Du hast schon drei offene Squads. Beende einen davon.': 'You already have three open squads. End one of them.',
  'Du hast schon fünf geplante Events. Sag eines davon ab.':
      'You already have five planned events. Cancel one of them.',
  'Diesen Squad gibt es nicht (mehr).': 'This squad doesn’t exist (any more).',
  'Nur wer den Squad erstellt hat, kann ihn beenden.': 'Only the person who created the squad can end it.',
  'Der Squad ist voll (10 Personen).': 'The squad is full (10 people).',
  'Tritt dem Squad zuerst bei.': 'Join the squad first.',
  'Den Start gibt, wer den Squad erstellt hat.': 'The person who created the squad gives the start.',
  'Ungültiger Stand.': 'Invalid state.',
  'Ablage nicht eingerichtet (KV LEAGUE fehlt)': 'Storage isn’t set up (KV LEAGUE is missing)',
  'Geräteschlüssel fehlt': 'Device key is missing',
  'Zu viele offene Kopplungscodes – in 15 Minuten geht es wieder.':
      'Too many open pairing codes – try again in 15 minutes.',
  'Uhr nicht gekoppelt': 'Watch not paired',
  'Route oder Teil fehlt': 'Route or part is missing',
  'Route nicht gefunden': 'Route not found',
  'Teil nicht gefunden': 'Part not found',
  'Code mit sechs Zeichen eingeben': 'Enter the six-character code',
  'Teile fehlen oder sind zu groß': 'Parts are missing or too large',
  'Paket zu groß für die Uhr': 'Package too large for the watch',
  'Ort außerhalb des gültigen Bereichs': 'Location outside the valid range',
  'Wetterdienst nicht eingerichtet': 'Weather service not set up',
  'Wetterdienst nicht erreichbar': 'Weather service not available',
  'Wetterdienst ausgelastet': 'Weather service busy',
  'Wetterdienst antwortet nicht': 'Weather service isn’t responding',
  'Antwort des Wetterdienstes ungültig': 'Invalid response from the weather service',
  'WHOOP ist im Worker nicht eingerichtet (WHOOP_CLIENT_ID und WHOOP_CLIENT_SECRET fehlen).':
      'WHOOP isn’t set up on the server (WHOOP_CLIENT_ID and WHOOP_CLIENT_SECRET are missing).',
  'WHOOP hat die Anmeldung abgelehnt. Bitte WHOOP in den Einstellungen neu verbinden.':
      'WHOOP rejected the sign-in. Please reconnect WHOOP in settings.',
  'WHOOP nicht erreichbar': 'WHOOP not available',
  'Antwort von WHOOP unvollständig': 'Incomplete response from WHOOP',
  'Nur mit dem Haupt-Token': 'Only with the main token',
  'Nur mit dem Haupt-Token.': 'Only with the main token.',
  'Erst beitreten.': 'Join first.',
  'Zu viele Anfragen. Bitte warte eine Minute.': 'Too many requests. Please wait a minute.',
  'Du hast schon sehr viel geteilt. Zieh etwas zurück oder warte ein paar Tage.':
      'You’ve already shared a lot. Withdraw something or wait a few days.',
  'Von deinem Anschluss kamen heute sehr viele Kartenanfragen. Morgen geht es weiter.':
      'There were a lot of map requests from your connection today. You can carry on tomorrow.',
  'Dieser Kartendienst ist nicht eingerichtet.': 'This map service isn’t set up.',
  'Der Kartendienst ist gerade nicht erreichbar.': 'The map service isn’t available right now.',
  'Der Kartendienst ist gerade ausgelastet. Bitte versuche es gleich noch einmal.':
      'The map service is busy right now. Please try again in a moment.',
  'Hier gibt es keinen passenden Weg.': 'There’s no suitable path here.',
  'Die Routenberechnung ist heute ausgelastet. Morgen geht es weiter.':
      'Route planning is at capacity today. You can carry on tomorrow.',
  'Die Ortssuche ist heute ausgelastet. Morgen geht es weiter.':
      'Place search is at capacity today. You can carry on tomorrow.',
  'Die Wegdaten sind heute ausgelastet. Morgen geht es weiter.':
      'Path data is at capacity today. You can carry on tomorrow.',
};
