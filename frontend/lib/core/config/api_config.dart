// API configuration is supplied at build time through API_BASE_URL.
// The frontend's local web launch profile sets the local backend explicitly;
// other environments should provide their own value.

class ApiConfig {
  ApiConfig._(); // prevent instantiation

  /// Base URL for the PulseChat FastAPI backend.
  ///
  /// Resolved at compile-time via the String.fromEnvironment mechanism so that
  /// no production URL is ever hard-coded in source.
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:8000',
  );
}
