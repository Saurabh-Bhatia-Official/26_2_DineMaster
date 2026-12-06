import 'dart:async';

import 'package:flutter/material.dart';

/// Shows app-wide feedback at the top of the current screen.
class AppFeedback {
  AppFeedback._();

  static OverlayEntry? _entry;
  static Timer? _dismissTimer;

  static void showSnackBar(BuildContext context, SnackBar message) {
    final overlay = Overlay.of(context, rootOverlay: true);
    _dismissTimer?.cancel();
    if (_entry?.mounted == true) _entry!.remove();

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) {
        final color = message.backgroundColor ?? const Color(0xFF25272B);
        return Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Material(
                    color: color,
                    elevation: 10,
                    shadowColor: Colors.black26,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Expanded(
                            child: DefaultTextStyle(
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                height: 1.35,
                              ),
                              child: IconTheme(
                                data: const IconThemeData(color: Colors.white),
                                child: message.content,
                              ),
                            ),
                          ),
                          if (message.action != null)
                            TextButton(
                              onPressed: message.action!.onPressed,
                              child: Text(
                                message.action!.label,
                                style: TextStyle(
                                  color: message.action!.textColor ?? Colors.white,
                                ),
                              ),
                            ),
                          IconButton(
                            tooltip: 'Dismiss',
                            onPressed: () => _dismiss(entry),
                            icon: const Icon(Icons.close, size: 18),
                            color: Colors.white70,
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    _entry = entry;
    overlay.insert(entry);
    _dismissTimer = Timer(message.duration, () => _dismiss(entry));
  }

  static void _dismiss(OverlayEntry entry) {
    if (identical(_entry, entry)) {
      _entry = null;
      _dismissTimer?.cancel();
      _dismissTimer = null;
    }
    if (entry.mounted) entry.remove();
  }
}
