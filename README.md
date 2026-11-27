# Paola mobile

## TODO

* [ ] quelle von daten wissen -> sources tabelle oder ähnliches, erweiterbar
* [ ] `focus_period` verbinden mit `study_log`
* [ ] offline funktionalität anschauen
  * [ ] SSO
  * [ ] login seite -> password ändern button, schickt email an armin, manuell zurückgesetzt
  * [x] "sync mit web applikation" option in einstellungen
    * [ ] datenschutz
  * [ ] qr code wie bei whatsapp zum sync
* [x] translations
* [ ] ob es nachtrag ist oder nicht in study log schreiben
  * [ ] zeitverteilung usw. nachtragen können
  * [ ] ablenkung auf aufgaben beziehen
* [x] kurs auswählen können, in einstellungen und auf timer seite, kurs nachträglich ändern können
  * [ ] momentan nur auf der verlauf seite
* [ ] statt home analysen
* [ ] pomodoro vs stopwatch als default preference
* [ ] über zeitstrahle balkenstiagramm aktuelle woche
* [x] auf timer tippen können zum starten/pause
* [ ] 5 sekunden extra die nicht angezeigt werden
* [ ] benachrichtungen einstellungen
* [ ] charts merge into the main branch
* [ ] beim wieder hinlegen evtl. ohne nahcfragen wieder starten
* [x] pomodoro weiterlaufen lassen wenn seite verlassen mit warnung
* [ ] max mean min picked up times
* [x] option um zeit nicht sehen zu müssen -> gamifikation, irgendwas anderes z.B. drei punkte
  * [ ] serverseitig persistieren wenn gitlab wieder geht
  * [x] richtige darstellung in live activity notification
* [x] irgendwann erinnern wenn timer nicht angehalten -> nach 4h


* [x] zeiten nachtragen nicht nötig in mobile version
* [x] aha moment als stern pro aufgabe in popup nach timer
* [ ] aufgaben rein wie bei mathe vorkurs -> anhand der aktuellen KW herleiten welche aufgabe
  * [ ] übersicht mit aktuelles blatt und aufgaben, drunter die vergangenen, wie bei https://studie.tel.ifi.lmu.de/dsb/self_assessment/sheet/23 aber drei abschnitte in drei seiten
  * [x] implementiert, aktuelles blatt angezeigt, die aufnahmen im relevanten zeitraum drunter, vergangene blätter auch zugänglich, zukünfitige ausgegraut und nicht zugreifbar
    -> momentan auch support fuer die lokale db, also wenn kein zugriff auf die web app db, aber muss wie in init-db.sql gesetzt werden (also insert statements für die)
* [x] hilfe button auf jeder seite
* [x] kontakt button
* [ ] wechsel automatisch zu analyse tab nach timer tracking
* [ ] stopwatch als default auswahl auf timer screen
* [ ] sync button für timer daten
* [ ] alle daten die nicht von heute sind einklappeb
* [ ] durchskippen zur letzten woche auf analysetab möglich
* [ ] daten zu tatsächlichen angegebenen anzeigen
* [ ] details zum aha moment
* [x] nach timer fragen welcher kurs beteiligt -> optional
  * [x] im reflexions-popup, kurs-auswahl oben im ersten schritt, kein aktueller kurs mehr
* [ ] bei den sessions die aktivitäten
* [x] eher keine aufgaben
  * [x] übungsblätter und aufgaben aus analyse, db und sync entfernt
* [ ] laborstudie app testen lassen, mit mock daten

## Funktionen

### offline
  - Lokal (`lib/core/data/local_database.dart` mit sqflite), format wie in focus_period table.
  - kein login und kein sync, außer webapp wird in settings verbunden
