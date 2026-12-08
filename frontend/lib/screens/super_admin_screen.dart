import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../services/backend_api_client.dart';
import '../repositories/user_repository.dart';

class SuperAdminScreen extends StatefulWidget {
  const SuperAdminScreen({super.key});

  @override
  State<SuperAdminScreen> createState() => _SuperAdminScreenState();
}

class _SuperAdminScreenState extends State<SuperAdminScreen> {
  final _api = const BackendApiClient();
  List<Map<String, dynamic>> _tenants = [];
  List<Map<String, dynamic>> _roles = [];
  List<Map<String, dynamic>> _devices = [];
  List<Map<String, dynamic>> _auditLogs = [];
  List<String> _permissionCodes = [];
  Map<String, dynamic> _profile = {};
  List<String> _myPermissions = [];
  int _selectedSection = 0;
  bool _loading = true;
  bool _rolesLoading = false;
  bool _accountLoading = false;
  bool _auditLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadTenants();
  }

  Future<void> _loadTenants() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await _api.getJson('/api/v1/super-admin/tenants');
      if (response is! List) {
        throw const FormatException('Unexpected tenant response');
      }
      if (!mounted) return;
      setState(() {
        _tenants = response
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load tenants: $error';
        _loading = false;
      });
    }
  }

  Future<void> _loadRoles() async {
    setState(() => _rolesLoading = true);
    try {
      final responses = await Future.wait([
        _api.getJson('/api/v1/roles'),
        _api.getJson('/api/v1/roles/permissions'),
      ]);
      if (responses[0] is! List || responses[1] is! List) {
        throw const FormatException('Unexpected role response');
      }
      if (!mounted) return;
      setState(() {
        _roles = (responses[0] as List)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        _permissionCodes = (responses[1] as List)
            .map((item) => item.toString())
            .toList();
        _rolesLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _rolesLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load roles and permissions: $error')),
      );
    }
  }

  Future<void> _loadAccount() async {
    setState(() => _accountLoading = true);
    try {
      final responses = await Future.wait([
        _api.getJson('/api/v1/auth/me'),
        _api.getJson('/api/v1/auth/me/permissions'),
        _api.getJson('/api/v1/auth/devices'),
      ]);
      if (responses[0] is! Map || responses[1] is! Map || responses[2] is! List) {
        throw const FormatException('Unexpected account response');
      }
      if (!mounted) return;
      setState(() {
        _profile = Map<String, dynamic>.from(responses[0] as Map);
        final permissionResult = Map<String, dynamic>.from(responses[1] as Map);
        _myPermissions = (permissionResult['permissions'] as List? ?? const [])
            .map((item) => item.toString())
            .toList();
        _devices = (responses[2] as List)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        _accountLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _accountLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load account details: $error')),
      );
    }
  }

  Future<void> _loadAuditLogs() async {
    setState(() => _auditLoading = true);
    try {
      final response = await _api.getJson('/api/v1/super-admin/audit-logs?page=0&size=50');
      if (response is! Map || response['items'] is! List) {
        throw const FormatException('Unexpected audit log response');
      }
      if (!mounted) return;
      setState(() {
        _auditLogs = (response['items'] as List)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        _auditLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _auditLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load audit log: $error')),
      );
    }
  }

  Future<void> _showTenantDetails(Map<String, dynamic> tenant) async {
    try {
      final response = await _api.getJson('/api/v1/super-admin/tenants/${tenant['id']}');
      if (response is! Map || response['tenant'] is! Map) {
        throw const FormatException('Unexpected tenant detail response');
      }
      if (!mounted) return;
      final details = Map<String, dynamic>.from(response);
      final tenantData = Map<String, dynamic>.from(response['tenant'] as Map);
      final edit = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text((tenantData['name'] ?? 'Tenant').toString()),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Code: ${tenantData['code'] ?? '-'}'),
              Text('Status: ${tenantData['active'] == true ? 'Active' : 'Suspended'}'),
              Text('Branches: ${details['branchCount'] ?? 0}'),
              Text('Users: ${details['userCount'] ?? 0} (${details['activeUserCount'] ?? 0} active)'),
              Text('Created: ${tenantData['createdAt'] ?? '-'}'),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Close')),
            FilledButton.tonal(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Edit name'),
            ),
          ],
        ),
      );
      if (edit == true && mounted) await _editTenantName(tenantData);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load tenant details: $error')),
        );
      }
    }
  }

  Future<void> _editTenantName(Map<String, dynamic> tenant) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _EditTenantDialog(initialName: (tenant['name'] ?? '').toString()),
    );
    if (name == null) return;
    try {
      await _api.putJson('/api/v1/super-admin/tenants/${tenant['id']}', {'name': name});
      await _loadTenants();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tenant updated.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not update tenant: $error')));
      }
    }
  }

  Future<void> _editRole(Map<String, dynamic> role) async {
    try {
      final code = role['code'].toString();
      final detail = await _api.getJson('/api/v1/roles/$code');
      final permissionSet =
          ((detail is Map ? detail['permissions'] : null) as List? ?? const [])
              .map((item) => item.toString())
              .toSet();
      final selected = await showDialog<Set<String>>(
        context: context,
        builder: (_) => _RolePermissionsDialog(
          roleName: (role['name'] ?? code).toString(),
          allPermissions: _permissionCodes,
          selectedPermissions: permissionSet,
        ),
      );
      if (selected == null) return;
      await _api.putJson('/api/v1/roles/$code/permissions', {
        'permissions': selected.toList(),
      });
      await _loadRoles();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${role['name'] ?? code} permissions updated.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update role: $error')),
        );
      }
    }
  }

  Future<void> _revokeDevice(Map<String, dynamic> device) async {
    final id = device['deviceId']?.toString();
    if (id == null) return;
    try {
      await _api.postJson('/api/v1/auth/devices/$id/revoke', const {});
      await _loadAccount();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not revoke device: $error')),
        );
      }
    }
  }

  Future<List<String>?> _credentialsDialog({
    required String title,
    required String firstLabel,
    required String secondLabel,
    required int secondLength,
    bool digitsOnly = false,
  }) => showDialog<List<String>>(
    context: context,
    builder: (_) => _AccountCredentialsDialog(
      title: title,
      firstLabel: firstLabel,
      secondLabel: secondLabel,
      secondLength: secondLength,
      digitsOnly: digitsOnly,
    ),
  );

  Future<void> _changePassword() async {
    final values = await _credentialsDialog(
      title: 'Change password',
      firstLabel: 'Current password',
      secondLabel: 'New password (10+ characters)',
      secondLength: 10,
    );
    if (values == null) return;
    try {
      await UserRepository().changePassword(values[0], values[1]);
      await UserRepository().logout();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password changed. Sign in with the new password.')),
      );
      context.go('/');
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not change password: $error')),
        );
      }
    }
  }

  Future<void> _setPin() async {
    final values = await _credentialsDialog(
      title: 'Set security PIN',
      firstLabel: 'Current password',
      secondLabel: 'New 6-digit PIN',
      secondLength: 6,
      digitsOnly: true,
    );
    if (values == null) return;
    try {
      await _api.postJson('/api/v1/auth/pin', {
        'currentPassword': values[0],
        'pin': values[1],
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Security PIN saved.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save PIN: $error')),
        );
      }
    }
  }

  Future<void> _logoutAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out everywhere?'),
        content: const Text('This will end all active sessions for this Super Admin account.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Sign out all')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _api.postJson('/api/v1/auth/logout-all', const {});
    } catch (_) {
      // Clear local credentials even if the server has already expired the session.
    }
    await UserRepository().logout();
    if (mounted) context.go('/');
  }

  Future<void> _setTenantActive(Map<String, dynamic> tenant, bool active) async {
    final id = tenant['id'];
    try {
      await _api.patchJson(
        '/api/v1/super-admin/tenants/$id/${active ? 'activate' : 'suspend'}',
        const {},
      );
      await _loadTenants();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update tenant: $error')),
        );
      }
    }
  }

  Future<void> _createTenant() async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _CreateTenantDialog(),
    );
    if (values == null) return;

    try {
      final result = await _api.postJson('/api/v1/super-admin/tenants', values);
      final tenant = Map<String, dynamic>.from(result['tenant'] as Map);
      await _loadTenants();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Tenant created. Tenant code: ${tenant['code']}')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not create tenant: $error')),
        );
      }
    }
  }

  Future<void> _logout() async {
    await UserRepository().logout();
    if (mounted) context.go('/');
  }

  void _selectSection(int section) {
    setState(() => _selectedSection = section);
    if (section == 1 && _roles.isEmpty) _loadRoles();
    if (section == 2 && _profile.isEmpty) _loadAccount();
    if (section == 3 && _auditLogs.isEmpty) _loadAuditLogs();
  }

  String get _sectionTitle => switch (_selectedSection) {
    0 => 'Tenants',
    1 => 'Roles & permissions',
    2 => 'Account security',
    _ => 'Audit log',
  };

  String get _sectionDescription => switch (_selectedSection) {
    0 => 'Manage restaurants and their platform access.',
    1 => 'Review platform roles and permission assignments.',
    2 => 'Manage your Super Admin account and active sessions.',
    _ => 'Review recent security and platform events.',
  };

  IconData _sectionIcon(int section) => switch (section) {
    0 => Icons.apartment_outlined,
    1 => Icons.admin_panel_settings_outlined,
    2 => Icons.security_outlined,
    _ => Icons.history,
  };

  Widget _buildSectionNavigation({required bool desktop}) {
    const labels = ['Tenants', 'Roles', 'Account', 'Audit'];
    if (!desktop) {
      return NavigationBar(
        selectedIndex: _selectedSection,
        onDestinationSelected: _selectSection,
        destinations: [
          for (var index = 0; index < labels.length; index++)
            NavigationDestination(
              icon: Icon(_sectionIcon(index)),
              label: labels[index],
            ),
        ],
      );
    }

    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 252,
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 26, 20, 24),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(Icons.storefront_outlined, color: colors.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('DineMaster', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      Text('PLATFORM ADMIN', style: Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing: 1.1, color: colors.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 16, 10),
            child: Text('WORKSPACE', style: Theme.of(context).textTheme.labelSmall?.copyWith(letterSpacing: 1.2, color: colors.onSurfaceVariant)),
          ),
          for (var index = 0; index < labels.length; index++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              child: ListTile(
                selected: _selectedSection == index,
                selectedTileColor: colors.secondaryContainer,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                leading: Icon(_sectionIcon(index)),
                title: Text(labels[index]),
                onTap: () => _selectSection(index),
              ),
            ),
          const Spacer(),
          const Divider(height: 1),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person_outline)),
            title: Text((_profile['username'] ?? 'Super Admin').toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: const Text('Platform administrator'),
            trailing: IconButton(
              onPressed: _logout,
              tooltip: 'Log out',
              icon: const Icon(Icons.logout),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildSectionContent() {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 18),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_sectionTitle, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(_sectionDescription, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (_selectedSection == 0)
                  FilledButton.icon(
                    onPressed: _createTenant,
                    icon: const Icon(Icons.add),
                    label: const Text('Create tenant'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: switch (_selectedSection) {
              0 => _buildTenants(),
              1 => _buildRoles(),
              2 => _buildAccount(),
              _ => _buildAuditLogs(),
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Super Admin'),
        actions: [
          IconButton(
            onPressed: switch (_selectedSection) {
              0 => _loadTenants,
              1 => _loadRoles,
              2 => _loadAccount,
              _ => _loadAuditLogs,
            },
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            onPressed: _logout,
            tooltip: 'Log out',
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final desktop = constraints.maxWidth >= 900;
          if (!desktop) return _buildSectionContent();
          return Row(
            children: [
              _buildSectionNavigation(desktop: true),
              const VerticalDivider(width: 1, thickness: 1),
              Expanded(child: _buildSectionContent()),
            ],
          );
        },
      ),
      bottomNavigationBar: MediaQuery.of(context).size.width < 900
          ? _buildSectionNavigation(desktop: false)
          : null,
    );
  }

  Widget _buildTenants() => _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : _tenants.isEmpty
                  ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text('No tenants found.'),
                      const SizedBox(height: 12),
                      FilledButton.icon(onPressed: _createTenant, icon: const Icon(Icons.add), label: const Text('Create tenant')),
                    ]))
                  : RefreshIndicator(
                      onRefresh: _loadTenants,
                      child: ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: _tenants.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final tenant = _tenants[index];
                          final active = tenant['active'] == true;
                          return Card(
                            child: ListTile(
                              title: Text((tenant['name'] ?? 'Tenant').toString()),
                              subtitle: Text(
                                'Code: ${tenant['code'] ?? '-'} | ${active ? 'Active' : 'Suspended'}',
                              ),
                              trailing: TextButton(
                                onPressed: () => _setTenantActive(tenant, !active),
                                child: Text(active ? 'Suspend' : 'Activate'),
                              ),
                              onTap: () => _showTenantDetails(tenant),
                            ),
                          );
                        },
                      ),
                    );

  Widget _buildRoles() {
    if (_rolesLoading) return const Center(child: CircularProgressIndicator());
    if (_roles.isEmpty) return const Center(child: Text('No roles found.'));
    return RefreshIndicator(
      onRefresh: _loadRoles,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _roles.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final role = _roles[index];
          final count = (role['permissions'] as List? ?? const []).length;
          return Card(
            child: ListTile(
              title: Text((role['name'] ?? role['code']).toString()),
              subtitle: Text('${role['code']} | $count permissions'),
              trailing: IconButton(
                tooltip: 'Edit permissions',
                onPressed: () => _editRole(role),
                icon: const Icon(Icons.edit_outlined),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAccount() {
    if (_accountLoading) return const Center(child: CircularProgressIndicator());
    final name = (_profile['name'] ?? _profile['username'] ?? 'Super Admin').toString();
    final username = (_profile['username'] ?? '-').toString();
    final role = (_profile['role'] ?? 'SUPER_ADMIN').toString();
    return RefreshIndicator(
      onRefresh: _loadAccount,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.admin_panel_settings_outlined)),
              title: Text(name),
              subtitle: Text('$username | $role'),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Permissions (${_myPermissions.length})', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(_myPermissions.isEmpty ? 'No permissions returned.' : _myPermissions.join('  |  ')),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('Password'),
                  subtitle: const Text('Change the password for this account.'),
                  trailing: TextButton(onPressed: _changePassword, child: const Text('Change')),
                ),
                const Divider(height: 1),
                ListTile(
                  title: const Text('Security PIN'),
                  subtitle: const Text('Set or replace the six-digit PIN.'),
                  trailing: TextButton(onPressed: _setPin, child: const Text('Set PIN')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                const ListTile(title: Text('Active devices')),
                if (_devices.isEmpty)
                  const ListTile(subtitle: Text('No active devices are registered for this account.'))
                else
                  ..._devices.map((device) => ListTile(
                    title: Text((device['label'] ?? 'Device').toString()),
                    subtitle: Text('Last seen: ${device['lastSeenAt'] ?? 'Unknown'}'),
                    trailing: IconButton(
                      tooltip: 'Revoke device',
                      onPressed: () => _revokeDevice(device),
                      icon: const Icon(Icons.phonelink_erase_outlined),
                    ),
                  )),
              ],
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _logoutAll,
            icon: const Icon(Icons.logout),
            label: const Text('Sign out all sessions'),
          ),
        ],
      ),
    );
  }

  Widget _buildAuditLogs() {
    if (_auditLoading) return const Center(child: CircularProgressIndicator());
    if (_auditLogs.isEmpty) return const Center(child: Text('No audit events found.'));
    return RefreshIndicator(
      onRefresh: _loadAuditLogs,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _auditLogs.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final entry = _auditLogs[index];
          return Card(
            child: ListTile(
              leading: Icon(
                entry['success'] == true ? Icons.check_circle_outline : Icons.error_outline,
                color: entry['success'] == true ? Colors.green : Colors.red,
              ),
              title: Text('${entry['action'] ?? 'EVENT'} - ${entry['username'] ?? 'unknown'}'),
              subtitle: Text(
                '${entry['createdAt'] ?? '-'}\nTenant: ${entry['tenantId'] == '' ? 'Platform' : entry['tenantId']}  |  ${entry['reason'] ?? ''}',
              ),
              isThreeLine: true,
            ),
          );
        },
      ),
    );
  }
}

