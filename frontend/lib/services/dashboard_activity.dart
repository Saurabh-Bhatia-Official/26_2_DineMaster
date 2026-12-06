/// Tracks the dashboard tab currently visible in the stateful shell.
class DashboardActivity {
  DashboardActivity._();

  static String activeRoute = '';
  static final Map<String, void Function()> _reloaders = {};
  static final Set<String> _staleRoutes = {};

  static bool isActive(String route) => activeRoute == route;

  static void register(String route, void Function() reload) {
    _reloaders[route] = reload;
  }

  static void unregister(String route) {
    _reloaders.remove(route);
    _staleRoutes.remove(route);
  }

  static void markDataChanged() {
    for (final route in _reloaders.keys) {
      if (route != activeRoute) _staleRoutes.add(route);
    }
  }

  static void activateRoute(String route) {
    final routeChanged = activeRoute != route;
    activeRoute = route;
    final wasStale = _staleRoutes.remove(route);
    // Screens can remain mounted while another dashboard tab is visible, so
    // data may change remotely without a local invalidation event. Refresh
    // whenever a route becomes visible again.
    if (routeChanged || wasStale) _reloaders[route]?.call();
  }
}
