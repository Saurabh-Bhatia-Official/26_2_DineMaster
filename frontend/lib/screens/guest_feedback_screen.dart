import 'dart:math';
import 'package:flutter/material.dart';
import '../services/backend_api_client.dart';

class GuestFeedbackScreen extends StatefulWidget {
  final String token;
  const GuestFeedbackScreen({super.key, required this.token});

  @override
  State<GuestFeedbackScreen> createState() => _GuestFeedbackScreenState();
}

class _GuestFeedbackScreenState extends State<GuestFeedbackScreen> {
  final _api = const BackendApiClient();
  final _comment = TextEditingController();
  bool _loading = true;
  bool _sending = false;
  String? _error;
  String _branch = '';
  String _invoice = '';
  bool _submitted = false;
  int _rating = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.token.isEmpty) {
      setState(() { _loading = false; _error = 'This feedback link is incomplete.'; });
      return;
    }
    try {
      final result = await _api.getJson(
        '/guest/feedback?t=${Uri.encodeQueryComponent(widget.token)}',
      );
      if (result is! Map) throw const FormatException('Invalid feedback response');
      if (!mounted) return;
      setState(() {
        _branch = result['branchName']?.toString() ?? 'Restaurant';
        _invoice = result['invoiceNumber']?.toString() ?? '';
        _submitted = result['submitted'] == true;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() { _loading = false; _error = 'This feedback link is invalid or has expired.'; });
      debugPrint('Could not load invoice feedback: $error');
    }
  }

  Future<void> _submit() async {
    if (_rating == 0 || _sending) return;
    setState(() => _sending = true);
    try {
      await _api.postJson('/guest/feedback', {
        'token': widget.token,
        'rating': _rating,
        'comment': _comment.text.trim(),
      }, headers: {'Idempotency-Key': _uuidV4()});
      if (mounted) setState(() { _submitted = true; _sending = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not send feedback: $error')),
      );
    }
  }

  String _uuidV4() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F7),
      appBar: AppBar(title: const Text('Your feedback'), centerTitle: true),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? _message(Icons.link_off_outlined, _error!)
                  : Card(
                      margin: const EdgeInsets.all(20),
                      color: Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: _submitted
                            ? _message(Icons.check_circle_outline, 'Thank you for sharing your feedback!')
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(_branch, textAlign: TextAlign.center,
                                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                                  if (_invoice.isNotEmpty) ...[
                                    const SizedBox(height: 5),
                                    Text('Bill $_invoice', textAlign: TextAlign.center,
                                        style: TextStyle(color: Colors.grey.shade600)),
                                  ],
                                  const SizedBox(height: 28),
                                  const Text('How was your visit?', textAlign: TextAlign.center,
                                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 12),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: List.generate(5, (index) => IconButton(
                                      onPressed: () => setState(() => _rating = index + 1),
                                      iconSize: 38,
                                      color: index < _rating ? const Color(0xFFF47A32) : Colors.grey.shade300,
                                      icon: Icon(index < _rating ? Icons.star : Icons.star_border),
                                    )),
                                  ),
                                  const SizedBox(height: 16),
                                  TextField(
                                    controller: _comment,
                                    maxLength: 1000,
                                    maxLines: 4,
                                    decoration: const InputDecoration(
                                      labelText: 'Tell us more (optional)',
                                      border: OutlineInputBorder(),
                                      alignLabelWithHint: true,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton(
                                    onPressed: _rating == 0 || _sending ? null : _submit,
                                    child: _sending
                                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                        : const Text('Send feedback'),
                                  ),
                                ],
                              ),
                      ),
                    ),
        ),
      ),
    );
  }

  Widget _message(IconData icon, String text) => Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48, color: const Color(0xFFF47A32)),
          const SizedBox(height: 14),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17)),
        ]),
      );
}