class _EditTenantDialog extends StatefulWidget {
  final String initialName;

  const _EditTenantDialog({required this.initialName});

  @override
  State<_EditTenantDialog> createState() => _EditTenantDialogState();
}

class _EditTenantDialogState extends State<_EditTenantDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit tenant name'),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 150,
      decoration: const InputDecoration(labelText: 'Tenant name'),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(
        onPressed: () {
          final value = _name.text.trim();
          if (value.isEmpty) return;
          Navigator.pop(context, value);
        },
        child: const Text('Save'),
      ),
    ],
  );
}

class _CreateTenantDialog extends StatefulWidget {
  const _CreateTenantDialog();

  @override
  State<_CreateTenantDialog> createState() => _CreateTenantDialogState();
}

class _CreateTenantDialogState extends State<_CreateTenantDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _ownerName = TextEditingController();
  final _ownerUsername = TextEditingController();
  final _ownerPassword = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _ownerName.dispose();
    _ownerUsername.dispose();
    _ownerPassword.dispose();
    super.dispose();
  }

  Widget _input(
    TextEditingController controller,
    String label, {
    bool obscure = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      obscureText: obscure,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      validator: (value) {
        final text = value?.trim() ?? '';
        if (text.isEmpty) return 'Required';
        if (obscure && text.length < 10) return 'Use at least 10 characters';
        return null;
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create tenant'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _input(_name, 'Restaurant / tenant name'),
              _input(_ownerName, 'Owner full name'),
              _input(_ownerUsername, 'Owner username'),
              _input(
                _ownerPassword,
                'Temporary password (10+ characters)',
                obscure: true,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop<Map<String, String>>(context, {
              'name': _name.text.trim(),
              'ownerName': _ownerName.text.trim(),
              'ownerUsername': _ownerUsername.text.trim(),
              'ownerPassword': _ownerPassword.text,
            });
          },
          child: const Text('Create'),
        ),
      ],
    );
  }
}

