import 'package:flutter/material.dart';

/// Neutral sign-in button. Before release, replace with each provider's
/// official branding assets and follow their guidelines (Apple HIG, Google
/// branding guidelines, ...).
class SocialButton extends StatelessWidget {
  const SocialButton({
    super.key,
    required this.providerId,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String providerId;
  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  static const Map<String, (Color, Color, IconData?)> _styles = {
    'apple': (Colors.black, Colors.white, Icons.apple),
    'google': (Colors.white, Colors.black87, null),
    'facebook': (Color(0xFF1877F2), Colors.white, Icons.facebook),
    'microsoft': (Color(0xFF2F2F2F), Colors.white, Icons.window),
    'amazon': (Color(0xFFFF9900), Colors.black, Icons.shopping_cart),
    'github': (Color(0xFF24292F), Colors.white, Icons.code),
    'linkedin': (Color(0xFF0A66C2), Colors.white, Icons.work),
    'x': (Colors.black, Colors.white, Icons.close),
  };

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) =
        _styles[providerId] ?? (Colors.white, Colors.black87, null);
    return SizedBox(
      height: 48,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          side: bg == Colors.white
              ? const BorderSide(color: Colors.black26)
              : BorderSide.none,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        onPressed: onPressed,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (busy)
              SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: fg),
              )
            else if (icon != null)
              Icon(icon, size: 20)
            else
              Text(
                label.characters.first,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            const SizedBox(width: 12),
            Text('Weiter mit $label'),
          ],
        ),
      ),
    );
  }
}
