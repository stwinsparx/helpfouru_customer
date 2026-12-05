import 'package:flutter/material.dart';

/// Pulsing grey block used as a loading placeholder in place of a spinner.
/// With no width/height it fills whatever space its parent gives it.
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({super.key, this.width, this.height, this.radius = 12});

  final double? width;
  final double? height;
  final double radius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.45, end: 1).animate(_controller),
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: const Color(0xFFE3E9EF),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

/// Grid of placeholder category tiles, same geometry as the real grid so the
/// layout doesn't jump when the data arrives.
class SkeletonCategoryGrid extends StatelessWidget {
  const SkeletonCategoryGrid({super.key, this.count = 8});

  final int count;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: count,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 6,
        crossAxisSpacing: 9,
        childAspectRatio: 0.72,
      ),
      itemBuilder: (_, _) => const Column(
        children: [
          SkeletonBox(width: 80, height: 80, radius: 18),
          SizedBox(height: 8),
          SkeletonBox(width: 56, height: 10, radius: 5),
        ],
      ),
    );
  }
}

/// Full-screen placeholder for the Home dashboard while its first data
/// request is in flight. Mirrors the real layout: banner, shortcut row and
/// the two category grids.
class HomeSkeleton extends StatelessWidget {
  const HomeSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [
        SkeletonBox(height: top + 300, radius: 0),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SkeletonBox(width: 140, height: 18, radius: 6),
              const SizedBox(height: 12),
              const SkeletonCategoryGrid(count: 4),
              const SizedBox(height: 24),
              const SkeletonBox(width: 160, height: 18, radius: 6),
              const SizedBox(height: 12),
              const SkeletonCategoryGrid(),
            ],
          ),
        ),
      ],
    );
  }
}
