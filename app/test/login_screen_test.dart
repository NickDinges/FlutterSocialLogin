import 'package:flutter_test/flutter_test.dart';
import 'package:social_login_demo/auth/auth_controller.dart';
import 'package:social_login_demo/main.dart';

import 'support.dart';

void main() {
  testWidgets('shows provider buttons and handles cancellation silently', (
    tester,
  ) async {
    final c = buildControllers(cancel: true);
    await tester.pumpWidget(
      SocialLoginDemoApp(auth: c.auth, profiles: c.profiles),
    );
    expect(find.text('Weiter mit Google'), findsOneWidget);

    await tester.tap(find.text('Weiter mit Google'));
    await tester.pumpAndSettle();

    expect(c.auth.state, isA<SignedOut>());
    expect((c.auth.state as SignedOut).error, isNull);
  });
}
