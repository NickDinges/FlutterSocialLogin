# Dokumentation

## Wo fange ich an?

| Du bist … | Lies zuerst |
|---|---|
| **neu im Thema** und willst es einfach zum Laufen bringen | [howto-einsteiger.md](howto-einsteiger.md): vom leeren Mac zum ersten Google-Login |
| App-Entwickler und willst das Paket in deine App einbauen | [../packages/social_login/README.md](../packages/social_login/README.md), dann [app.md](app.md) |
| verantwortlich für Server und Betrieb | [tls-setup.md](tls-setup.md) und [../backend/README.md](../backend/README.md) |
| verantwortlich für Sicherheit oder Datenschutz | [sicherheit.md](sicherheit.md) und [bekannte-grenzen.md](bekannte-grenzen.md) |
| dabei, ein **bestehendes Login mit E-Mail und Passwort** umzustellen | [migration-passwort-login.md](migration-passwort-login.md) |

## Alle Dokumente

| Dokument | Inhalt |
|---|---|
| [howto-einsteiger.md](howto-einsteiger.md) | Schritt-für-Schritt-Anleitung ohne Vorwissen, mit Begriffserklärungen und Hilfe bei Fehlern |
| [architektur.md](architektur.md) | Diagramme: Komponenten, Login-Abläufe (Browser, Apple nativ, Bridge), Vertrauensgrenzen, Profil- und Einwilligungsablauf, Logging |
| [sicherheit.md](sicherheit.md) | **alle Gefahren** an einem Ort und die Checkliste vor dem Livegang |
| [bekannte-grenzen.md](bekannte-grenzen.md) | was getestet ist und was nicht, was Anbieter (nicht) liefern, offene Punkte |
| [tls-setup.md](tls-setup.md) | HTTPS mit **Let's Encrypt** und nginx auf macOS und Linux, öffentlich erreichbar machen, Fehlerbehebung. Optional: Cloudflare Tunnel, eigene Zertifikate |
| [migration-passwort-login.md](migration-passwort-login.md) | Konzept: bestehendes Login mit E-Mail und Passwort sicher auf Social Login umstellen (Phasen, Datenmodell, Kontozuordnung, Hashes, API, Rollout, Tests) |
| [app.md](app.md) | Demo-App: Konfiguration, Ablauf nach dem Login, Einwilligungen, Code-Struktur |
| [../packages/social_login/README.md](../packages/social_login/README.md) | Paket: Integration, Anbieter, Plattform-Setup, Sicherheitsmodell, Profildaten pro Anbieter |
| [../backend/README.md](../backend/README.md) | Backend: Endpunkte, Prüfungen pro Anbieter, Logging (`trace`/`debug`/…), Audit-Log, Konfiguration |

## Markierungen

> [!CAUTION]
> Rote Kästen kennzeichnen **Gefahren**: Sicherheitslücken, Datenlecks, Kontoübernahmen oder rechtliche Risiken.

> [!WARNING]
> Gelbe Kästen bedeuten **Achtung**: Sonst funktioniert etwas nicht, oder es entstehen Kosten bzw. Datenverlust.

> [!IMPORTANT]
> Blaue Kästen enthalten **wichtige Hintergrundinformationen**.
