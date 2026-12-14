import 'package:dine_master/core/database/database_helper.dart';
import 'package:dine_master/screens/accounts_screen.dart';
import 'package:dine_master/screens/admin/components/table_configuration_dialog.dart';
import 'package:dine_master/screens/analytics_screen.dart';
import 'package:dine_master/screens/branch_selection_screen.dart';
import 'package:dine_master/screens/customers_screen.dart';
import 'package:dine_master/screens/dashboard_screen.dart';
import 'package:dine_master/screens/guest_menu_screen.dart';
import 'package:dine_master/screens/inventory_screen.dart';
import 'package:dine_master/screens/kitchen_screen.dart';
import 'package:dine_master/screens/live_tracking_screen.dart';
import 'package:dine_master/screens/login_screen.dart';
import 'package:dine_master/screens/menu_card_screen.dart';
import 'package:dine_master/screens/orders_history_screen.dart';
import 'package:dine_master/screens/overview_screen.dart';
import 'package:dine_master/screens/pos_screen.dart';
import 'package:dine_master/screens/printer_settings_screen.dart';
import 'package:dine_master/screens/products_management_screen.dart';
import 'package:dine_master/screens/recipe_management_screen.dart';
import 'package:dine_master/screens/restaurants_screen.dart';
import 'package:dine_master/screens/settings_screen.dart';
import 'package:dine_master/screens/splash_screen.dart';
import 'package:dine_master/screens/tables_screen.dart';
import 'package:dine_master/screens/user_management_screen.dart';
import 'package:dine_master/screens/waiter_order_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers/responsive_test_asset_bundle.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DatabaseHelper.databaseName = 'responsive_pages_test.db';
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'username': 'Asha',
      'role': 'OWNER',
      'use_backend_api': false,
      'current_restaurant_id': 1,
    });
    DatabaseHelper.currentRestaurantId = 1;
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
    DatabaseHelper.databaseName = 'dinemaster_restaurant.db';
    DatabaseHelper.currentRestaurantId = null;
  });

  testWidgets('routed pages lay out at mobile, tablet, and desktop sizes', (
    tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final pages = <({String name, Widget Function() build})>[
      (name: 'Splash', build: () => const SplashScreen()),
      (name: 'Login', build: () => const LoginScreen()),
      (
        name: 'Branch selection',
        build: () => BranchSelectionScreen(
          restaurantsLoader: () async => [
            {'id': 1, 'name': 'Central Kitchen'},
          ],
        ),
      ),
      (name: 'Guest menu', build: () => const GuestMenuScreen(token: '')),
      (name: 'Overview', build: () => const OverviewScreen()),
      (name: 'POS', build: () => const PosScreen()),
      (name: 'Orders', build: () => const OrdersHistoryScreen()),
      (name: 'Products', build: () => const ProductsManagementScreen()),
      (name: 'Accounts', build: () => const AccountsScreen()),
      (name: 'Customers', build: () => const CustomersScreen()),
      (name: 'Tables', build: () => const TablesScreen()),
      (name: 'Waiter ordering', build: () => const WaiterOrderScreen()),
      (name: 'Kitchen', build: () => const KitchenScreen()),
      (name: 'Live tracking', build: () => const LiveTrackingScreen()),
      (name: 'Inventory', build: () => const InventoryScreen()),
      (name: 'Analytics', build: () => const AnalyticsScreen()),
      (name: 'Settings', build: () => const SettingsScreen()),
      (name: 'User management', build: () => const UserManagementScreen()),
      (name: 'Menu card', build: () => const MenuCardScreen()),
      (
        name: 'Recipe management',
        build: () => RecipeManagementScreen(
          product: {'id': -1, 'name': 'Responsive test product'},
        ),
      ),
      (name: 'Printer settings', build: () => const PrinterSettingsScreen()),
      (name: 'Restaurants', build: () => const RestaurantsScreen()),
    ];
    final viewports = <({double width, double height})>[
      (width: 320, height: 568),
      (width: 360, height: 800),
      (width: 375, height: 812),
      (width: 478, height: 1024),
      (width: 390, height: 844),
      (width: 414, height: 896),
      (width: 430, height: 932),
      (width: 568, height: 320),
      (width: 667, height: 375),
      (width: 844, height: 390),
      (width: 600, height: 960),
      (width: 768, height: 1024),
      (width: 820, height: 1180),
      (width: 1024, height: 768),
      (width: 1280, height: 800),
      (width: 1440, height: 900),
      (width: 1920, height: 1080),
    ];

    tester.view.devicePixelRatio = 1;
    for (final page in pages) {
      for (final viewport in viewports) {
        tester.view.physicalSize = Size(viewport.width, viewport.height);
        await tester.pumpWidget(
          DefaultAssetBundle(
            bundle: ResponsiveTestAssetBundle(),
            child: MaterialApp(home: page.build()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        final exception = tester.takeException();
        expect(
          exception,
          isNull,
          reason:
              '${page.name} at ${viewport.width}x${viewport.height}\n$exception',
        );
      }
    }

    await tester.pumpWidget(const SizedBox.shrink());

    for (final page in pages.skip(4)) {
      final router = GoRouter(
        initialLocation: '/dashboard',
        routes: [
          ShellRoute(
            builder: (context, state, child) => DashboardScreen(
              child: child,
              restaurantsLoader: () async => [
                {'id': 1, 'name': 'Central Kitchen'},
              ],
            ),
            routes: [
              GoRoute(
                path: '/dashboard',
                builder: (context, state) => page.build(),
              ),
            ],
          ),
        ],
      );

      for (final viewport in viewports) {
        tester.view.physicalSize = Size(viewport.width, viewport.height);
        await tester.pumpWidget(
          DefaultAssetBundle(
            bundle: ResponsiveTestAssetBundle(),
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        final exception = tester.takeException();
        expect(
          exception,
          isNull,
          reason:
              '${page.name} in dashboard at '
              '${viewport.width}x${viewport.height}\n$exception',
        );
      }

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
    }
  });

  testWidgets('table configuration dialog fits short and narrow viewports', (
    tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    tester.view.devicePixelRatio = 1;
    for (final viewport in [
      const Size(320, 568),
      const Size(568, 320),
      const Size(600, 400),
    ]) {
      tester.view.physicalSize = viewport;
      await tester.pumpWidget(
        const MaterialApp(home: TableConfigurationDialog()),
      );
      await tester.pump(const Duration(milliseconds: 150));

      expect(
        tester.takeException(),
        isNull,
        reason: 'Table configuration at ${viewport.width}x${viewport.height}',
      );
    }

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('table configuration dialog remains usable with keyboard inset', (
    tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetViewInsets();
    });

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpWidget(
      const MaterialApp(home: TableConfigurationDialog()),
    );
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.text('Add New Type'));
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
