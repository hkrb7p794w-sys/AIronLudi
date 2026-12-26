# Angaben und Hinweise für App Store und Google Play

Zum Abschreiben beim Ausfüllen. Grundlage: der Code und `docs/commercialization/06_datenschutz_entwurf.md`. `{Name}` steht in
`store/store.json`.

## Grunddaten

| Feld | Wert |
|---|---|
| Kategorie | Gesundheit & Fitness |
| Preis | kostenlos, In-App-Abos `plus_monthly` 7,99 €, `plus_yearly` 49,99 € mit 7 Tagen Testphase |
| Verfügbarkeit | zuerst Deutschland, Österreich, Schweiz; Sprachen Deutsch und Englisch |
| Datenschutz, AGB, Hilfe | Adressen des Workers: `/privacy`, `/terms`, `/support` |
| Konto löschen (Google) | `/delete-account` |
| Bilder | `store/listing/render.sh` → `build/store-bilder` |

## Altersfreigabe

Die App ist ab 18 und fragt das beim ersten Start ab. Bei Google Play Zielgruppe **18 und älter**, bei Apple im Fragebogen
ehrlich antworten und die Freigabe danach auf 18+ anheben.

| Frage | Antwort |
|---|---|
| Medizinische oder Behandlungsinformationen | selten / mild: allgemeine Fitnessempfehlungen |
| Gesundheits- oder Wellnessthemen | ja |
| Von Nutzern erstellte Inhalte, soziale Funktionen | ja, mit Melden, Blockieren und Entfernen |
| Chat mit KI | ja, nur nach Einwilligung |
| Gewalt, Sexualität, Glücksspiel, Drogen, Werbung, Käufe mit Zufall | nein |

## Datenschutz

Tabelle in Dokument 06, Abschnitt 6. Tracking: **nein**. Die freiwillige Statistik gehört trotzdem angegeben: Apple „Produktinteraktion“ und „Andere Daten“, Zweck Analyse, nicht verknüpft. Google zusätzlich: Übertragung verschlüsselt **ja**, Löschen möglich **ja**.

## Weitere Erklärungen

| Wo | Angabe |
|---|---|
| Apple, Medizinprodukt | **nein** |
| Apple, Verschlüsselung | nur übliche (HTTPS), steht schon im Paket |
| Apple und EU, Händler | **ja**, mit Anschrift, Telefon und E-Mail (erscheinen öffentlich) |
| Google, Gesundheits-Apps | Aktivität und Fitness, Ernährung und Gewicht, Schlaf; **kein** Medizinprodukt |
| Google, Werbung | keine |
| Google, KI-Inhalte | ja, Texte; Melden über Hilfe und Kontakt |
| Google, Werbe-ID | nein |

**Vordergrunddienste (Google, je mit kurzem Video):**

| Art | Wozu |
|---|---|
| Standort | Lauf oder Fahrt weiter aufzeichnen, wenn das Display aus ist. Beginnt und endet nur durch Tippen |
| verbundenes Gerät | Smart-Trainer und Pulsgurt während der Fahrt |
| besondere Verwendung | laufende Gym-Einheit mit Pausentimer in der Mitteilung |

**Health Connect (Google), nur Lesen, wenn nicht anders genannt:**

| Daten | Wozu |
|---|---|
| Training, Strecken, Distanz, Tempo, Leistung (Training auch schreiben) | Aktivitäten im Verlauf, Belastung |
| Puls (auch schreiben), Ruhepuls, Herzfrequenzvariabilität, VO₂max | Erholung und Tagesampel |
| Schlaf | Erholung und Tagesampel |
| Aktive (auch schreiben) und gesamte Kalorien, Schritte | Tagesziel für die Ernährung |
| Gewicht | Verlauf und Tagesziel |
| ältere Daten | Vergleich mit dem eigenen Normalbereich |

## Hinweise für die Prüfer

Als Text in *App Review Information* und in der Play Console unter *App-Zugriff*:

> No account is required. To see the app filled with sample data: finish the short setup, then open **Me › Technical › Demo**
> and tap "View demo". "Leave demo" in the same place returns to an empty app.
>
> {Name} is a training and nutrition diary for healthy adults, not a medical device. Health data stays on the device. AI features
> ask for separate consent before the first request; the daily recommendation itself is calculated by fixed rules on the device.
>
> Accounts are optional and only used for friends, sharing and AI. Create one under Me › Account (user name and password, or Sign
> in with Apple). Delete it in the same place. Content can be reported and people blocked from the menu next to each post.
>
> Subscriptions: Me › Subscription. Location is used in the background only while the user records a run or ride. Bluetooth
> connects heart-rate straps and smart trainers.

## Prüfliste vor dem Einreichen

Auf einem echten iPhone und einem echten Android-Telefon, jeweils frisch installiert:

1. Einrichtung ohne Konto und ohne Health; alle fünf Reiter öffnen, auch im Flugmodus.
2. Demo starten und beenden: Die eigenen Daten sind unverändert.
3. Mahlzeit per Suche, Barcode, Foto; danach „Rückgängig“.
4. Gym-Einheit mit gesperrtem Bildschirm; Pausentimer und Live-Aktivität laufen.
5. Zehn Minuten Lauf mit gesperrtem Bildschirm; danach steht er im Verlauf.
6. Abo mit Testkonto kaufen, kündigen, nach Neuinstallation wiederherstellen.
7. Konto anlegen, Beitrag teilen, mit zweitem Konto melden und blockieren, Konto löschen.
8. Sicherung anlegen, App löschen, Sicherung einspielen: alles wieder da.
9. Englisch einstellen, größte Schrift, dunkles Design.
10. Widgets, Mitteilungen und Siri.
