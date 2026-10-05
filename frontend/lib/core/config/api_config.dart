// API configuration for different environments.
//
// For Android emulator local dev:   http://10.0.2.2:8000
// For desktop/web local dev:        http://localhost:8000
// Set DEV_API_URL env at build time to override.
//
// Usage: ApiConfig.baseUrl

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
