import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';

import '../core/api/api_mode.dart';
import '../core/database/database_helper.dart';
import '../services/backend_api_client.dart';
import '../services/auth_token_storage.dart';
import '../services/sync_service.dart';

class RestaurantRepository {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;
  final BackendApiClient _apiClient;

  RestaurantRepository({BackendApiClient apiClient = const BackendApiClient()})
    : _apiClient = apiClient;

  // ---------------------------------------------------------------------------
  // READ
  // ---------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> getRestaurants() async {
    if (await _useBackendApi()) {
      final response = await _apiClient.getJson('/api/v1/branches');

      if (response is! List) {
        throw const FormatException(
          'Expected a restaurant list from the backend',
        );
      }

      return response
          .map((item) => Map<String, dynamic>.from(item as Map))
          .where((restaurant) => restaurant['active'] != false)
          .toList();
    }

    // Offline: read from local SQLite
    final db = await _dbHelper.database;

    return db.query('restaurants', orderBy: 'id ASC');
  }

  /// Branch selection uses cloud identity after online sign-in, while business
  /// data remains local on the Edge host. If the cloud is unavailable, use the
  /// already bootstrapped SQLite branch list.
  Future<List<Map<String, dynamic>>> getRestaurantsForEdgeSetup() async {
    final token = await AuthTokenStorage.readAccessToken();
    if (token != null && token.isNotEmpty) {
      try {
        final response = await _apiClient.getJson('/api/v1/branches');
        if (response is! List) {
          throw const FormatException('Expected a branch list from the backend');
        }
        return response
            .map((item) => Map<String, dynamic>.from(item as Map))
            .where((branch) => branch['active'] != false)
            .toList();
      } on BackendApiException catch (error) {
        // Do not let invalid credentials or denied access fall back to local
        // data. A remembered session may use SQLite only for transport/server
        // outages while its secure cloud session is still present.
        if ((error.statusCode < 500 || error.statusCode >= 600) ||
            await AuthTokenStorage.readAccessToken() == null) {
          rethrow;
        }
      } catch (_) {
        // Transport failures (for example, the internet being unavailable)
        // fall through to the already provisioned local Edge workspace.
        if (await AuthTokenStorage.readAccessToken() == null) rethrow;
      }
    }
    final db = await _dbHelper.database;
    return db.query('restaurants', orderBy: 'id ASC');
  }

  // ---------------------------------------------------------------------------
  // CREATE
  // ---------------------------------------------------------------------------

  /// Creates a new restaurant. Returns the new record's id.
  Future<int> createRestaurant({
    required String code,
    required String name,
    String timezone = 'Asia/Kolkata',
    String? address,
    String? phone,
  }) async {
    if (await _useBackendApi()) {
      final response = await _apiClient.postJson('/api/v1/branches', {
        'code': code,
        'name': name,
        'timezone': timezone,
        if (address != null && address.isNotEmpty) 'address': address,
        if (phone != null && phone.isNotEmpty) 'phone': phone,
      });

      final id = (response['id'] as num).toInt();

      SyncService.instance.broadcastEvent('database_update', {
        'action': 'add_restaurant',
        'restaurantId': id,
      });

      return id;
    }

    // Offline: insert into local SQLite
    final db = await _dbHelper.database;

    final id = await db.insert('restaurants', {
      'name': name,
      if (address != null) 'address': address,
      if (phone != null) 'phone': phone,
      'created_at': DateTime.now().toIso8601String(),
    });

    SyncService.instance.broadcastEvent('database_update', {
      'action': 'add_restaurant',
      'restaurantId': id,
    });

    return id;
  }

  // ---------------------------------------------------------------------------
  // UPDATE
  // ---------------------------------------------------------------------------

  /// Updates branch details for an existing restaurant by [id].
  Future<void> updateRestaurant({
    required int id,
    required String code,
    required String name,
    String timezone = 'Asia/Kolkata',
    String? address,
    String? phone,
  }) async {
    if (await _useBackendApi()) {
      await _apiClient.putJson('/api/v1/branches/$id', {
        'code': code,
        'name': name,
        'timezone': timezone,
        'address': address,
        'phone': phone,
      });

      SyncService.instance.broadcastEvent('database_update', {
        'action': 'update_restaurant',
        'restaurantId': id,
      });

      return;
    }

    // Offline: update local SQLite
    final db = await _dbHelper.database;

    await db.update(
      'restaurants',
      {
        'name': name,
        if (address != null) 'address': address,
        if (phone != null) 'phone': phone,
      },
      where: 'id = ?',
      whereArgs: [id],
    );

    SyncService.instance.broadcastEvent('database_update', {
      'action': 'update_restaurant',
      'restaurantId': id,
    });
  }

  // ---------------------------------------------------------------------------
  // DELETE
  // ---------------------------------------------------------------------------

  /// Deletes a restaurant by [id]. Returns number of rows affected (SQLite)
  /// or 1 on success (API).
  Future<int> deleteRestaurant(int id) async {
    if (await _useBackendApi()) {
      // The backend suspends branches rather than deleting their history.
      await _apiClient.postJson('/api/v1/branches/$id/suspend', {});

      SyncService.instance.broadcastEvent('database_update', {
        'action': 'delete_restaurant',
        'restaurantId': id,
      });

      return 1;
    }

    // Offline: delete from local SQLite
    final db = await _dbHelper.database;

    final count = await db.delete(
      'restaurants',
      where: 'id = ?',
      whereArgs: [id],
    );

    SyncService.instance.broadcastEvent('database_update', {
      'action': 'delete_restaurant',
      'restaurantId': id,
    });

    return count;
  }

  // ---------------------------------------------------------------------------
  // CHILD RECORD COUNT (for delete cascade warning)
  // ---------------------------------------------------------------------------

  /// Returns counts of linked child records for a restaurant.
  /// Only meaningful on the offline (SQLite) path.
  Future<Map<String, int>> getLinkedRecordCounts(int restaurantId) async {
    if (await _useBackendApi()) {
      // Backend enforces cascades; return empty map to skip client-side warning.
      return {};
    }

    final db = await _dbHelper.database;

    Future<int> count(String table) async {
      final result = await db.rawQuery(
        'SELECT COUNT(*) as c FROM $table WHERE restaurant_id = ?',
        [restaurantId],
      );

      return (result.first['c'] as int?) ?? 0;
    }

    return {
      'tables': await count('tables'),
      'products': await count('products'),
      'orders': await count('orders'),
    };
  }

  // ---------------------------------------------------------------------------
  // MODE HELPER
  // ---------------------------------------------------------------------------

  Future<bool> _useBackendApi() async {
    final prefs = await SharedPreferences.getInstance();

    return kIsWeb ||
        (prefs.getBool('use_backend_api') ?? ApiMode.defaultUseBackendApi);
  }
}
