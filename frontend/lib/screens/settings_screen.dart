import '../widgets/app_feedback.dart';
import 'package:flutter/material.dart';
import 'package:dine_master/core/theme/app_colors.dart';
import '../core/platform/io.dart';
import 'package:path/path.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/database/database_helper.dart';
import '../core/api/api_mode.dart';
import '../core/api/api_config.dart';
import '../main.dart';
import '../repositories/settings_repository.dart';
import '../services/sync_service.dart';
import 'admin/components/table_configuration_dialog.dart';
import '../widgets/responsive_dialog.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'System Settings',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 24),
          FutureBuilder<SharedPreferences>(
            future: SharedPreferences.getInstance(),
            builder: (context, snapshot) {
              if (snapshot.hasData) {
                final username = snapshot.data!.getString('username') ?? 'User';
                final role = snapshot.data!.getString('role') ?? 'Role';
                return Card(
                  elevation: 0,
                  color: AppColors.primaryLight,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppColors.primary,
                      child: Text(
                        username.isNotEmpty ? username[0].toUpperCase() : 'U',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    title: Text(
                      username,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text('Role: $role'),
                    trailing: IconButton(
                      icon: const Icon(Icons.logout, color: Colors.red),
                      onPressed: () async {
                        final prefs = await SharedPreferences.getInstance();
                        await prefs.clear();
                        context.go('/login');
                      },
                    ),
                  ),
                );
              }
              return const SizedBox.shrink();
            },
          ),
          const SizedBox(height: 16),
          _buildSettingsTile(
            context,
            Icons.restaurant_menu,
            'Menu Management',
            'Edit products, categories, and prices',
            () => context.go('/dashboard/products_manage'),
          ),
          _buildSettingsTile(
            context,
            Icons.people,
            'User Management',
            'Manage employees and permissions',
            () => context.go('/dashboard/user_management'),
          ),
          _buildSettingsTile(
            context,
            Icons.table_restaurant,
            'Table Configuration',
            'Manage table types and sections/rooms',
            () {
              showDialog(
                context: context,
                builder: (context) => const TableConfigurationDialog(),
              );
            },
          ),
          _buildSettingsTile(
            context,
            Icons.print,
            'Printer Settings',
            'Configure thermal printers and KOT routing',
            () => context.go('/dashboard/printer_settings'),
          ),
          _buildSettingsTile(
            context,
            Icons.palette,
            'Theme Settings',
            'Clean Modern Light Theme is active',
            () => _showThemeSelectionDialog(context),
          ),
          _buildSettingsTile(
            context,
            Icons.percent,
            'GST Slabs Scale',
            'Configure the available GST percentage options',
            () => _showGstScaleDialog(context),
          ),
          _buildSettingsTile(
            context,
            Icons.sync,
            'Network & Synchronization',
            'Configure host server IP and multi-device sync',
            () => _showNetworkSettingsDialog(context),
          ),
          _buildSettingsTile(
            context,
            Icons.security,
            'Backup & Restore',
            'Manage database backups',
            () => _showBackupRestoreDialog(context),
          ),
          _buildSettingsTile(
            context,
            Icons.info,
            'About System',
            'Version 1.0.0',
            () => _showAboutDialog(context),
          ),
          _buildSettingsTile(
            context,
            Icons.receipt_long,
            'Order Management',
            'Configure waiter and chef assignments',
            () => _showOrderSettingsDialog(context),
          ),
        ],
      ),
    );
  }

  void _showOrderSettingsDialog(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    bool showWaiter = prefs.getBool('show_waiter_assignment') ?? true;
    bool showChef = prefs.getBool('show_chef_assignment') ?? true;
    final useBackend = await ApiMode.useBackendApi();
    final branchId = DatabaseHelper.currentRestaurantId;
    if (useBackend) {
      try {
        final remote = await SettingsRepository().getSettings(branchId: branchId);
        showWaiter = remote['show_waiter_assignment'] as bool? ?? showWaiter;
        showChef = remote['show_chef_assignment'] as bool? ?? showChef;
      } catch (error) {
        if (context.mounted) {
          AppFeedback.showSnackBar(context, 
            SnackBar(content: Text('Could not load settings: $error')),
          );
        }
        return;
      }
    }

    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Order Management Settings'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  title: const Text('Show Waiter Assignment'),
                  subtitle: const Text(
                    'Display waiter selection during order creation',
                  ),
                  value: showWaiter,
                  onChanged: (val) async {
                    if (useBackend) {
                      try {
                        await SettingsRepository().updateSetting(
                          'show_waiter_assignment',
                          val,
                          branchId: branchId,
                        );
                      } catch (error) {
                        if (context.mounted) {
                          AppFeedback.showSnackBar(context, 
                            SnackBar(content: Text('Could not save setting: $error')),
                          );
                        }
                        return;
                      }
                    }
                    await prefs.setBool('show_waiter_assignment', val);
                    setDialogState(() => showWaiter = val);
                  },
                ),
                SwitchListTile(
                  title: const Text('Show Chef Assignment'),
                  subtitle: const Text(
                    'Display chef selection during order creation',
                  ),
                  value: showChef,
                  onChanged: (val) async {
                    if (useBackend) {
                      try {
                        await SettingsRepository().updateSetting(
                          'show_chef_assignment',
                          val,
                          branchId: branchId,
                        );
                      } catch (error) {
                        if (context.mounted) {
                          AppFeedback.showSnackBar(context, 
                            SnackBar(content: Text('Could not save setting: $error')),
                          );
                        }
                        return;
                      }
                    }
                    await prefs.setBool('show_chef_assignment', val);
                    setDialogState(() => showChef = val);
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSettingsTile(
    BuildContext context,
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      elevation: 0,
      color: isDark ? Colors.grey.shade900 : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
        ),
      ),
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppColors.primary.withAlpha(25),
          child: Icon(icon, color: AppColors.primary),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle),
        trailing: Icon(
          Icons.arrow_forward_ios,
          size: 16,
          color: isDark ? Colors.white60 : Colors.black45,
        ),
        onTap: onTap,
      ),
    );
  }

  void _showThemeSelectionDialog(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme_mode', 'light');
    themeNotifier.value = ThemeMode.light;

    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Theme Settings'),
        content: const Text(
          'Dine Master is configured with the Clean Light Theme for maximum clarity and visibility.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showGstScaleDialog(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    final useBackend = await ApiMode.useBackendApi();
    final branchId = DatabaseHelper.currentRestaurantId;
    dynamic rawScale = prefs.getString('gst_scale') ?? '0.0,5.0,12.0,18.0,28.0';
    if (useBackend) {
      try {
        final remote = await SettingsRepository().getSettings(branchId: branchId);
        rawScale = remote['gst_scale'] ?? rawScale;
      } catch (error) {
        if (context.mounted) {
          AppFeedback.showSnackBar(context, 
            SnackBar(content: Text('Could not load settings: $error')),
          );
        }
        return;
      }
    }
    final List<double> scale = rawScale is List
        ? rawScale
              .whereType<num>()
              .map((value) => value.toDouble())
              .where((value) => value >= 0 && value <= 100)
              .toList()
        : rawScale
              .toString()
              .split(',')
              .map((value) => double.tryParse(value.trim()) ?? -1)
              .where((value) => value >= 0 && value <= 100)
              .toList();
    scale.sort();

    final rateController = TextEditingController();

    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.percent, color: AppColors.primary),
                  SizedBox(width: 8),
                  Text('Edit GST Slabs Scale'),
                ],
              ),
              content: SizedBox(
                width: responsiveDialogContentWidth(context, 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Define the GST rate slabs that can be assigned to food products in Menu Management.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: rateController,
                            decoration: const InputDecoration(
                              labelText: 'New GST Rate (%)',
                              hintText: 'e.g. 18.0',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () {
                            final val = double.tryParse(
                              rateController.text.trim(),
                            );
                            if (val != null && val >= 0.0 && val <= 100.0) {
                              if (!scale.contains(val)) {
                                setStateDialog(() {
                                  scale.add(val);
                                  scale.sort();
                                });
                              }
                              rateController.clear();
                            } else {}
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              vertical: 14,
                              horizontal: 16,
                            ),
                          ),
                          child: const Text('Add'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'Active GST Slabs:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: scale.map((rate) {
                        return InputChip(
                          label: Text('$rate%'),
                          onDeleted: () {
                            setStateDialog(() {
                              scale.remove(rate);
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    if (scale.isEmpty) {
                      return;
                    }

                    if (useBackend) {
                      try {
                        await SettingsRepository().updateSetting(
                          'gst_scale',
                          scale,
                          branchId: branchId,
                        );
                      } catch (error) {
                        if (context.mounted) {
                          AppFeedback.showSnackBar(context, 
                            SnackBar(content: Text('Could not save GST settings: $error')),
                          );
                        }
                        return;
                      }
                    }
                    final serialized = scale.join(',');
                    await prefs.setString('gst_scale', serialized);

                    if (context.mounted) {
                      Navigator.pop(context);
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                  ),
                  child: const Text('Save Slabs'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showAboutDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('About System'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Dine Master ERP & POS'),
            Text('Version: 1.0.0'),
            Text('Developed by: ComplexInnovators'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showBackupRestoreDialog(BuildContext context) async {
    final String homeDir =
        Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        '.';
    final backupDir = Directory(
      join(homeDir, 'Downloads', 'DineMasterBackups'),
    );
    final legacyDir = Directory(join(homeDir, 'Downloads', 'NexodineBackups'));

    List<File> fetchBackups() {
      final List<File> list = [];
      if (backupDir.existsSync()) {
        try {
          list.addAll(
            backupDir.listSync().whereType<File>().where(
              (file) => file.path.endsWith('.db'),
            ),
          );
        } catch (_) {}
      }
      if (legacyDir.existsSync()) {
        try {
          list.addAll(
            legacyDir.listSync().whereType<File>().where(
              (file) => file.path.endsWith('.db'),
            ),
          );
        } catch (_) {}
      }
      list.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      return list;
    }

    List<File> backups = fetchBackups();

    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.backup, color: AppColors.primary),
                  SizedBox(width: 8),
                  Text('Database Backup & Restore'),
                ],
              ),
              content: SizedBox(
                width: responsiveDialogContentWidth(context, 500),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Save a copy of your database to Downloads/DineMasterBackups, or restore from a previous session.',
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: () async {
                        try {
                          await DatabaseHelper.instance.backupDatabase();
                          setStateDialog(() {
                            backups = fetchBackups();
                          });
                          if (context.mounted) {}
                        } catch (e) {
                          if (context.mounted) {}
                        }
                      },
                      icon: const Icon(Icons.cloud_upload),
                      label: const Text('Create New Backup Now'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'Restore Point History:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    backups.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16.0),
                            child: Text(
                              'No previous local backups found.',
                              style: TextStyle(
                                color: Colors.grey,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          )
                        : SizedBox(
                            height: 180,
                            child: ListView.builder(
                              itemCount: backups.length,
                              itemBuilder: (context, index) {
                                final file = backups[index];
                                final name = basename(file.path);
                                final modified = file.lastModifiedSync();
                                final size = file.lengthSync();

                                return Card(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    side: BorderSide(
                                      color: Colors.grey.shade200,
                                    ),
                                  ),
                                  child: ListTile(
                                    title: Text(
                                      name,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${DateFormat('yyyy-MM-dd hh:mm a').format(modified)} | ${(size / 1024).toStringAsFixed(1)} KB',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    trailing: ElevatedButton.icon(
                                      onPressed: () =>
                                          _confirmRestore(context, file.path),
                                      icon: const Icon(Icons.restore, size: 14),
                                      label: const Text(
                                        'Restore',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.orange.shade800,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _confirmRestore(BuildContext context, String path) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Restoration'),
        content: const Text(
          'WARNING: Restoring will overwrite all current tables, orders, KOTs, and settings with the selected backup data. This action cannot be undone. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx); // Close confirm
              Navigator.pop(context); // Close backup dialog
              try {
                await DatabaseHelper.instance.restoreDatabase(path);
                if (context.mounted) {}
              } catch (e) {
                if (context.mounted) {}
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Yes, Overwrite & Restore'),
          ),
        ],
      ),
    );
  }

  void _showNetworkSettingsDialog(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    bool isServer = prefs.getBool('is_server') ?? true;
    final ipController = TextEditingController(
      text: prefs.getString('server_ip') ?? '',
    );
    bool useBackendApi = prefs.getBool('use_backend_api') ?? false;
    final backendApiController = TextEditingController(
      text: prefs.getString('backend_api_url') ?? ApiConfig.defaultBackendUrl,
    );

    String localIp = 'Detecting...';
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
        includeLoopback: false,
      );
      if (interfaces.isNotEmpty && interfaces.first.addresses.isNotEmpty) {
        localIp = interfaces.first.addresses.first.address;
      } else {
        localIp = 'Not found';
      }
    } catch (_) {
      localIp = 'Error';
    }

    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.sync, color: AppColors.primary),
                  SizedBox(width: 8),
                  Text('Network & Sync Settings'),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    title: const Text(
                      'Run as Server / Host',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: const Text(
                      'Only ONE machine (usually cashier PC) should run as Server.',
                    ),
                    value: isServer,
                    activeColor: AppColors.primary,
                    onChanged: (val) {
                      setStateDialog(() {
                        isServer = val;
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  if (isServer) ...[
                    Card(
                      color: AppColors.primaryLight,
                      elevation: 0,
                      child: Padding(
                        padding: const EdgeInsets.all(12.0),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline,
                              color: AppColors.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'This device is the master host. Other devices (waiter/chef) can connect using IP: $localIp',
                                style: const TextStyle(
                                  color: AppColors.primary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ] else ...[
                    TextField(
                      controller: ipController,
                      decoration: const InputDecoration(
                        labelText: 'Host Server IP Address',
                        hintText: 'e.g. 192.168.1.100',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.computer),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: () async {
                        final ip = ipController.text.trim();
                        if (ip.isEmpty) {
                          return;
                        }

                        final client = HttpClient();
                        client.connectionTimeout = const Duration(seconds: 3);
                        try {
                          final request = await client.getUrl(
                            Uri.parse('http://$ip:8082/'),
                          );
                          final response = await request.close();
                          if (response.statusCode == 200) {
                            if (context.mounted) {}
                          } else {
                            if (context.mounted) {}
                          }
                        } catch (e) {
                          if (context.mounted) {}
                        } finally {
                          client.close();
                        }
                      },
                      icon: const Icon(Icons.network_check),
                      label: const Text('Test Connection'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blueGrey,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Use Spring backend API'),
                    subtitle: const Text(
                      'Use REST API product reads; SQLite remains the default when disabled.',
                    ),
                    value: useBackendApi,
                    activeColor: AppColors.primary,
                    onChanged: (value) {
                      setStateDialog(() => useBackendApi = value);
                    },
                  ),
                  if (useBackendApi) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: backendApiController,
                      decoration: InputDecoration(
                        labelText: 'Backend API URL',
                        hintText: ApiConfig.defaultBackendUrl,
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.api),
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    await prefs.setBool('is_server', isServer);
                    if (!isServer) {
                      await prefs.setString(
                        'server_ip',
                        ipController.text.trim(),
                      );
                    }
                    await prefs.setBool('use_backend_api', useBackendApi);
                    var enteredUrl = backendApiController.text.trim();
                    if (ApiConfig.isProduction && ApiConfig.isLocalhost(enteredUrl)) {
                      if (context.mounted) {
                        AppFeedback.showSnackBar(context, 
                          const SnackBar(
                            content: Text(
                              'Localhost URLs are not allowed in production. Using API_BASE_URL from the environment.',
                            ),
                            backgroundColor: Colors.orange,
                          ),
                        );
                      }
                      enteredUrl = ApiConfig.envApiBaseUrl;
                    }
                    await prefs.setString(
                      'backend_api_url',
                      enteredUrl.isEmpty ? ApiConfig.defaultBackendUrl : enteredUrl,
                    );

                    // Reinitialize connection
                    await SyncService.instance.initConnection();

                    if (context.mounted) {
                      Navigator.pop(context);
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                  ),
                  child: const Text('Save & Apply'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
