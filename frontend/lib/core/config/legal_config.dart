/// Compile-time configuration for the PulseChat legal documents.
///
/// Both documents currently live on the same ISP Corporation page, so both
/// URLs intentionally resolve to that shared page. Values can be overridden
/// at build time with `--dart-define=PRIVACY_POLICY_URL=...` and
/// `--dart-define=TERMS_AND_CONDITIONS_URL=...`; safe defaults are used when
/// the values are absent so the app stays buildable.
class LegalConfig {
  LegalConfig._();

  static const String privacyPolicyUrl = String.fromEnvironment(
    'PRIVACY_POLICY_URL',
    defaultValue: 'https://ispcorp.in/privacy-policy/',
  );

  static const String termsAndConditionsUrl = String.fromEnvironment(
    'TERMS_AND_CONDITIONS_URL',
    defaultValue: 'https://ispcorp.in/privacy-policy/',
  );
}
