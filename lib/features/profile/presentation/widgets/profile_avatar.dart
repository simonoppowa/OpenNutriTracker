import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image.dart';

/// Round avatar for a profile: shows the profile picture when there is one,
/// otherwise the first letter of the name, falling back to a person icon
/// for an unnamed profile.
class ProfileAvatar extends StatelessWidget {
  final ProfileEntity profile;
  final double radius;

  const ProfileAvatar({super.key, required this.profile, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final imagePath = profile.imagePath;

    final initial = profile.name.trim().isEmpty
        ? Icon(Icons.person_outline, size: radius)
        : Text(
            profile.name.trim().characters.first.toUpperCase(),
            style: TextStyle(fontSize: radius * 0.9),
          );

    return CircleAvatar(
      radius: radius,
      backgroundColor: theme.colorScheme.primaryContainer,
      foregroundColor: theme.colorScheme.onPrimaryContainer,
      child: imagePath == null
          ? initial
          : ClipOval(
              child: UserImage(
                storedPath: imagePath,
                width: radius * 2,
                height: radius * 2,
                thumbnail: true,
                fallback: Center(child: initial),
              ),
            ),
    );
  }
}
