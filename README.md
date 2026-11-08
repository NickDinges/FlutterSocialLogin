# Flutter Social Login

Social Login für Flutter-Apps mit Google, Apple, Facebook, Microsoft, Amazon, GitHub, LinkedIn, X und beliebigen OpenID-Connect-Anbietern. Dazu gehören ein Dart-Backend, das jeden Login kryptografisch prüft und protokolliert, sowie eine Demo-App mit Profil- und Einwilligungsverwaltung. Der Schwerpunkt liegt auf **Sicherheit** und **wenigen Abhängigkeiten**.

```mermaid
flowchart LR
    APP["📱 Flutter-App<br/>+ Paket social_login"] -->|"Login"| IDP["Google, Apple,<br/>Facebook, …"]
    APP -->|"HTTPS (Let's Encrypt)"| NG["nginx"] --> BE["Dart-Backend<br/>prüft, Session, Audit-Log"]
    BE -->|"Gegenprobe"| IDP
```

## Schnellstart

* **Neu in dem Thema?** Folge der [Einsteiger-Anleitung](docs/howto-einsteiger.md): vom leeren Mac zum ersten Google-Login, mit echtem HTTPS-Zertifikat von Let's Encrypt.
* **Alle Dokumente:** [docs/README.md](docs/README.md)

> [!CAUTION]
> **Bevor du etwas veröffentlichst, lies [docs/sicherheit.md](docs/sicherheit.md).** Dort steht alles, was gefährlich ist: Secrets, Server-Konfiguration, Konten, Logs, Recht. Außerdem enthält die Seite eine Checkliste vor dem Livegang. Welche Teile noch **nicht auf echten Geräten getestet** sind, steht in [docs/bekannte-grenzen.md](docs/bekannte-grenzen.md).

## Bestandteile

| Ordner | Inhalt | Doku |
|---|---|---|
| `packages/social_login/` | wiederverwendbares Flutter-Plugin (Android, iOS, macOS), das in bestehende Apps eingebunden wird | [README](packages/social_login/README.md) |
| `app/` | Demo-App: Login, Profil, Opt-in-Dialoge | [docs/app.md](docs/app.md) |
| `backend/` | Dart-Backend (shelf): Code-Austausch, Signaturprüfung, Sessions, Audit- und Debug-Logging | [README](backend/README.md) |
| `deploy/` | nginx-Vorlagen, Let's-Encrypt-Skript für macOS, launchd- und systemd-Dienste, Log-Rotation | [docs/tls-setup.md](docs/tls-setup.md) |
| `docs/` | Anleitungen, Architektur mit Diagrammen, Sicherheit, bekannte Grenzen | [docs/README.md](docs/README.md) |

## Entwicklung

```bash
(cd packages/social_login && flutter analyze && flutter test)
(cd app && flutter analyze && flutter test)
(cd backend && dart analyze && dart test)
```

Die CI (`.github/workflows/ci.yml`) führt dieselben Prüfungen bei jedem Push aus.
