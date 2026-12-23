import 'dart:async';
import 'dart:convert';

import 'package:dine_master/core/theme/app_colors.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/api/api_mode.dart';
import '../core/database/database_helper.dart';
import '../repositories/restaurant_repository.dart';
import '../repositories/notification_repository.dart';
import '../repositories/user_repository.dart';
import '../services/backend_api_client.dart';
import '../services/sync_engine.dart';
import '../services/dashboard_activity.dart';
import '../widgets/notification_inbox_sheet.dart';
import '../widgets/app_loaders.dart';

class DashboardScreen extends StatefulWidget {
  final Widget child;
  final Future<List<Map<String, dynamic>>> Function()? restaurantsLoader;

  const DashboardScreen({
    super.key,
    required this.child,
    this.restaurantsLoader,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  List<Map<String, dynamic>> _restaurants = [];
  int? _selectedRestaurantId;
  String _username = 'User';
  String _role = 'STAFF';
  Set<String> _permissions = {};
  bool _accessLoaded = false;
  bool _notificationsEnabled = false;
  int _unreadNotificationCount = 0;
  bool _loadingNotificationCount = false;
  Timer? _notificationRefreshTimer;
  final ScrollController _navigationScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _loadRestaurants();
    _loadUserAccess();
    _notificationRefreshTimer = Timer.periodic(const Duration(seconds: 30), (
      _,
    ) {
      if (_notificationsEnabled) _refreshUnreadNotificationCount();
    });
  }

  @override
  void dispose() {
    _notificationRefreshTimer?.cancel();
    _navigationScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadUserAccess() async {
    final prefs = await SharedPreferences.getInstance();
    var role = RoleNames.canonical(prefs.getString('role') ?? 'STAFF');
    var permissions = <String>{};
    var permissionsResolved = false;
    final saved = prefs.getString('permissions');
    if (saved != null) {
      try {
        permissions = (jsonDecode(saved) as List)
            .map((permission) => permission.toString())
            .toSet();
        permissionsResolved = true;
      } catch (_) {
        permissions = {};
      }
    }
    final backendMode = await ApiMode.useBackendApi();
    if (backendMode) {
      try {
        final response = await const BackendApiClient().getJson(
          '/api/v1/auth/me/permissions',
        );
        if (response is Map && response['permissions'] is List) {
          permissions = (response['permissions'] as List)
              .map((permission) => permission.toString())
              .toSet();
          await prefs.setString(
            'permissions',
            jsonEncode(permissions.toList()),
          );
          permissionsResolved = true;
        }
      } catch (e) {
        debugPrint('Could not load role permissions: $e');
      }
    }
    if (!permissionsResolved && !backendMode) {
      permissions = _defaultPermissions(role);
    }

    if (!mounted) return;

    setState(() {
      _username = prefs.getString('username') ?? 'User';
      _role = role;
      _permissions = permissions;
      _accessLoaded = true;
      _notificationsEnabled =
          backendMode && permissions.contains('notification:view');
    });
    if (backendMode && permissions.contains('notification:view')) {
      _refreshUnreadNotificationCount();
    }
  }

  Future<void> _syncNow() async {
    if (kIsWeb) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Sync runs on the registered branch host. Open the Windows desktop app on that host to sync this branch.',
            ),
          ),
        );
      return;
    }
    await SyncEngine.instance.syncOnce();
    if (!mounted) return;

    final message = switch (SyncEngine.instance.status.value) {
      M28SyncStatus.disabled =>
        'Sync is not enabled. Register this device as the branch Edge host first.',
      M28SyncStatus.notRegistered =>
        'This device is not registered for branch sync yet.',
      M28SyncStatus.offline =>
        'You are offline. Changes remain saved locally and queued for sync.',
      M28SyncStatus.syncing => 'Sync is still in progress.',
      M28SyncStatus.authRequired =>
        'Sync authorization is required. Re-register this branch host.',
      M28SyncStatus.error =>
        'Sync failed: ${SyncEngine.instance.lastError.value ?? 'please try again.'}',
      M28SyncStatus.idle =>
        'Sync cycle finished. Pending orders, order items and KOTs were sent; menu updates were checked.',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refreshUnreadNotificationCount() async {
    if (_loadingNotificationCount) return;
    _loadingNotificationCount = true;
    try {
      final unread = await NotificationRepository().getNotifications(
        unreadOnly: true,
        limit: 100,
      );
      if (mounted) {
        setState(() => _unreadNotificationCount = unread.length);
      }
    } catch (error) {
      debugPrint('Could not load notification count: $error');
    } finally {
      _loadingNotificationCount = false;
    }
  }

  Future<void> _openNotifications() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => NotificationInboxSheet(
        onUnreadCountChanged: (count) {
          if (mounted) setState(() => _unreadNotificationCount = count);
        },
      ),
    );
    _refreshUnreadNotificationCount();
  }

  String _roleLabel(String role) {
    return switch (RoleNames.canonical(role)) {
      'OWNER' => 'Owner',
      'MANAGER' => 'Manager',
      'CASHIER' => 'Cashier',
      'WAITER' => 'Waiter',
      'CHEF' => 'Chef',
      'INVENTORY_MANAGER' => 'Inventory Manager',
      'SUPER_ADMIN' => 'System Admin',
      'STAFF' => 'Staff',
      _ => role.replaceAll('_', ' '),
    };
  }

  Set<String> _defaultPermissions(String role) {
    switch (RoleNames.canonical(role)) {
      case 'OWNER':
      case 'MANAGER':
        return {
          'dashboard:view',
          'table:view',
          'order:create',
          'order:view',
          'kot:view',
          'bill:generate',
          'menu:manage',
          'menu:view',
          'inventory:view',
          'expense:view',
          'customer:view',
          'user:view',
          'branch:view',
          'settings:view',
          'report:sales',
          'report:kitchen',
          'report:inventory',
          'report:finance',
        };
      case 'CASHIER':
        return {
          'table:view',
          'order:create',
          'order:view',
          'kot:view',
          'bill:generate',
          'menu:view',
          'customer:view',
          'report:sales',
        };
      case 'WAITER':
        return {
          'table:view',
          'order:create',
          'order:view',
          'kot:view',
          'customer:view',
        };
      case 'CHEF':
        return {
          'dashboard:view',
          'kot:view',
          'order:view',
          'menu:view',
          'inventory:view',
          'report:kitchen',
        };
      case 'INVENTORY_MANAGER':
        return {
          'dashboard:view',
          'inventory:view',
          'menu:view',
          'report:inventory',
          'branch:view',
        };
      default:
        return {};
    }
  }

  bool _canOpen(Map<String, dynamic> item) {
    final required = item['permissions'] as List<String>;
    return required.any(_permissions.contains);
  }

  void _selectRestaurant(int? value) {
    setState(() {
      _selectedRestaurantId = value;

      if (!kIsWeb) {
        DatabaseHelper.currentRestaurantId = value;
      }

      if (value != null) {
        ApiMode.setCurrentRestaurantId(value);
      }
    });
  }

  Future<void> _loadRestaurants() async {
    try {
      final List<Map<String, dynamic>> restaurants =
          await (widget.restaurantsLoader?.call() ??
              RestaurantRepository().getRestaurants());

      if (!mounted) return;

      setState(() {
        _restaurants = restaurants;

        if (restaurants.isNotEmpty) {
          final firstId = (restaurants.first['id'] as num).toInt();
          final savedId = DatabaseHelper.currentRestaurantId;

          _selectedRestaurantId =
              restaurants.any(
                (restaurant) => (restaurant['id'] as num).toInt() == savedId,
              )
              ? savedId
              : firstId;

          DatabaseHelper.currentRestaurantId = _selectedRestaurantId;

          if (_selectedRestaurantId != null) {
            ApiMode.setCurrentRestaurantId(_selectedRestaurantId!);
          }
        } else {
          _selectedRestaurantId = null;
        }
      });
    } catch (e) {
      debugPrint('Failed to load restaurants: $e');
    }
  }

  final List<Map<String, dynamic>> _navItems = [
    {
      'icon': Icons.dashboard_outlined,
      'selectedIcon': Icons.dashboard,
      'label': 'Dashboard',
      'route': '/dashboard',
      'category': 'Overview',
      'permissions': <String>['dashboard:view'],
    },
    {
      'icon': Icons.table_bar_outlined,
      'selectedIcon': Icons.table_bar,
      'label': 'Tables',
      'route': '/dashboard/tables',
      'category': 'Operations',
      'permissions': <String>['table:view'],
    },
    {
      'icon': Icons.assignment_turned_in_outlined,
      'selectedIcon': Icons.assignment_turned_in,
      'label': 'Waiter Ordering',
      'route': '/dashboard/waiter_order',
      'category': 'Operations',
      'permissions': <String>['order:create'],
    },
    {
      'icon': Icons.kitchen_outlined,
      'selectedIcon': Icons.kitchen,
      'label': 'Kitchen KOT',
      'route': '/dashboard/kitchen',
      'category': 'Operations',
      'permissions': <String>['kot:view'],
    },
    {
      'icon': Icons.track_changes,
      'selectedIcon': Icons.track_changes,
      'label': 'Live Tracking',
      'route': '/dashboard/live_tracking',
      'category': 'Operations',
      'permissions': <String>['order:view'],
    },
    {
      'icon': Icons.point_of_sale_outlined,
      'selectedIcon': Icons.point_of_sale,
      'label': 'POS Billing',
      'route': '/dashboard/pos',
      'category': 'Billing',
      'permissions': <String>['bill:generate'],
    },
    {
      'icon': Icons.history_outlined,
      'selectedIcon': Icons.history,
      'label': 'Order History',
      'route': '/dashboard/orders',
      'category': 'Billing',
      'permissions': <String>['order:view'],
    },
    {
      'icon': Icons.restaurant_menu_outlined,
      'selectedIcon': Icons.restaurant_menu,
      'label': 'Food Products',
      'route': '/dashboard/products_manage',
      'category': 'Management',
      'permissions': <String>['menu:manage'],
    },
    {
      'icon': Icons.menu_book_outlined,
      'selectedIcon': Icons.menu_book,
      'label': 'Menu Card',
      'route': '/dashboard/menu_card',
      'category': 'Management',
      'permissions': <String>['menu:view'],
    },
    {
      'icon': Icons.inventory_2_outlined,
      'selectedIcon': Icons.inventory,
      'label': 'Inventory',
      'route': '/dashboard/inventory',
      'category': 'Management',
      'permissions': <String>['inventory:view'],
    },
    {
      'icon': Icons.account_balance_outlined,
      'selectedIcon': Icons.account_balance,
      'label': 'Accounts',
      'route': '/dashboard/accounts',
      'category': 'Management',
      'permissions': <String>['expense:view', 'report:finance'],
    },
    {
      'icon': Icons.people_alt_outlined,
      'selectedIcon': Icons.people_alt,
      'label': 'Customers',
      'route': '/dashboard/customers',
      'category': 'Management',
      'permissions': <String>['customer:view'],
    },
    {
      'icon': Icons.analytics_outlined,
      'selectedIcon': Icons.analytics,
      'label': 'Analytics',
      'route': '/dashboard/analytics',
      'category': 'Admin',
      'permissions': <String>[
        'report:sales',
        'report:kitchen',
        'report:inventory',
        'report:finance',
      ],
    },
    {
      'icon': Icons.people_outline,
      'selectedIcon': Icons.people,
      'label': 'Staff Management',
      'route': '/dashboard/user_management',
      'category': 'Admin',
      'permissions': <String>['user:view'],
    },
    {
      'icon': Icons.access_time_outlined,
      'selectedIcon': Icons.access_time_filled,
      'label': 'Staff Attendance',
      'route': '/dashboard/staff_attendance',
      'category': 'Admin',
      'permissions': <String>['shift:open', 'shift:manage', 'attendance:view'],
    },
    {
      'icon': Icons.rate_review_outlined,
      'selectedIcon': Icons.rate_review,
      'label': 'Customer Feedback',
      'route': '/dashboard/feedback',
      'category': 'Management',
      'permissions': <String>['feedback:view'],
    },
    {
      'icon': Icons.restaurant_outlined,
      'selectedIcon': Icons.restaurant,
      'label': 'Restaurants',
      'route': '/dashboard/restaurants',
      'category': 'Admin',
      'permissions': <String>['branch:view'],
    },
    {
      'icon': Icons.settings_outlined,
      'selectedIcon': Icons.settings,
      'label': 'Settings',
      'route': '/dashboard/settings',
      'category': 'Admin',
      'permissions': <String>['settings:view'],
    },
  ];

  Widget _buildSidebar(BuildContext context, int activeIndex) {
    final visibleNavItems = _navItems.where(_canOpen).toList();
    return Container(
      width: 272,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF292B2D), Color(0xFF191B1D)],
        ),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(22, 24, 20, 22),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: Image.asset(
                    'assets/images/logo.jpg',
                    height: 42,
                    width: 42,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'DINE MASTER',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: .8,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'Hi, $_username',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white12, height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 12),
              children: _buildNavSections(
                context,
                activeIndex,
                visibleNavItems,
              ),
            ),
          ),
          const Divider(color: Colors.white12, height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .055),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: .08)),
              ),
              child: ListTile(
                dense: true,
                leading: const CircleAvatar(
                  radius: 18,
                  backgroundColor: Colors.white,
                  child: Icon(
                    Icons.person_rounded,
                    color: AppColors.primary,
                    size: 19,
                  ),
                ),
                title: Text(
                  _username,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
                subtitle: Text(
                  _roleLabel(_role),
                  style: TextStyle(color: Colors.white60, fontSize: 10),
                ),
                trailing: IconButton(
                  tooltip: 'Log out',
                  icon: const Icon(
                    Icons.logout_rounded,
                    color: Colors.white70,
                    size: 18,
                  ),
                  onPressed: () async {
                    await UserRepository().logout();

                    if (context.mounted) {
                      context.go('/');
                    }
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 1024;
    final isCompact = width < 600;
    final String location = GoRouterState.of(context).uri.path;
    if (DashboardActivity.activeRoute != location) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) DashboardActivity.activateRoute(location);
      });
    }
    final visibleNavItems = _navItems.where(_canOpen).toList();

    int activeIndex = visibleNavItems.indexWhere(
      (item) => item['route'] == location,
    );

    if (activeIndex == -1) {
      int bestMatchLength = 0;

      for (int i = 0; i < visibleNavItems.length; i++) {
        final route = visibleNavItems[i]['route'] as String;

        if (location.startsWith(route) && route.length > bestMatchLength) {
          bestMatchLength = route.length;
          activeIndex = i;
        }
      }
    }

    if (activeIndex == -1 && visibleNavItems.isNotEmpty) {
      activeIndex = 0;
      if (_accessLoaded && location.startsWith('/dashboard')) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) context.go(visibleNavItems.first['route'] as String);
        });
      }
    }

    return Scaffold(
      body: Column(
        children: [
                AppBar(
                  automaticallyImplyLeading: false,
                  titleSpacing: isCompact ? 16 : 24,
                  title: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(7),
                            child: Image.asset(
                              'assets/images/logo.jpg',
                              width: 30,
                              height: 30,
                              fit: BoxFit.cover,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            activeIndex >= 0 &&
                                    activeIndex < visibleNavItems.length
                                ? visibleNavItems[activeIndex]['label'] as String
                                : 'Workspace',
                            style: const TextStyle(
                              color: AppColors.ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.25,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  flexibleSpace: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border(
                        bottom: BorderSide(
                          color: AppColors.line.withValues(alpha: .8),
                        ),
                      ),
                    ),
                  ),
                  actions: [
                    ValueListenableBuilder<M28SyncStatus>(
                      valueListenable: SyncEngine.instance.status,
                      builder: (context, status, _) {
                        final (icon, color, label) = switch (status) {
                          M28SyncStatus.notRegistered => (
                            Icons.devices_other_outlined,
                            Colors.orange,
                            'Edge host not registered',
                          ),
                          M28SyncStatus.offline => (
                            Icons.cloud_off_outlined,
                            Colors.blueGrey,
                            'Offline; changes remain queued',
                          ),
                          M28SyncStatus.idle => (
                            Icons.cloud_done_outlined,
                            Colors.green,
                            'Synchronization current',
                          ),
                          M28SyncStatus.syncing => (
                            Icons.sync,
                            Colors.blue,
                            'Synchronization in progress',
                          ),
                          M28SyncStatus.authRequired => (
                            Icons.lock_outline,
                            Colors.orange,
                            'Edge host authorization required',
                          ),
                          M28SyncStatus.error => (
                            Icons.error_outline,
                            Colors.red,
                            SyncEngine.instance.lastError.value ??
                                'Synchronization failed; retry is scheduled',
                          ),
                          M28SyncStatus.disabled => (
                            Icons.sync_disabled,
                            Colors.grey,
                            'Synchronization disabled',
                          ),
                        };
                        return Tooltip(
                          message: '$label. Tap to sync now.',
                          child: IconButton(
                            onPressed: status == M28SyncStatus.syncing
                                ? null
                                : _syncNow,
                            icon: Icon(icon, color: color, size: 20),
                            splashRadius: 20,
                          ),
                        );
                      },
                    ),
                    if (_restaurants.isNotEmpty && isCompact)
                      PopupMenuButton<int>(
                        tooltip: 'Select restaurant',
                        icon: const Icon(
                          Icons.storefront_outlined,
                          color: AppColors.orange,
                        ),
                        onSelected: _selectRestaurant,
                        itemBuilder: (context) =>
                            _restaurants.map((restaurant) {
                              final id = (restaurant['id'] as num).toInt();
                              return PopupMenuItem<int>(
                                value: id,
                                child: Row(
                                  children: [
                                    if (id == _selectedRestaurantId)
                                      const Icon(Icons.check, size: 18)
                                    else
                                      const SizedBox(width: 18),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        restaurant['name']?.toString() ?? '',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                      )
                    else if (_restaurants.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.symmetric(vertical: 15),
                        padding: const EdgeInsets.only(left: 10, right: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFAF8F6),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: AppColors.line),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.storefront_outlined,
                              color: AppColors.orange,
                              size: 17,
                            ),
                            const SizedBox(width: 6),
                            DropdownButtonHideUnderline(
                              child: DropdownButton<int>(
                                value: _selectedRestaurantId,
                                isDense: true,
                                iconSize: 17,
                                borderRadius: BorderRadius.circular(12),
                                items: _restaurants.map((restaurant) {
                                  return DropdownMenuItem<int>(
                                    value: (restaurant['id'] as num).toInt(),
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxWidth: isDesktop ? 176 : 104,
                                      ),
                                      child: Text(
                                        restaurant['name']?.toString() ?? '',
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppColors.ink,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                                onChanged: _selectRestaurant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(width: 8),
                    if (_notificationsEnabled)
                      IconButton(
                        tooltip: 'Notifications',
                        icon: _NotificationBellIcon(
                          unreadCount: _unreadNotificationCount,
                        ),
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFFFAF8F6),
                          foregroundColor: AppColors.ink,
                          side: const BorderSide(color: AppColors.line),
                        ),
                        onPressed: _openNotifications,
                      ),
                    IconButton(
                      tooltip: 'Log out',
                      icon: const Icon(Icons.logout_rounded),
                      onPressed: () async {
                        await UserRepository().logout();
                        if (context.mounted) context.go('/');
                      },
                    ),
                    const SizedBox(width: 6),
                  ],
                ),
                Container(
                  height: 58,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border(
                      bottom: BorderSide(
                        color: AppColors.line.withValues(alpha: .8),
                      ),
                    ),
                  ),
                  child: Listener(
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent &&
                          _navigationScrollController.hasClients) {
                        final position = _navigationScrollController.position;
                        final delta = event.scrollDelta.dx != 0
                            ? event.scrollDelta.dx
                            : event.scrollDelta.dy;
                        _navigationScrollController.jumpTo(
                          (position.pixels + delta).clamp(
                            position.minScrollExtent,
                            position.maxScrollExtent,
                          ).toDouble(),
                        );
                      }
                    },
                    child: Scrollbar(
                      controller: _navigationScrollController,
                      thumbVisibility: true,
                      trackVisibility: true,
                      scrollbarOrientation: ScrollbarOrientation.bottom,
                      child: SingleChildScrollView(
                        controller: _navigationScrollController,
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(14, 7, 14, 10),
                        child: Row(
                      children: List.generate(visibleNavItems.length, (index) {
                        final item = visibleNavItems[index];
                        final selected = index == activeIndex;
                        return Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => context.go(item['route'] as String),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? AppColors.orange.withValues(alpha: .12)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: selected
                                      ? AppColors.orange.withValues(alpha: .28)
                                      : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    selected
                                        ? item['selectedIcon'] as IconData
                                        : item['icon'] as IconData,
                                    size: 17,
                                    color: selected
                                        ? AppColors.orange
                                        : AppColors.ink.withValues(alpha: .66),
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    item['label'] as String,
                                    style: TextStyle(
                                      color: selected
                                          ? AppColors.orange
                                          : AppColors.ink.withValues(alpha: .78),
                                      fontSize: 12,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Container(
                    color: AppColors.background,
                    child: KeyedSubtree(
                      key: ValueKey(_selectedRestaurantId),
                      child: !_accessLoaded
                          ? const AppPageSkeleton(
                              type: AppSkeletonType.dashboard,
                            )
                          : visibleNavItems.isEmpty
                          ? const Center(
                              child: Text(
                                'Your account does not have access to any screens.',
                              ),
                            )
                          : widget.child,
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  List<Widget> _buildNavSections(
    BuildContext context,
    int activeIndex,
    List<Map<String, dynamic>> visibleNavItems,
  ) {
    final isDesktop = MediaQuery.of(context).size.width >= 1024;
    final Map<String, List<int>> categories = {};

    for (int i = 0; i < visibleNavItems.length; i++) {
      final cat = visibleNavItems[i]['category'] ?? 'General';
      categories.putIfAbsent(cat as String, () => []).add(i);
    }

    final List<Widget> widgets = [];

    categories.forEach((categoryName, indices) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 17, 14, 8),
          child: Text(
            categoryName.toUpperCase(),
            style: const TextStyle(
              color: Color(0xFF9A9C9E),
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.5,
            ),
          ),
        ),
      );

      for (final index in indices) {
        final item = visibleNavItems[index];
        final isSelected = activeIndex == index;

        widgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 2),
            child: Container(
              decoration: isSelected
                  ? BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppColors.orange.withValues(alpha: .24),
                          AppColors.orange.withValues(alpha: .10),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: AppColors.orange.withValues(alpha: .24),
                      ),
                    )
                  : null,
              child: ListTile(
                dense: true,
                minVerticalPadding: 2,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                minLeadingWidth: 30,
                horizontalTitleGap: 9,
                visualDensity: const VisualDensity(vertical: -1),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
                leading: Icon(
                  isSelected
                      ? item['selectedIcon'] as IconData
                      : item['icon'] as IconData,
                  color: isSelected ? const Color(0xFFFFA476) : Colors.white60,
                  size: 19,
                ),
                title: Text(
                  item['label'] as String,
                  style: TextStyle(
                    color: isSelected ? Colors.white : Colors.white70,
                    fontSize: 12.5,
                    fontWeight: isSelected
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
                selected: isSelected,
                selectedTileColor: Colors.transparent,
                splashColor: AppColors.orange.withValues(alpha: .16),
                hoverColor: Colors.white.withValues(alpha: .07),
                trailing: isSelected
                    ? const Icon(
                        Icons.circle,
                        color: Color(0xFFFFA476),
                        size: 6,
                      )
                    : null,
                onTap: () {
                  if (!isDesktop) {
                    Navigator.of(context).pop();
                  }

                  context.go(item['route'] as String);
                },
              ),
            ),
          ),
        );
      }
    });

    return widgets;
  }
}

class _NotificationBellIcon extends StatelessWidget {
  final int unreadCount;

  const _NotificationBellIcon({required this.unreadCount});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 24,
      height: 24,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Align(
            alignment: Alignment.center,
            child: Icon(Icons.notifications_none_rounded, size: 21),
          ),
          if (unreadCount > 0)
            Positioned(
              top: -5,
              right: -7,
              child: Container(
                constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: AppColors.orange,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                alignment: Alignment.center,
                child: Text(
                  unreadCount > 99 ? '99+' : '$unreadCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    height: 1,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
