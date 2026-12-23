import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../core/api/api_mode.dart';
import '../core/database/database_helper.dart';
import '../services/backend_api_client.dart';

class StaffAttendanceScreen extends StatefulWidget {
  const StaffAttendanceScreen({super.key});

  @override
  State<StaffAttendanceScreen> createState() => _StaffAttendanceScreenState();
}

class _StaffAttendanceScreenState extends State<StaffAttendanceScreen> {
  final _api = const BackendApiClient();
  bool _loading = true;
  bool _busy = false;
  bool _backend = true;
  int? _branchId;
  Set<String> _permissions = {};
  Map<String, dynamic> _self = {};
  List<Map<String, dynamic>> _shifts = [];
  List<Map<String, dynamic>> _attendance = [];
  List<Map<String, dynamic>> _staff = [];

  bool get _canManage => _permissions.contains('shift:manage');
  bool get _canReport => _permissions.contains('attendance:view');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      _backend = await ApiMode.useBackendApi();
      _branchId = DatabaseHelper.currentRestaurantId;
      if (!_backend || _branchId == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      final results = await Future.wait([
        _api.getJson('/api/v1/auth/me/permissions'),
        _api.getJson('/api/v1/branches/$_branchId/attendance/me'),
      ]);
      final access = results[0] is Map ? results[0] as Map : const {};
      _permissions = (access['permissions'] as List? ?? const []).map((e) => e.toString()).toSet();
      final self = results[1] is Map ? Map<String, dynamic>.from(results[1] as Map) : <String, dynamic>{};
      _self = self;
      final shifts = (self['shifts'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      _shifts = shifts;
      if (_canManage) await _loadShifts();
      if (_canReport) await _loadAttendance();
      if (_canManage) await _loadStaff();
    } catch (error) {
      if (mounted) _toast('Could not load staff attendance: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadShifts() async {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1));
    final to = from.add(const Duration(days: 9));
    final rows = await _api.getJson('/api/v1/branches/$_branchId/shifts?from=${Uri.encodeQueryComponent(from.toUtc().toIso8601String())}&to=${Uri.encodeQueryComponent(to.toUtc().toIso8601String())}');
    _shifts = rows is List ? rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : [];
  }

  Future<void> _loadAttendance() async {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day)
        .subtract(const Duration(days: 6))
        .toUtc();
    final to = now.toUtc().add(const Duration(minutes: 1));
    final rows = await _api.getJson('/api/v1/branches/$_branchId/attendance?from=${Uri.encodeQueryComponent(from.toIso8601String())}&to=${Uri.encodeQueryComponent(to.toIso8601String())}');
    _attendance = rows is List ? rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : [];
  }

  Future<void> _loadStaff() async {
    final result = await _api.getJson('/api/v1/admin/staff?branchId=$_branchId&size=100&status=ACTIVE');
    final rows = result is Map ? result['content'] as List? ?? const [] : const [];
    _staff = rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _checkIn() async {
    final choices = (_self['shifts'] as List? ?? const []).whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e)).toList();
    int? shiftId;
    if (choices.isNotEmpty) {
      shiftId = await showDialog<int?>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: const Text('Choose today’s shift'),
          children: [
            ...choices.map((s) => SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, (s['shiftId'] as num).toInt()),
              child: Text('${_time(s['startsAt'])} – ${_time(s['endsAt'])}'),
            )),
            SimpleDialogOption(onPressed: () => Navigator.pop(dialogContext, -1), child: const Text('Check in without a scheduled shift')),
          ],
        ),
      );
      if (shiftId == null) return;
      if (shiftId == -1) shiftId = null;
    }
    await _perform(() async {
      await _api.postJson('/api/v1/branches/$_branchId/attendance/check-in',
          shiftId == null ? <String, dynamic>{} : {'shiftId': shiftId});
      await _load();
    });
  }

  Future<void> _checkOut() => _perform(() async {
        await _api.postJson('/api/v1/branches/$_branchId/attendance/check-out', {});
        await _load();
      });

  Future<void> _scheduleShift() async {
    if (_staff.isEmpty) {
      await _loadStaff();
      if (_staff.isEmpty) { _toast('No active staff are assigned to this branch.'); return; }
    }
    int? staffId;
    DateTime start = DateTime.now().add(const Duration(days: 1));
    start = DateTime(start.year, start.month, start.day, 9);
    DateTime end = start.add(const Duration(hours: 8));
    String? error;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
        title: const Text('Schedule staff shift'),
        content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<int>(
            value: staffId,
            decoration: const InputDecoration(labelText: 'Staff member'),
            items: _staff.map((s) {
              final id = (s['id'] as num).toInt();
              final name = s['name']?.toString() ?? s['username']?.toString() ?? 'Staff $id';
              return DropdownMenuItem(value: id, child: Text(name));
            }).toList(),
            onChanged: (value) => setDialogState(() => staffId = value),
          ),
          const SizedBox(height: 8),
          ListTile(title: const Text('Starts'), subtitle: Text(_dateTime(start)), trailing: const Icon(Icons.schedule),
            onTap: () async { final d = await showDatePicker(context: context, initialDate: start, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 365))); if (d == null || !context.mounted) return; final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start)); if (t != null) setDialogState(() => start = DateTime(d.year,d.month,d.day,t.hour,t.minute)); }),
          ListTile(title: const Text('Ends'), subtitle: Text(_dateTime(end)), trailing: const Icon(Icons.schedule),
            onTap: () async { final d = await showDatePicker(context: context, initialDate: end, firstDate: start, lastDate: DateTime.now().add(const Duration(days: 366))); if (d == null || !context.mounted) return; final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(end)); if (t != null) setDialogState(() => end = DateTime(d.year,d.month,d.day,t.hour,t.minute)); }),
          if (error != null) Align(alignment: Alignment.centerLeft, child: Text(error!, style: const TextStyle(color: Colors.red))),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (staffId == null || !end.isAfter(start)) { setDialogState(() => error = 'Choose staff and a valid start/end time.'); return; }
            Navigator.pop(dialogContext, {'staffId': staffId, 'startsAt': start.toUtc().toIso8601String(), 'endsAt': end.toUtc().toIso8601String()});
          }, child: const Text('Save shift')),
        ],
      )),
    );
    if (result == null) return;
    await _perform(() async {
      await _api.postJson('/api/v1/branches/$_branchId/shifts', result);
      await _load();
    });
  }

  Future<void> _cancelShift(int id) => _perform(() async {
        await _api.delete('/api/v1/shifts/$id');
        await _load();
      });

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try { await action(); }
    catch (error) { if (mounted) _toast(error.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  String _time(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    return parsed == null ? '—' : DateFormat('EEE, d MMM · h:mm a').format(parsed.toLocal());
  }

  String _dateTime(DateTime value) => DateFormat('EEE, d MMM · h:mm a').format(value);
  void _toast(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final branchId = _branchId;
    final current = (_self['openAttendance'] as Map?)?.isNotEmpty == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Staff attendance & shifts'), actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : !_backend || branchId == null
              ? const Center(child: Text('Select a branch and connect to the online backend to use staff attendance.'))
              : RefreshIndicator(onRefresh: _load, child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('My shift', style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 8),
                      if (current) Text('Checked in at ${_time(_self['openAttendance'] is Map ? (_self['openAttendance'] as Map)['checkedInAt'] : null)}'),
                      if (!current && (_self['shifts'] as List? ?? const []).isNotEmpty) ...[
                        const Text('Your upcoming shift'),
                        ...(_self['shifts'] as List).whereType<Map>().map((s) => ListTile(dense: true, contentPadding: EdgeInsets.zero,
                          title: Text('${_time(s['startsAt'])} – ${_time(s['endsAt'])}'))),
                      ],
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _busy ? null : (current ? _checkOut : _checkIn),
                        icon: Icon(current ? Icons.logout : Icons.login),
                        label: Text(current ? 'Check out' : 'Check in'),
                      ),
                    ]))),
                    if (_canManage) ...[
                      const SizedBox(height: 14),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        Text('Shift schedule', style: Theme.of(context).textTheme.titleLarge),
                        FilledButton.icon(onPressed: _busy ? null : _scheduleShift, icon: const Icon(Icons.add), label: const Text('Add shift')),
                      ]),
                      const SizedBox(height: 6),
                      if (_shifts.isEmpty) const ListTile(title: Text('No shifts scheduled for the current date range.')),
                      ..._shifts.map((s) => Card(child: ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.schedule)),
                        title: Text(s['staffName']?.toString() ?? 'Staff'),
                        subtitle: Text('${_time(s['startsAt'])} – ${_time(s['endsAt'])} · ${s['status']}'),
                        trailing: s['status'] == 'SCHEDULED' ? IconButton(tooltip: 'Cancel shift', onPressed: _busy ? null : () => _cancelShift((s['id'] as num).toInt()), icon: const Icon(Icons.delete_outline)) : null,
                      ))),
                    ],
                    if (_canReport) ...[
                      const SizedBox(height: 20),
                      Text('Attendance · last 7 days', style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 6),
                      if (_attendance.isEmpty) const ListTile(title: Text('No attendance records in this period.')),
                      ..._attendance.map((a) => Card(child: ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.badge_outlined)),
                        title: Text(a['staffName']?.toString() ?? 'Staff'),
                        subtitle: Text('In ${_time(a['checkedInAt'])} · Out ${_time(a['checkedOutAt'])}'),
                        trailing: Text('${(a['overtimeMinutes'] as num?)?.toInt() ?? 0}m\nOT', textAlign: TextAlign.center),
                      ))),
                    ],
                  ],
                )),
    );
  }
}
