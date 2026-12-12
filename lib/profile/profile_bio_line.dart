import 'package:flutter/material.dart';

/// Compact public bio line used in direct-chat rows.
class ProfileBioLine extends StatelessWidget {
  final String value;

  const ProfileBioLine({super.key, required this.value});

  @override
  Widget build(BuildContext context) {
    final text = value.trim();
    if (text.isEmpty) return const SizedBox.shrink();
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          color: color.withValues(alpha: .82),
        ),
      ),
    );
  }
}
