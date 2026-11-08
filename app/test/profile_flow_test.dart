import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:social_login/social_login.dart';
import 'package:social_login_demo/auth/auth_controller.dart';
import 'package:social_login_demo/main.dart';
import 'package:social_login_demo/profile/profile_controller.dart';
import 'package:social_login_demo/profile/consent.dart';

import 'support.dart';

typedef Controllers = ({
  AuthController auth,
  ProfileController profiles,
  SessionStore store,
});

void main() {
  Future<void> signIn(WidgetTester tester, Controllers c) async {
    await tester.pumpWidget(
      SocialLoginDemoApp(auth: c.auth, profiles: c.profiles),
    );
    await tester.tap(find.text('Weiter mit Google'));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  testWidgets('prefills provider data, requires phone, runs opt-ins and '
      'shows everything on the profile', (tester) async {
    tester.view
      ..physicalSize = const Size(900, 1800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = buildControllers(user: googleUser);
    await signIn(tester, c);

    // Required data, pre-filled where the provider delivered it.
    expect(find.text('Profil vervollständigen'), findsOneWidget);
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('ada@example.com'), findsOneWidget);
    expect(
      find.text('Für Bestellbestätigung und Rechnung · von Google übernommen'),
      findsOneWidget,
    );

    // Phone is required and must be international.
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    expect(find.text('Telefonnummer ist erforderlich'), findsOneWidget);
    await tester.enterText(field('Telefonnummer'), '0171 1234567');
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    expect(
      find.text('Bitte mit Ländervorwahl, z. B. +49 171 1234567'),
      findsOneWidget,
    );
    await tester.enterText(field('Telefonnummer'), '+49 171 1234567');
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();

    // Optional: shipping address opt-in with explanation.
    expect(find.text('Lieferadresse speichern?'), findsOneWidget);
    expect(
      find.textContaining('ausschließlich für den Versand'),
      findsOneWidget,
    );
    await tester.tap(find.text('Adresse hinzufügen'));
    await tester.pumpAndSettle();

    // Address form pre-filled from the provider suggestion.
    expect(find.text('Hauptstraße 1'), findsOneWidget);
    expect(find.text('Ada Lovelace'), findsOneWidget);
    await tester.tap(find.text('Adresse speichern'));
    await tester.pumpAndSettle();

    // Optional: notifications, nothing pre-selected.
    expect(
      find.text('Über deine Bestellungen informiert werden?'),
      findsOneWidget,
    );
    final boxes = tester.widgetList<CheckboxListTile>(
      find.byType(CheckboxListTile),
    );
    expect(boxes.every((b) => b.value == false), isTrue);
    final sms = find.widgetWithText(
      CheckboxListTile,
      ConsentPurpose.shippingUpdatesSms.title,
    );
    await tester.ensureVisible(sms);
    await tester.tap(sms);
    await tester.pump();
    await tester.tap(find.text('Auswahl bestätigen'));
    await tester.pumpAndSettle();

    // Profile shows all data.
    expect(find.text('Mein Profil'), findsOneWidget);
    expect(find.text('Lovelace'), findsOneWidget);
    expect(find.text('ada@example.com'), findsWidgets);
    expect(find.text('+491711234567'), findsWidgets);
    expect(find.text('✓ bestätigt durch Google'), findsOneWidget);
    expect(find.text('10115 Berlin'), findsOneWidget);
    expect(find.text('Deutschland'), findsOneWidget);

    final profile = c.profiles.profile!;
    expect(profile.hasConsent(ConsentPurpose.storeShippingAddress), isTrue);
    expect(profile.hasConsent(ConsentPurpose.shippingUpdatesSms), isTrue);
    expect(profile.hasConsent(ConsentPurpose.shippingUpdatesEmail), isFalse);
    expect(
      profile.consents[ConsentPurpose.shippingUpdatesEmail]!.granted,
      isFalse,
    );

    // Withdrawing the address consent deletes the address.
    await tester.tap(find.text('Entfernen & Einwilligung widerrufen'));
    await tester.pumpAndSettle();
    expect(find.text('Keine Adresse gespeichert.'), findsOneWidget);
    expect(c.profiles.profile!.address, isNull);

    // Enabling e-mail updates requires confirming the explanation.
    await tester.tap(find.text(ConsentPurpose.shippingUpdatesEmail.title));
    await tester.pumpAndSettle();
    expect(
      find.text(ConsentPurpose.shippingUpdatesEmail.explanation),
      findsOneWidget,
    );
    await tester.tap(find.text('Zustimmen'));
    await tester.pumpAndSettle();
    expect(
      c.profiles.profile!.hasConsent(ConsentPurpose.shippingUpdatesEmail),
      isTrue,
    );
  });

  testWidgets('declining all optional data stores nothing optional', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(900, 1800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = buildControllers(user: googleUser);
    await signIn(tester, c);

    await tester.enterText(field('Telefonnummer'), '+41 79 123 45 67');
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nicht jetzt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nicht jetzt'));
    await tester.pumpAndSettle();

    expect(find.text('Mein Profil'), findsOneWidget);
    final profile = c.profiles.profile!;
    expect(profile.address, isNull);
    for (final purpose in ConsentPurpose.values) {
      expect(profile.hasConsent(purpose), isFalse);
    }
    expect(find.text('+41791234567'), findsWidgets);
  });

  testWidgets('a changed e-mail address is no longer marked verified', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(900, 1800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = buildControllers(user: googleUser);
    await signIn(tester, c);
    await tester.enterText(field('E-Mail'), 'other@example.com');
    await tester.enterText(field('Telefonnummer'), '+491711234567');
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    expect(c.profiles.profile!.emailVerified, isFalse);
  });
}