class _RolePermissionsDialog extends StatefulWidget {
  final String roleName;
  final List<String> allPermissions;
  final Set<String> selectedPermissions;

  const _RolePermissionsDialog({
    required this.roleName,
    required this.allPermissions,
    required this.selectedPermissions,
  });

  @override
  State<_RolePermissionsDialog> createState() => _RolePermissionsDialogState();
}

class _RolePermissionsDialogState extends State<_RolePermissionsDialog> {
  late final Set<String> _selected = {...widget.selectedPermissions};

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${widget.roleName} permissions'),
      content: SizedBox(
        width: 520,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 520),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: widget.allPermissions.length,
            itemBuilder: (context, index) {
              final permission = widget.allPermissions[index];
              return CheckboxListTile(
                dense: true,
                value: _selected.contains(permission),
                title: Text(permission),
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (enabled) => setState(() {
                  if (enabled == true) {
                    _selected.add(permission);
                  } else {
                    _selected.remove(permission);
                  }
                }),
              );
            },
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop<Set<String>>(context, _selected),
          child: const Text('Save permissions'),
        ),
      ],
    );
  }
}

class _AccountCredentialsDialog extends StatefulWidget {
  final String title;
  final String firstLabel;
  final String secondLabel;
  final int secondLength;
  final bool digitsOnly;

