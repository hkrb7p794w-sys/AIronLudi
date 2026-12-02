# App-Icon „AL-Flow“

Zwei Wellenlinien als Querstrich im A (Schwimmen), das A trägt Laufschuhe (Laufen), ein Laufrad steht als Punkt
zwischen A und L (Rad), der Fuß des L endet in Hantelscheiben (Gym). Begründung in `docs/decisions.md`
(„Neues App-Icon ‚AL-Flow‘“ und „App-Icon überarbeitet“).

| Datei | Verwendung |
|---|---|
| `app-icon.svg` | iOS `AppIcon.png`, `assets/images/app_icon.png`, Android-Bitmaps ab xhdpi |
| `app-icon-dunkel.svg` | iOS `AppIcon-Dark.png` (dunkles Erscheinungsbild) |
| `app-icon-klein.svg` | vereinfacht (kräftigere Striche, Rad ohne Speichen, eine Scheibe) für kleine Größen: Android mdpi/hdpi, Themen-Symbol und Mitteilungssymbol (dort ohne Sohlenlinie) |

Erzeugte Größen:

- iOS: 1024 × 1024, ohne Transparenz.
- Android Adaptive Icon: Vorder- und Monochrom-Ebene 108 dp (108/162/216/324/432 px), Zeichen innerhalb eines Kreises
  von 68 dp; Hintergrund `@color/ic_launcher_background` (weiß).
- Android Rückfall `ic_launcher.png`: 48 dp. Mitteilungssymbol `ic_notification.png`: 24 dp, weiß auf transparent.
