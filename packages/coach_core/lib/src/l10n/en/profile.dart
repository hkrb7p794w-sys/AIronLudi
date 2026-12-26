/// Profil, Ziele, Wochenplan, Hinweise der Regeln und Konto-Prüfungen.
const profileEnglish = <String, String>{
  'Benutzername: 3–20 Zeichen, nur a–z, 0–9, Punkt und Unterstrich, am Anfang ein Buchstabe oder eine Ziffer.':
      'Username: 3–20 characters, only a–z, 0–9, full stop and underscore, starting with a letter or digit.',
  'Dieser Benutzername ist reserviert.': 'This username is reserved.',
  'Das Passwort braucht mindestens 10 Zeichen.': 'The password needs at least 10 characters.',
  'Das Passwort darf höchstens 128 Zeichen haben.': 'The password can have at most 128 characters.',
  'Das Passwort darf den Benutzernamen nicht enthalten.': 'The password must not contain the username.',
  'Das Passwort ist zu einfach.': 'The password is too simple.',
  'Diesen Benutzernamen gibt es auf diesem Gerät schon.': 'This username already exists on this device.',
  'Mehr Benutzer passen nicht auf ein Gerät.': 'This device can’t hold any more users.',
  'Der Anzeigename darf höchstens 40 Zeichen haben.': 'The display name can have at most 40 characters.',
  'Ungültige Kennung.': 'Invalid ID.',
  'Der aktive Benutzer lässt sich nicht löschen – erst wechseln.': 'The active user can’t be deleted – switch first.',
  'Der ursprüngliche Benutzer dieses Geräts bleibt bestehen.': 'The original user of this device is kept.',
  'Energiereserve': 'Energy reserve',
  'Du hast dein Zielgewicht erreicht. Die App hält jetzt dein Gewicht.':
      'You have reached your target weight. The app now maintains your weight.',
  'In Schwangerschaft und Stillzeit gibt die App keine Gewichtsziele vor. Sprich Ernährung und Training mit deiner Ärztin oder Hebamme ab; die WHO hat dafür eigene Empfehlungen.': 'The app does not set weight goals during pregnancy and breastfeeding. Discuss nutrition and training with your doctor or midwife; the WHO has its own recommendations for this.',
  'Wegen einer Essstörung gibt die App keine Gewichts- oder Kalorienziele vor. Bitte lass Training und Ernährung mit deinem Behandlungsteam abstimmen.': 'Because of an eating disorder, the app does not set weight or calorie goals. Please coordinate training and nutrition with your care team.',
  'Für unter 18-Jährige gibt die App keine Gewichtsziele vor. Sie hält dein Gewicht und unterstützt das Training.':
      'The app does not set weight goals for under-18s. It maintains your weight and supports your training.',
  'Dein BMI liegt unter 18,5. Abnehmen ist dann nicht sinnvoll: Die App hält dein Gewicht und baut mit dem Training Kraft auf.': 'Your BMI is below 18.5. Losing weight is not advisable then: the app maintains your weight and builds strength through training.',
  'Du hast eine Erkrankung oder Verletzung angegeben. Lass dir vom Arzt bestätigen, welches Training für dich passt, und passe den Plan an.': 'You have stated a medical condition or injury. Ask your doctor which training is right for you and adjust the plan.',
  'Dein Zielgewicht läge unter BMI 18,5. Die App plant daher mit dem Standardtempo und stoppt bei BMI 18,5.':
      'Your target weight would be below BMI 18.5. The app therefore plans at the standard rate and stops at BMI 18.5.',
  'Ab etwa 0,7 % pro Woche geht beim Abnehmen eher Muskelmasse verloren als bei langsamerem Tempo. Etwa 0,5 % pro Woche sind ein guter Standard.': 'Above about 0.7% per week, you are more likely to lose muscle than at a slower rate. About 0.5% per week is a good standard.',
  'Fett abbauen und Muskeln aufbauen gelingt am besten mit kleinem Defizit, viel Protein und regelmäßigem Krafttraining. Der Fortschritt ist langsamer als bei nur einem der beiden Ziele.': 'Losing fat while building muscle works best with a small deficit, plenty of protein and regular strength training. Progress is slower than with just one of the two goals.',
  'Ein kleiner Überschuss genügt: etwa 200–500 kcal pro Tag zusammen mit konsequentem Krafttraining.':
      'A small surplus is enough: about 200–500 kcal per day combined with consistent strength training.',
  'Sobald deine Uhr oder deine Gesundheitsdaten den Ruhepuls liefern, zeigt die App den Verlauf zu deinem Ziel.': 'As soon as your watch or health data provides your resting heart rate, the app shows your progress towards your goal.',
  'Du liegst schon bei oder unter deinem Ziel. Ziel ist jetzt, den Wert zu halten.':
      'You are already at or below your goal. The aim now is to stay there.',
  'Realistisch: In Studien sank der Ruhepuls nach einem Jahr regelmäßigem Ausdauertraining im Schnitt um etwa 7 Schläge pro Minute.': 'Realistic: in studies, resting heart rate dropped by about 7 beats per minute on average after a year of regular endurance training.',
  'Dein Ziel liegt {0} Schläge unter deinem Wert. Das ist mehr als der Durchschnitt aus Studien nach einem Jahr (etwa 7). Es ist ambitioniert; die App zeigt dir den Fortschritt.': 'Your goal is {0} beats below your current value. That is more than the average in studies after a year (about 7). It is ambitious; the app shows you your progress.',
  'Gewicht {0} kg wirkt unplausibel – bitte prüfen.': 'A weight of {0} kg seems implausible – please check.',
  'Größe {0} cm wirkt unplausibel – bitte prüfen.': 'A height of {0} cm seems implausible – please check.',
  'Alter {0} wirkt unplausibel – bitte prüfen.': 'An age of {0} seems implausible – please check.',
  'Dein Ziel ist Abnehmen, das Zielgewicht ({0} kg) liegt aber nicht unter deinem Gewicht ({1} kg).':
      'Your goal is to lose weight, but the target weight ({0} kg) is not below your weight ({1} kg).',
  'Dein Ziel ist Zunehmen, das Zielgewicht ({0} kg) liegt aber nicht über deinem Gewicht ({1} kg).':
      'Your goal is to gain weight, but the target weight ({0} kg) is not above your weight ({1} kg).',
  'Ein Ruhepuls-Ziel von {0} bpm ist ungewöhnlich – bitte prüfen.':
      'A resting heart rate goal of {0} bpm is unusual – please check.',
  '„{0}“ liegt in der Vergangenheit. Trage ein neues Ziel ein oder entferne es.':
      '“{0}” is in the past. Enter a new goal or remove it.',
  'Zielzeit {0} für {1}': 'Target time {0} for {1}',
  'Zielpace {0} /km über {1} km': 'Target pace {0} /km over {1} km',
  'Prognose deiner Uhr: {0}': 'Your watch’s prediction: {0}',
  ' Bis zum Wettkampf bleiben {0} Wochen.': ' {0} weeks left until the race.',
  '{0} ist {1} % schneller als die {2}. Das ist sehr ehrgeizig – plane lieber ein Zwischenziel.{3}':
      '{0} is {1}% faster. {2}. That is very ambitious – better plan an intermediate goal.{3}',
  '{0} ist {1} % schneller als die {2}: ehrgeizig, aber erreichbar.{3}':
      '{0} is {1}% faster. {2}. Ambitious but achievable.{3}',
  '{0} passt zur {1} – realistisch.{2}': '{0} is realistic. {1}.{2}',
  '{0}:{1} min': '{0}:{1} min',
  'In den letzten 7 Tagen bist du {0} km gelaufen, {1} % mehr als im Schnitt der drei Wochen davor ({2} km). Halte den Umfang diese Woche eher gleich.': 'You ran {0} km in the last 7 days, {1}% more than the average of the three weeks before ({2} km). Keep your volume about the same this week.',
  'Dein letzter Lauf war mit {0} km deutlich länger als dein längster der letzten 30 Tage ({1} km). Lass die nächsten Läufe locker und kürzer.': 'At {0} km, your last run was much longer than your longest in the last 30 days ({1} km). Keep the next runs easy and shorter.',
  'verschoben auf {0}': 'moved to {0}',
  'diese Woche ausgelassen': 'skipped this week',
  'von {0} verschoben': 'moved from {0}',
  'Morgen Schwimmen: {0} einpacken': 'Swimming tomorrow: pack {0}',
  'Für die Schwimmeinheit morgen brauchst du {0}. Am besten gleich in die Tasche legen.':
      'You need {0} for tomorrow’s swim. Best put it in your bag now.',
  'Passt es heute nicht? Du kannst die Einheit verschieben oder diese Woche auslassen.':
      'Doesn’t suit you today? You can move the session or skip it this week.',
  'Schau in der App, was heute ansteht.': 'See in the app what’s on today.',
  'Leg fest, an welchen Tagen du nächste Woche trainierst – Termine, Wetter, Erholung.':
      'Decide which days you’ll train next week – appointments, weather, recovery.',
  'Schau dir die Einheiten der nächsten Woche an und plane, wann du sie unterbringst.':
      'Look at next week’s sessions and plan when to fit them in.',
  '{0} und {1}': '{0} and {1}',
  'Tagesform': 'Form today',
  '{0}: {1} bleibt': '{0}: {1} stays',
  'Heutige Einheit auf {0} verschieben': 'Move today’s session to {0}',
  '{0}: {1} locker': '{0}: {1} easy',
  'Morgen locker': 'Take it easy tomorrow',
  'Nächste Woche ruhiger beginnen': 'Start next week more gently',
  'Diese Woche lag die Belastung {0} % über dem Schnitt. {1} locker statt fordernd gibt dem Körper Zeit, sich anzupassen.':
      'Your load this week was {0}% above average. Going easy instead of hard on {1} gives your body time to adapt.',
  'Gut gemacht': 'Well done',
  'Kürzer als geplant': 'Shorter than planned',
  '{0} – zählt trotzdem; nicht am nächsten Tag dranhängen.': '{0} – it still counts; don’t add the rest tomorrow.',
  'Anders gemacht': 'Done differently',
  'Statt {0} – zählt für die Ausdauer, die Woche bleibt im Rahmen.':
      'Instead of {0} – counts towards endurance, your week stays on track.',
  'Wie geplant': 'As planned',
  'Für eine lockere Einheit war das hart. Locker heißt: Unterhalten geht noch. Viel lockeres Training ist die Grundlage, auf der die harten Tage wirken.': 'That was hard for an easy session. Easy means you can still hold a conversation. Plenty of easy training is the foundation that makes the hard days work.',
  'Lockerer als geplant – zählt als Grundlage, die Intensität nicht nachholen.':
      'Easier than planned – counts as base training; don’t make up the intensity.',
  'Außerplanmäßig': 'Unplanned',
  'Nicht im Plan – zählt für Wochenumfang und Belastung.': 'Not in the plan – counts towards weekly volume and load.',
  'Anstrengung {0}/10 × {1} min ≈ Belastung {2} (session RPE).': 'Effort {0}/10 × {1} min ≈ load {2} (session RPE).',
  'Morgen ({0}) {1} locker statt fordernd – zwei harte Tage hintereinander bringen wenig und kosten Erholung.':
      'Tomorrow ({0}): {1} easy instead of hard – two hard days in a row bring little and cost recovery.',
  '{0} ({1}, {2} – {3}) am {4}': '{0} ({1}, {2} – {3}) on {4}',
  'Weitere Wettkämpfe (A/B/C = Priorität): {0}.': 'Other races (A/B/C = priority): {0}.',
  'ohne Namen': 'unnamed',
  'Wettkampf {0} ignoriert: name, datum (JJJJ-MM-TT) und art nötig.':
      'Race {0} ignored: name, datum (YYYY-MM-DD) and art required.',
  'Wettkampf {0} ignoriert: Das Datum liegt in der Vergangenheit.': 'Race {0} ignored: the date is in the past.',
  'Aufbauwoche': 'Build week',
  'Entlastungswoche': 'Recovery week',
  'Tapering': 'Taper',
  'Wettkampfwoche': 'Race week',
  'Ruhig und gleichmäßig, du kannst dich dabei unterhalten.': 'Calm and steady, at a pace where you can chat.',
  'Locker im Gesprächstempo.': 'Easy, at conversational pace.',
  'Wettkampf: {0}. Viel Erfolg!': 'Race: {0}. Good luck!',
  'Kurz und zügig: 4 × 1 Minute flott, 2 Minuten locker – frisch bleiben.':
      'Short and brisk: 4 × 1 minute fast, 2 minutes easy – stay fresh.',
  'Locker mit 6 kurzen Steigerungen (20 Sekunden) zum Schluss.': 'Easy with 6 short strides (20 seconds) at the end.',
  'Dein Plan sieht heute frei vor – gut, denn deine Erholung ist niedrig. Schlafe ausreichend und bewege dich nur locker.':
      'Your plan has today off – good, because your recovery is low. Get enough sleep and only move gently.',
  'Heute ist laut deinem Plan frei. Nutze den Tag zur Erholung; ein Spaziergang ist in Ordnung.':
      'Today is a day off in your plan. Use it to recover; a walk is fine.',
  'Geschafft': 'Done',
  'Heute hast du trainiert. Jetzt gut essen und erholen. {0}': 'You trained today. Now eat well and recover. {0}',
  'Deine Erholung ist niedrig. Mache heute nur einen lockeren Spaziergang und hole {0} nach, sobald die Erholung wieder passt.':
      'Your recovery is low. Just take an easy walk today and catch up on {0} once you’ve recovered.',
  'Deine Erholung ist niedrig. Verschiebe {0} auf {1}, deinen nächsten freien Tag, und ruhe dich heute aus.':
      'Your recovery is low. Move {0} to {1}, your next day off, and rest today.',
  'Heute besser frei': 'Better take today off',
  'Heute nur ganz locker oder frei': 'Very easy or off today',
  'Deine Erholung ist niedrig. Statt {0} reicht heute Bewegung im Alltag oder ein Spaziergang.':
      'Your recovery is low. Instead of {0}, everyday movement or a walk is enough today.',
  'Deine Erholung ist nur mittel. Mache {0} heute lockerer: kürzer, ohne Tempo bzw. mit leichteren Gewichten, und höre auf deinen Körper.': 'Your recovery is only moderate. Take {0} easier today: shorter, without speed work or with lighter weights, and listen to your body.',
  'Deine Erholung ist nur mittel. Halte {0} heute ruhig und eher kurz.':
      'Your recovery is only moderate. Keep {0} calm and fairly short today.',
  'Deine Erholung passt – ziehe die Einheit wie geplant durch. {0}':
      'Your recovery is good – do the session as planned. {0}',
  'Für heute liegen noch keine Erholungswerte vor. Richte dich nach deinem Gefühl. {0}':
      'No recovery data for today yet. Go by how you feel. {0}',
  'Morgen ({0}) ist frei.': 'Tomorrow ({0}) is a day off.',
  'Morgen ({0}): {1}.': 'Tomorrow ({0}): {1}.',
  'Noch keine Einheiten eingetragen. Wähle, an welchen Tagen du was trainierst.':
      'No sessions entered yet. Choose what you train on which days.',
  'Du trainierst an allen sieben Tagen. Plane mindestens einen freien Tag ein, damit sich dein Körper anpassen kann.':
      'You train on all seven days. Plan at least one day off so your body can adapt.',
  '{0} Trainingstage hintereinander. {1}': '{0} training days in a row. {1}',
  'Zum Einstieg ist ein freier Tag nach spätestens drei Tagen besser.':
      'When starting out, it’s better to take a day off after three days at the latest.',
  'Ein freier oder sehr lockerer Tag dazwischen hilft der Erholung.':
      'A day off or a very easy day in between helps recovery.',
  '{0} und {1}: zwei lange oder intensive Ausdauereinheiten direkt hintereinander. Lege einen lockeren oder freien Tag dazwischen.':
      '{0} and {1}: two long or hard endurance sessions back to back. Put an easy day or a day off in between.',
  'Mehr als ein Drittel deiner Ausdauereinheiten ist intensiv. Die meisten (rund 80 %) sollten locker sein.':
      'More than a third of your endurance sessions are hard. Most of them (around 80%) should be easy.',
  'Zum Einstieg genügt höchstens eine intensive Einheit pro Woche. Baue zuerst eine lockere Grundlage auf.':
      'When starting out, at most one hard session per week is enough. Build an easy base first.',
  'Du hast {0} gewählt, aber noch keinen Tag dafür eingeplant.': 'You chose {0} but haven’t planned a day for it yet.',
  'Für Muskelaufbau sind mindestens zwei Krafttage pro Woche sinnvoll: So verteilst du die Sätze je Muskel.':
      'For building muscle, at least two strength days per week make sense: that way you spread the sets per muscle.',
  'Krafttraining nimmt kaum zusätzlich ab, hilft aber, beim Abnehmen Muskelmasse zu behalten.':
      'Strength training adds little to weight loss, but helps you keep muscle while losing weight.',
  'Mehr als vier Krafttage: Achte darauf, dieselben Muskeln nicht an aufeinanderfolgenden Tagen schwer zu belasten.':
      'More than four strength days: make sure you don’t work the same muscles hard on consecutive days.',
  'Schweres Krafttraining am {0}, danach am {1} ein langer oder intensiver Lauf: Die Beine sind oft noch müde. Wenn möglich, tausche die Reihenfolge.': 'Heavy strength training on {0}, then a long or hard run on {1}: your legs are often still tired. Swap the order if you can.',
  'Für {0} sind mindestens {1} Lauftage pro Woche sinnvoll. Aktuell: {2}.':
      'For {0}, at least {1} running days per week make sense. Currently: {2}.',
  'Plane einmal pro Woche einen langen, lockeren Lauf ein.': 'Plan one long, easy run per week.',
  'Für bessere Fitness und einen niedrigeren Ruhepuls zählt regelmäßiges Ausdauertraining: besser mindestens zwei Einheiten pro Woche.': 'For better fitness and a lower resting heart rate, regular endurance training counts: ideally at least two sessions per week.',
  'Die WHO empfiehlt 150–300 Minuten moderate Bewegung pro Woche. Mit weniger als drei Einheiten wird das knapp.': 'The WHO recommends 150–300 minutes of moderate activity per week. With fewer than three sessions, that gets tight.',
  'Soll {0} min': 'Target {0} min',
  'Soll {0} min · Ist {1} min': 'Target {0} min · Actual {1} min',
  'locker statt intensiv': 'easy instead of hard',
  'intensiver als geplant': 'harder than planned',
  '{0} bis {1}': '{0} to {1}',
  'Belastung der letzten 7 Tage über alle Sportarten: {0}, {1} % mehr als im Schnitt der drei Wochen davor ({2}). Plane die nächsten Tage eher locker.{3}': 'Load over the last 7 days across all sports: {0}, {1}% more than the average of the three weeks before ({2}). Take the next few days rather easy.{3}',
  ' Ein Großteil ist aus Dauer und Intensität geschätzt.': ' Much of it is estimated from duration and intensity.',
  'Lockerer Lauf': 'Easy run',
  'Qualitätslauf (Tempo oder Intervalle)': 'Quality run (tempo or intervals)',
  'Langer Lauf': 'Long run',
  'Lockere Radfahrt': 'Easy ride',
  'Intensive Radeinheit': 'Hard bike session',
  'Lange Radfahrt': 'Long ride',
  'Lockeres Schwimmen': 'Easy swim',
  'Intensives Schwimmen': 'Hard swim',
  'Langes Schwimmen': 'Long swim',
  'Kraft leicht (Technik, Mobilität)': 'Light strength (technique, mobility)',
  'Yoga / Beweglichkeit / Wandern': 'Yoga / flexibility / hiking',
  'So locker, dass du dich dabei noch unterhalten kannst. Lieber etwas kürzer als zu hart.':
      'So easy that you can still hold a conversation. Rather a bit shorter than too hard.',
  'Nach etwa 10 Minuten Einlaufen zügig laufen (Tempo oder Intervalle), danach locker auslaufen. Nur wenn du dich erholt fühlst.': 'After about 10 minutes of warm-up, run briskly (tempo or intervals), then jog easily to cool down. Only if you feel recovered.',
  'Nach dem Einrollen bzw. Einschwimmen zügige Intervalle, danach locker ausklingen lassen.':
      'After warming up, do brisk intervals, then finish easily.',
  'Die längste Einheit der Woche, ruhig und gleichmäßig.': 'The longest session of the week, calm and steady.',
  'Leichte Gewichte, saubere Technik und Beweglichkeit.': 'Light weights, clean technique and mobility.',
  'Ganzkörper oder Ober-/Unterkörper, mehrere Sätze je Übung mit sauberer Technik.':
      'Full body or upper/lower body, several sets per exercise with clean technique.',
  'Locker, beweglich bleiben und erholen.': 'Easy – stay mobile and recover.',
  'Kette': 'Chain',
  'Kassette': 'Cassette',
  'Reifen': 'Tyres',
  'Bremsbeläge': 'Brake pads',
  'Anderes Teil': 'Other part',
  'Muskelaufbau': 'Build muscle',
  'Mehr Krafteinheiten, Fortschritt nach Volumen, leichter Kalorienüberschuss.':
      'More strength sessions, progress by volume, slight calorie surplus.',
  'Fettabbau': 'Lose fat',
  'Moderates Defizit mit viel Protein, Kraft zum Muskelerhalt.':
      'Moderate deficit with plenty of protein, strength training to keep muscle.',
  'Kraftsteigerung': 'Get stronger',
  'Schwere Grundübungen, Fortschritt nach Gewicht, genug Pausen.':
      'Heavy compound lifts, progress by weight, enough rest.',
  'Ausdauer verbessern': 'Improve endurance',
  'Mehr Ausdauereinheiten, überwiegend locker, Fortschritt nach Pace und Puls.':
      'More endurance sessions, mostly easy, progress by pace and heart rate.',
  'Allgemeine Fitness': 'General fitness',
  'Ausgewogener Mix aus Kraft und Ausdauer.': 'Balanced mix of strength and endurance.',
  'Bessere Regeneration': 'Better recovery',
  'Vorsichtigere Steigerung, Schlaf und Erholung stehen vorne.':
      'More cautious progression; sleep and recovery come first.',
  'Regelmäßigkeit vor Leistung, Ruhepuls und Schlaf im Blick.':
      'Consistency before performance, with an eye on resting heart rate and sleep.',
  'Wettkampfvorbereitung': 'Race preparation',
  'Plan auf das Rennen ausgerichtet, Steigerung und Tapering.': 'Plan geared to the race, with build-up and taper.',
  'Körperfett und Muskeln': 'Body fat and muscle',
  'Recovery': 'Recovery',
  'Leistungssteigerung': 'Performance',
  'Saisonhöhepunkt': 'Main race of the season',
  'Trainingswettkampf': 'Training race',
  'anders gemacht': 'done differently',
  'Radfahren': 'Cycling',
  'Anderes (Yoga, Wandern …)': 'Other (yoga, hiking …)',
  'Abnehmen': 'Lose weight',
  'Langsam und gesund Gewicht verlieren, Muskeln erhalten.': 'Lose weight slowly and healthily, keep your muscle.',
  'Abnehmen und Muskeln aufbauen': 'Lose weight and build muscle',
  'Körperfett senken und gleichzeitig Kraft aufbauen.': 'Reduce body fat while building strength.',
  'Muskeln aufbauen': 'Build muscle',
  'Mehr Muskelmasse und Kraft mit leichtem Überschuss.': 'More muscle and strength with a slight surplus.',
  'Zunehmen': 'Gain weight',
  'Gesund zunehmen, vor allem als Muskelmasse.': 'Gain weight healthily, mainly as muscle.',
  'Fitter werden': 'Get fitter',
  'Ausdauer, Tempo oder Ruhepuls verbessern.': 'Improve endurance, speed or resting heart rate.',
  'Fit bleiben, Gewicht halten': 'Stay fit, maintain weight',
  'Das aktuelle Niveau halten und regelmäßig trainieren.': 'Keep your current level and train regularly.',
  'Einsteiger:in': 'Beginner',
  'Neu dabei oder nach langer Pause wieder eingestiegen.': 'New to it or back after a long break.',
  'Fortgeschritten': 'Intermediate',
  'Seit über 6 Monaten regelmäßig dabei.': 'Training regularly for over 6 months.',
  'Erfahren': 'Experienced',
  'Seit Jahren strukturiert unterwegs.': 'Structured training for years.',
  'Triathlon': 'Triathlon',
  'Anderer Wettkampf': 'Other race',
  'Schwanger oder nach der Geburt': 'Pregnant or postpartum',
  'Essstörung (aktuell oder früher)': 'Eating disorder (current or past)',
  'Herz-Kreislauf- oder andere ärztlich behandelte Erkrankung':
      'Cardiovascular or other condition under medical treatment',
  'Akute Verletzung oder Beschwerden': 'Acute injury or pain',
  'Locker': 'Easy',
  'Intensiv': 'Hard',
  'Lang': 'Long',
};
