import 'package:dine_master/screens/login_screen.dart';
import 'package:dine_master/screens/branch_selection_screen.dart';
import 'package:dine_master/core/database/database_helper.dart';
import 'package:dine_master/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/responsive_test_asset_bundle.dart';

void main() {
  Future<void> pumpLogin(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: ResponsiveTestAssetBundle(),
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Register'), findsOneWidget);
  }

  testWidgets('login layout adapts across laptop, tablet, and mobile', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await pumpLogin(tester, const Size(1366, 768));
    expect(find.text('A better way to\nrun your restaurant.'), findsOneWidget);
    expect(find.byType(Image), findsNWidgets(2));

    await pumpLogin(tester, const Size(1024, 768));
    expect(find.text('DineMaster'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    await pumpLogin(tester, const Size(390, 844));
    expect(find.text('DineMaster'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    for (final width in [320.0, 375, 430, 600, 768, 900, 1280, 1440, 1920]) {
      await pumpLogin(tester, Size(width.toDouble(), 900));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('application preserves the real viewport at all target widths', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final width in [
      320.0,
      375,
      390,
      430,
      600,
      768,
      900,
      1024,
      1280,
      1366,
      1440,
      1920,
    ]) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width.toDouble(), 900);
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: ResponsiveTestAssetBundle(),
          child: const MyApp(initialLocation: '/'),
        ),
      );
      await tester.pump();

      expect(
        MediaQuery.sizeOf(tester.element(find.byType(LoginScreen))).width,
        width.toDouble(),
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('branch selection adapts and filters API branch data', (
    WidgetTester tester,
  ) async {
    final branches = [
      {
        'id': 1,
        'name': 'Spice Route Central',
        'code': 'CENTRAL',
        'address': '14 Market Street, Pune',
        'phone': '+91 20 4000 1234',
        'timezone': 'Asia/Kolkata',
      },
      {
        'id': 2,
        'name': 'Harbor Kitchen',
        'code': 'HARBOR',
        'address': '8 Marina Drive, Mumbai',
        'phone': '+91 22 4000 5678',
        'timezone': 'Asia/Kolkata',
      },
    ];

    Future<void> pumpBranches(Size size) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: ResponsiveTestAssetBundle(),
          child: MaterialApp(
            home: BranchSelectionScreen(
              restaurantsLoader: () async => branches,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      final error = tester.takeException();
      expect(error, isNull, reason: 'Viewport width: ${size.width}; $error');
    }

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    addTearDown(() => DatabaseHelper.currentRestaurantId = null);
    DatabaseHelper.currentRestaurantId = 1;

    await pumpBranches(const Size(1366, 768));
    expect(find.text('Find the floor\nyou need to run.'), findsOneWidget);
    expect(find.text('Spice Route Central'), findsOneWidget);
    expect(find.text('Harbor Kitchen'), findsOneWidget);
    expect(find.text('Selected'), findsOneWidget);
    expect(find.text('Select branch'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    await pumpBranches(const Size(1024, 768));
    expect(find.text('DineMaster'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    await pumpBranches(const Size(390, 844));
    await tester.enterText(find.byType(TextField), 'harbor');
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Spice Route Central'), findsNothing);
    expect(find.text('Harbor Kitchen'), findsOneWidget);

    for (final width in [320.0, 375, 430, 600, 768, 900, 1280, 1440, 1920]) {
      await pumpBranches(Size(width.toDouble(), 900));
      expect(tester.takeException(), isNull, reason: 'Viewport width: $width');
    }
  });
}
