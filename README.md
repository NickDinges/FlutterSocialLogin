# Flutter Social Login

Ein Flutter-Projekt mit Social Logins für Google, Apple, Facebook, Microsoft, Amazon, GitHub, LinkedIn, X und beliebige OpenID-Connect-Anbieter. Der Schwerpunkt liegt auf Sicherheit und wenigen Abhängigkeiten.

```
packages/social_login/   wiederverwendbares Plugin, das in bestehende Apps eingebunden wird
app/                     Demo-App, die zeigt, wie man es integriert
```

Sicherheitsmodell, Backend-Anforderungen und das Setup pro Anbieter beschreibt **[packages/social_login/README.md](packages/social_login/README.md)**.

## Demo starten

```bash
cd app
cp config/social_login.example.json config/social_login.json   # Client-IDs eintragen
flutter run --dart-define-from-file=config/social_login.json
```

* Ist `BACKEND_URL` gesetzt, laufen alle Anbieter über dein Backend (empfohlen).
* Ist `BACKEND_URL` leer, werden nur Anbieter angezeigt, die einen Public Client erlauben: Google, Microsoft, X und Apple (nativ).
* Anbieter ohne Client-ID werden ausgeblendet.
* In die Konfiguration gehören nur öffentliche Client-IDs, **niemals Secrets**.

Den Code der Demo, der zur App gehört, findest du in `app/lib/auth/`. Bei der Integration in eine bestehende App ersetzt du `AuthController` durch deine eigene Session-Verwaltung.

## Entwicklung

```bash
cd packages/social_login && flutter test && flutter analyze
cd app && flutter test && flutter analyze
```
