/// Englische Texte der KI-Einstellungen und Empfehlungen
const aiEnglish = <String, String>{
  'Vollständig': 'Full',
  'Nur auf Anfrage': 'Only on request',
  'Keine KI-Empfehlungen': 'No AI recommendations',
  'Notizen, Hinweise und Analysen kommen auch automatisch, z. B. beim Öffnen von „Heute“.':
      'Notes, tips and analyses also appear automatically, e.g. when you open “Today”.',
  'Die KI arbeitet nur, wenn du etwas antippst. Bis dahin stehen die Hinweise der Regeln.':
      'The AI only works when you tap something. Until then you see the rule-based tips.',
  'Keine Empfehlungen, Notizen oder Chat von der KI. Sie liest nur Mahlzeiten und Etiketten aus, wenn du darum bittest. Auswertungen der App und der Export bleiben.': 'No recommendations, notes or chat from the AI. It only reads meals and labels when you ask it to. The app\'s own analysis and the export stay.',
  'Keine Anfrage an eine KI. Alle Regeln, Auswertungen, Importe und der Export funktionieren weiter.':
      'No requests to any AI. All rules, analysis, imports and the export keep working.',
  'Die KI läuft in dieser Einstellung nur auf Anfrage.': 'With this setting, the AI only runs on request.',
  'KI-Empfehlungen sind ausgeschaltet (Einstellungen › KI).': 'AI recommendations are switched off (Settings › AI).',
  'Die KI ist ausgeschaltet (Einstellungen › KI).': 'The AI is switched off (Settings › AI).',
  'Datenschutz zuerst': 'Privacy first',
  'Cloudflare Workers AI': 'Cloudflare Workers AI',
  'Google Gemini': 'Google Gemini',
  'Cerebras': 'Cerebras',
  'Groq': 'Groq',
  'Mistral': 'Mistral',
  'GitHub Models': 'GitHub Models',
  'Eigener Server': 'Own server',
  'Je Aufgabe der passende Anbieter: Fotos an Gemini, Pläne und Rezepte an Cerebras, Gespräche an Gemini. Ist ein Kontingent aufgebraucht, übernimmt der nächste.': 'The right provider for each task: photos to Gemini, plans and recipes to Cerebras, chats to Gemini. If one quota is used up, the next takes over.',
  'Nur Anbieter ohne Training mit deinen Eingaben: eigener Server, Cerebras, Groq, GitHub Models, Workers AI. Nie das kostenlose Gemini oder Mistral.': 'Only providers that don\'t train on your input: own server, Cerebras, Groq, GitHub Models, Workers AI. Never the free Gemini or Mistral.',
  'Offene Modelle (Gemma 4) bei Cloudflare. 10.000 Neurons pro Tag frei (rund 150 Anfragen), keine Speicherung.':
      'Open models (Gemma 4) at Cloudflare. 10,000 neurons free per day (around 150 requests), nothing stored.',
  'Stark bei Fotos und langen Texten. Im kostenlosen Kontingent darf Google Eingaben auswerten.':
      'Strong with photos and long texts. On the free quota, Google may analyse your input.',
  'Sehr schnell, GPT-OSS 120B, großes kostenloses Tageskontingent. Ohne Fotos. Laut Anbieter kein Training.':
      'Very fast, GPT-OSS 120B, large free daily quota. No photos. No training according to the provider.',
  'Sehr schnell, Llama und GPT-OSS. Kostenloses Kontingent mit Tageslimits.':
      'Very fast, Llama and GPT-OSS. Free quota with daily limits.',
  'Europäischer Anbieter, sehr gutes Deutsch, auch Fotos. In der kostenlosen Stufe darf Mistral Eingaben auswerten.':
      'European provider, very good German, photos too. On the free tier, Mistral may analyse your input.',
  'GPT-4.1 über dein GitHub-Konto, auch Fotos. Kostenlos mit knappen Tageslimits. Laut GitHub kein Training.':
      'GPT-4.1 via your GitHub account, photos too. Free with tight daily limits. No training according to GitHub.',
  'Eigenes Modell (z. B. Ollama auf dem PC) – nur, wenn im Worker eingerichtet. Ohne Fotos.':
      'Your own model (e.g. Ollama on your PC) – only if set up in the worker. No photos.',
  'Claude (eigener Key)': 'Claude (own key)',
  'ohne Antwort': 'no answer',
  'Schnell und sehr günstig. Gut für kurze Notizen, Hinweise und Etiketten.':
      'Fast and very cheap. Good for short notes, tips and labels.',
  'Ausgewogen: zügig und gründlich.': 'Balanced: quick and thorough.',
  'Am gründlichsten, dafür langsamer und teurer. Für Analysen, Pläne und den Chat.':
      'The most thorough, but slower and more expensive. For analyses, plans and chat.',
  'Tagesnotiz, Gym-Tipps, Etiketten, Korrekturen an Mahlzeiten, „Was jetzt?“, Verbindungstest':
      'Daily note, gym tips, labels, meal corrections, “What now?”, connection test',
  'KI-Analyse, Chat, Mahlzeit-Fotos, Ernährungsauswertung, Trainingspläne, Rezepte':
      'AI analysis, chat, meal photos, nutrition analysis, training plans, recipes',
  'Stagnation': 'Plateau',
  'Nächste Schritte': 'Next steps',
  'Training und Kraftaufbau': 'Training and building strength',
  'Ausdauer und Leistung': 'Endurance and performance',
  'Schlaf und Regeneration': 'Sleep and recovery',
  'Gesundheit und Belastung': 'Health and load',
  'Körperzusammensetzung': 'Body composition',
  'Schlaf nachholen': 'Catch up on sleep',
  'In den letzten Nächten fehlen dir rund {0} Stunden Schlaf. Plane heute etwas mehr Zeit im Bett ein.':
      'You are missing around {0} hours of sleep from recent nights. Plan a little more time in bed tonight.',
  '{0} Nächte, Ø {1} h': '{0} nights, avg {1} h',
  'Stillstand': 'Plateau',
  'mehr als': 'more than',
  '{0}: Stillstand': '{0}: plateau',
  'Mehr {0}': 'More {0}',
  '{0} – in den letzten zwei Wochen unter 80 % deines Ziels.': '{0} – below 80% of your goal over the last two weeks.',
  'Du kommst ': 'You reach ',
  '{0} Übernehmen kannst du den Vorschlag im Reiter Training.':
      '{0} You can accept the suggestion in the Training tab.',
  'Keine Antwort': 'No answer',
  'Die Anfrage ist fehlgeschlagen. Versuche es noch einmal.': 'The request failed. Please try again.',
  'Die Analyse ist fehlgeschlagen. Versuche es noch einmal.': 'The analysis failed. Please try again.',
  'Beim Abrufen ist etwas schiefgegangen.': 'Something went wrong while fetching.',
  'Einstellungen öffnen': 'Open settings',
  'Daten nicht geladen': 'Data not loaded',
  'Die Datei ließ sich nicht lesen. Wähle sie noch einmal aus.': 'The file couldn\'t be read. Choose it again.',
  'Export nicht möglich': 'Export not possible',
  'Deine Daten konnten nicht geladen werden. Versuche es erneut oder starte die App neu.':
      'Your data couldn\'t be loaded. Try again or restart the app.',
  'Abruf abgebrochen': 'Fetch stopped',
  '{0}\nTippe auf „Jetzt alle abrufen“, um es erneut zu versuchen.': '{0}\nTap “Fetch all now” to try again.',
};
