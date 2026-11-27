-- Kurse, die die App auch ohne Web-App kennt (das Gegenstück zu init-db.sql
-- der Web-App). Wer hier einen Kurscode eingibt, tritt dem Kurs auf dem Gerät
-- bei; sobald die Web-App verbunden ist, wird der Beitritt dort nachgeholt.
--
-- Die Datei ist SQLite und läuft bei jedem Start in einer eigenen, leeren
-- Datenbank mit den Tabellen course und course_activation_code (Spalten wie
-- in der Web-App). Die Zeilen, die danach in diesen
-- Tabellen stehen, übernimmt die App.
--
-- Regeln:
--  * INSERT-Blöcke aus init-db.sql können kopiert werden; nur ein
--    angehängtes "ON DUPLICATE KEY UPDATE ..." muss weg (gibt es in SQLite
--    nicht).
--  * Dieselben IDs wie in der Datenbank der Web-App verwenden, sonst passen
--    Kurse und Sitzungen nach dem Verbinden nicht zusammen.
--  * Kein CREATE TABLE: die Tabellen gibt es schon.
--  * Ein Fehler (z. B. eine unbekannte Spalte) bricht den Start der App mit
--    der Nummer der Anweisung ab.
--
-- Ist die Web-App verbunden, gelten für deren Kurse die Daten der Web-App.

INSERT INTO `course` (`id`, `owner_id`, `title`, `description`) VALUES
(1, 1, 'Test Kurs', 'Ein Testkurs für Entwicklung');

INSERT INTO `course_activation_code` (`id`, `course_id`, `code`, `role`) VALUES
(1, 1, 'kurs001', 'student'),
(2, 1, 'tutor001', 'tutor');

INSERT INTO `course` (`id`, `owner_id`, `title`, `description`) VALUES
(2, 1, 'EiP', 'Einführung in die Programmierung'),
(3, 1, 'Algo I', 'Algorithmen und Datenstrukturen'),
(4, 1, 'Analysis', 'Analysis I');

INSERT INTO `course_activation_code` (`id`, `course_id`, `code`, `role`) VALUES
(3, 2, 'eip001', 'student'),
(4, 3, 'algo001', 'student'),
(5, 4, 'ana001', 'tutor');

-- Demo-Kurs: ohne Kurscode ist man in ihm, wie bei der Registrierung ohne
-- Code in der Web-App.
INSERT INTO `course` (`id`, `owner_id`, `title`, `description`) VALUES
(900, 1, 'Demo-Kurs', 'Beispielkurs zur Vorschau. Gib in den Einstellungen einen Kurscode ein, um einem echten Kurs beizutreten.');
