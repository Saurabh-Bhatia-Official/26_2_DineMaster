import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

enum AppSkeletonType { dashboard, list, grid, form }

class AppShimmer extends StatefulWidget {
  final Widget child;

  const AppShimmer({super.key, required this.child});

  @override
  State<AppShimmer> createState() => _AppShimmerState();
}

class _AppShimmerState extends State<AppShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1350),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    child: widget.child,
    builder: (context, child) => ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (bounds) {
        final shift = _controller.value * 3 - 1.5;
        return LinearGradient(
          begin: Alignment(shift - 1, 0),
          end: Alignment(shift + 1, 0),
          colors: const [
            Color(0xFFE9EAEC),
            Color(0xFFF8F8F8),
            Color(0xFFE9EAEC),
          ],
          stops: const [0.2, 0.5, 0.8],
        ).createShader(bounds);
      },
      child: child,
    ),
  );
}

class AppPageSkeleton extends StatelessWidget {
  final AppSkeletonType type;

  const AppPageSkeleton({super.key, this.type = AppSkeletonType.list});

  Widget _block({double? width, required double height, double radius = 10}) =>
      Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(radius),
        ),
      );

  @override
  Widget build(BuildContext context) => AppShimmer(
    child: SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _block(width: 220, height: 25),
            const SizedBox(height: 10),
            _block(width: 150, height: 12, radius: 6),
            const SizedBox(height: 24),
            if (type == AppSkeletonType.dashboard) ...[
              _block(height: 92, radius: 16),
              const SizedBox(height: 18),
              _metricCards(),
              const SizedBox(height: 18),
              _block(height: 220, radius: 16),
            ] else if (type == AppSkeletonType.grid) ...[
              _block(height: 42),
              const SizedBox(height: 18),
              _gridCards(),
            ] else if (type == AppSkeletonType.form) ...[
              for (var i = 0; i < 5; i++) ...[
                _block(height: 58),
                const SizedBox(height: 14),
              ],
            ] else ...[
              _block(height: 44),
              const SizedBox(height: 16),
              for (var i = 0; i < 5; i++) ...[
                Row(
                  children: [
                    _block(width: 42, height: 42, radius: 12),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _block(width: 190, height: 13, radius: 6),
                          const SizedBox(height: 8),
                          _block(width: 125, height: 10, radius: 5),
                        ],
                      ),
                    ),
                    _block(width: 64, height: 24, radius: 8),
                  ],
                ),
                const SizedBox(height: 18),
              ],
            ],
          ],
        ),
      ),
    ),
  );

  Widget _metricCards() => LayoutBuilder(
    builder: (context, constraints) {
      final count = constraints.maxWidth > 900 ? 4 : 2;
      final gap = 12.0;
      final width = (constraints.maxWidth - gap * (count - 1)) / count;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: List.generate(
          4,
          (_) => _block(width: width, height: 108, radius: 14),
        ),
      );
    },
  );

  Widget _gridCards() => LayoutBuilder(
    builder: (context, constraints) {
      final count = constraints.maxWidth > 900 ? 4 : 2;
      final gap = 14.0;
      final width = (constraints.maxWidth - gap * (count - 1)) / count;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: List.generate(
          8,
          (_) => _block(width: width, height: 150, radius: 14),
        ),
      );
    },
  );
}

class AppDotsLoader extends StatefulWidget {
  final double size;
  final Color color;

  const AppDotsLoader({
    super.key,
    this.size = 7,
    this.color = AppColors.orange,
  });

  @override
  State<AppDotsLoader> createState() => _AppDotsLoaderState();
}

class _AppDotsLoaderState extends State<AppDotsLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(3, (index) {
          final phase = (_controller.value * 3 - index).abs();
          final wave = math.max(0.0, 1 - phase).toDouble();
          return Container(
            width: widget.size,
            height: widget.size,
            margin: EdgeInsets.symmetric(horizontal: widget.size * .32),
            decoration: BoxDecoration(
              color: widget.color.withValues(alpha: .35 + wave * .65),
              shape: BoxShape.circle,
            ),
            transform: Matrix4.diagonal3Values(1, 1 + wave * .35, 1),
          );
        }),
      ),
    ),
  );
}

class AppLoadingOverlay extends StatelessWidget {
  final String message;

  const AppLoadingOverlay({super.key, this.message = 'Please wait'});

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: ColoredBox(
      color: Colors.black.withValues(alpha: .24),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(color: Color(0x22000000), blurRadius: 24),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 190,
                child: LinearProgressIndicator(
                  minHeight: 3,
                  borderRadius: BorderRadius.all(Radius.circular(3)),
                ),
              ),
              const SizedBox(height: 15),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppDotsLoader(),
                  const SizedBox(width: 13),
                  Text(
                    message,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class AppOperationProgress extends StatefulWidget {
  final String message;

  const AppOperationProgress({super.key, required this.message});

  @override
  State<AppOperationProgress> createState() => _AppOperationProgressState();
}

class _AppOperationProgressState extends State<AppOperationProgress> {
  Timer? _timer;
  final Stopwatch _stopwatch = Stopwatch();
  int _elapsedSeconds = 0;

  @override
  void initState() {
    super.initState();
    _stopwatch.start();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _elapsedSeconds = _stopwatch.elapsed.inSeconds);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _stopwatch.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.orange.withValues(alpha: .07),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.orange.withValues(alpha: .2)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LinearProgressIndicator(minHeight: 3),
        const SizedBox(height: 8),
        Row(
          children: [
            const AppDotsLoader(size: 5),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                '${widget.message}: ${_elapsedSeconds}s elapsed',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        const Text(
          'Elapsed time only; there is no fixed ETA.',
          style: TextStyle(fontSize: 10, color: AppColors.muted),
        ),
      ],
    ),
  );
}
