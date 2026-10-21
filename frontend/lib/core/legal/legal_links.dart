import 'package:flutter/material.dart';

import '../config/legal_config.dart';
import 'legal_launcher.dart';

/// Understated row of clickable legal links:
/// `Terms & Conditions · Privacy Policy`.
///
/// Used on the authentication screens. Both documents currently share a single
/// page, so both links open the same configured URL.
class LegalLinks extends StatelessWidget {
  const LegalLinks({super.key, this.keyPrefix = 'legal'});

  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final baseStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: colorScheme.onSurfaceVariant, fontSize: 12);
    final linkStyle = baseStyle?.copyWith(
      color: colorScheme.secondary,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
    );

    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton(
          key: Key('${keyPrefix}_terms_link'),
          onPressed: () =>
              LegalLauncher.open(context, LegalConfig.termsAndConditionsUrl),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text('Terms & Conditions', style: linkStyle),
        ),
        Text('·', style: baseStyle),
        TextButton(
          key: Key('${keyPrefix}_privacy_link'),
          onPressed: () =>
              LegalLauncher.open(context, LegalConfig.privacyPolicyUrl),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text('Privacy Policy', style: linkStyle),
        ),
      ],
    );
  }
}