  const _AccountCredentialsDialog({
    required this.title,
    required this.firstLabel,
    required this.secondLabel,
    required this.secondLength,
    required this.digitsOnly,
  });

  @override
  State<_AccountCredentialsDialog> createState() =>
      _AccountCredentialsDialogState();
}

class _AccountCredentialsDialogState
    extends State<_AccountCredentialsDialog> {
  final _formKey = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _second = TextEditingController();

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _first,
              obscureText: true,
              decoration: InputDecoration(labelText: widget.firstLabel),
              validator: (value) => (value == null || value.isEmpty)
                  ? 'Required'
                  : null,
            ),
            TextFormField(
              controller: _second,
              obscureText: true,
              keyboardType: widget.digitsOnly
                  ? TextInputType.number
                  : TextInputType.visiblePassword,
              decoration: InputDecoration(labelText: widget.secondLabel),
              validator: (value) {
                final input = value ?? '';
                if (widget.digitsOnly &&
                    !RegExp(r'^\d{6}$').hasMatch(input)) {
                  return 'Enter exactly 6 digits';
                }
                if (!widget.digitsOnly &&
                    input.length < widget.secondLength) {
                  return 'Use at least ${widget.secondLength} characters';
                }
                return null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop<List<String>>(context, [_first.text, _second.text]);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
