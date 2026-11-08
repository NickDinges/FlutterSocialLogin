import 'package:flutter/material.dart';

import '../profile/consent.dart';
import '../profile/profile_controller.dart';
import '../profile/user_profile.dart';
import 'address_form_screen.dart';
import 'consent_dialogs.dart';

/// Asks for all optional data once, right after the required data was
/// entered: first the shipping address, then notifications.
Future<void> runOptionalOnboarding(
  BuildContext context,
  ProfileController controller,
) async {
  await addAddressFlow(context, controller);
  if (!context.mounted) return;

  final profile = controller.profile!;
  final granted = await showNotificationOptInDialog(
    context,
    email: profile.email,
    phone: profile.phone,
  );
  for (final purpose in [
    ConsentPurpose.shippingUpdatesEmail,
    ConsentPurpose.shippingUpdatesSms,
  ]) {
    await controller.setConsent(purpose, granted: granted.contains(purpose));
  }
  await controller.markOptionalPromptsShown();
}

/// Opt-in dialog followed by the address form. The consent is only recorded
/// as granted once the user actually saved an address.
Future<void> addAddressFlow(
  BuildContext context,
  ProfileController controller,
) async {
  final wantsAddress = await showAddressOptInDialog(context);
  if (!context.mounted) return;
  final address = wantsAddress
      ? await openAddressForm(context, controller)
      : null;
  if (address == null) {
    await controller.setConsent(
      ConsentPurpose.storeShippingAddress,
      granted: false,
    );
  }
}

/// Opens the address form (for adding or editing) and saves the result.
Future<PostalAddress?> openAddressForm(
  BuildContext context,
  ProfileController controller,
) async {
  final profile = controller.profile!;
  final address = await Navigator.push<PostalAddress>(
    context,
    MaterialPageRoute(
      builder: (_) => AddressFormScreen(
        defaultRecipient: profile.fullName,
        initial: profile.address,
        suggestion: controller.providerAddress,
      ),
    ),
  );
  if (address != null) await controller.saveAddress(address);
  return address;
}
