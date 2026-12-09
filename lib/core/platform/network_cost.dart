import 'network_cost_io.dart' if (dart.library.js_interop) 'network_cost_web.dart' as implementation;

class NetworkCost {
  NetworkCost._();

  static Future<bool> Function() probe = implementation.metered;

  static Future<bool> metered() => probe();
}
