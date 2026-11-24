# Paola Mobile

Die Flutter-App (iOS und Android) zu [PAOLA](https://www.tel.ifi.lmu.de/software/paola/index.html).
Studierende messen damit ihre Lernzeit und reflektieren, wie das Lernen lief.
Die App funktioniert ohne Konto. Eine Verbindung zur Paola-Web-App ist optional.

## Funktionen

- **Timer** mit drei Modi: Stoppuhr (Standard), Pomodoro und Flowtime. Wird das
  Handy hochgenommen, erkennt der Bewegungssensor das und pausiert den Timer.
  Die laufende Zeit lässt sich ausblenden. Auf iOS läuft der Timer als Live
  Activity weiter, auf Android als Benachrichtigung.
- **Reflexion** nach jeder Sitzung: Was wurde gemacht, wie lief es, und wie
  verteilt sich die Zeit auf die einzelnen Aktivitäten?
- **Verlauf und Analyse:** Wochenübersicht mit Diagramm, Sitzungen pro Tag und
  Übungsblätter eines Kurses.
- **Kurse**, denen man mit einem Kurscode beitritt.
- **Einstellungen:** die Web-App verbinden, Sprache (Deutsch/Englisch) und
  Dark Mode.

## Setup

Voraussetzungen: Flutter 3.47 (Dart ^3.12.2). Für iOS braucht es Xcode, für
Android das Android SDK und Java 17.

```bash
cp .env.example .env
```

```bash
flutter pub get
```

```bash
flutter run
```


| Variable        | Bedeutung                                                                                                                                                                     |
|-----------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `API_URL`       | Server der Paola-Web-App, ohne den Pfad `/paola`.  |
| `CONTACT_EMAIL` | Empfänger des Kontakt-Buttons. Bleibt sie leer, wird der Button ausgeblendet.                                                                                                 |

### Tests

```bash
flutter test
```

## Projektstruktur

```
lib/
  core/        Datenbank, Netzwerk, Übersetzungen, Navigation, Theme
  features/
    auth/           Login und Registrierung für die Web-App
    courses/        Kurse 
    timer/          Timer, Bewegungssensor, Reflexion, Live Activity
    study_history/  Verlauf, Wochendiagramm, Übungsblätter
    settings/       Einstellungen
ios/           Live Activity (Swift)
```

Offene Punkte stehen in [TODO.md](TODO.md).
