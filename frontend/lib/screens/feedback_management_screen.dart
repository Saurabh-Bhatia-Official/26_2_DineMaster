import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../core/database/database_helper.dart';
import '../services/backend_api_client.dart';

class FeedbackManagementScreen extends StatefulWidget {
  const FeedbackManagementScreen({super.key});

  @override
  State<FeedbackManagementScreen> createState() => _FeedbackManagementScreenState();
}

class _FeedbackManagementScreenState extends State<FeedbackManagementScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _feedback = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final branchId = DatabaseHelper.currentRestaurantId;
      if (branchId == null) throw StateError('Select a branch first.');
      final result = await const BackendApiClient().getJson('/api/v1/branches/$branchId/feedback');
      _feedback = result is List
          ? result.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
          : [];
    } catch (error) { _error = error.toString(); }
    if (mounted) setState(() => _loading = false);
  }

  String _date(dynamic raw) {
    final date = DateTime.tryParse(raw?.toString() ?? '');
    return date == null ? 'Date unavailable' : DateFormat('d MMM yyyy · h:mm a').format(date.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final average = _feedback.isEmpty ? 0.0 : _feedback
        .map((row) => (row['rating'] as num?)?.toDouble() ?? 0)
        .reduce((a, b) => a + b) / _feedback.length;
    return Scaffold(
      appBar: AppBar(title: const Text('Customer feedback'), actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : RefreshIndicator(onRefresh: _load, child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Card(child: Padding(padding: const EdgeInsets.all(20), child: Row(children: [
                      const Icon(Icons.star_rounded, color: Color(0xFFF47A32), size: 42),
                      const SizedBox(width: 14),
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(average.toStringAsFixed(1), style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
                        Text('${_feedback.length} reviews', style: TextStyle(color: Colors.grey.shade600)),
                      ]),
                    ]))),
                    const SizedBox(height: 12),
                    if (_feedback.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No customer reviews yet.', textAlign: TextAlign.center)),
                    ..._feedback.map((row) {
                      final rating = (row['rating'] as num?)?.toInt() ?? 0;
                      final comment = row['comment']?.toString() ?? '';
                      return Card(child: ListTile(
                        leading: CircleAvatar(child: Text('$rating★')),
                        title: Text(row['invoiceNumber']?.toString() ?? 'Bill review'),
                        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if (comment.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text(comment)),
                          Padding(padding: const EdgeInsets.only(top: 5), child: Text(_date(row['submittedAt']), style: TextStyle(color: Colors.grey.shade600, fontSize: 12))),
                        ]),
                        isThreeLine: comment.isNotEmpty,
                      ));
                    }),
                  ],
                )),
    );
  }
}
