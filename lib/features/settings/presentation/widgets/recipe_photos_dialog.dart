import 'package:flutter/material.dart';
import 'package:opennutritracker/core/utils/recipe_photo_downloader.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Asks before a recipe import contacts the servers its photos are on
/// (#1140). Pops true to download, false to import without photos, and null
/// when the import is cancelled.
class RecipePhotosDialog extends StatelessWidget {
  final List<String> hosts;

  const RecipePhotosDialog({super.key, required this.hosts});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      // A file can name any number of servers, and each one is listed.
      scrollable: true,
      title: Text(s.importRecipePhotosTitle),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.importRecipePhotosContent),
          const SizedBox(height: 12),
          Text(hosts.join('\n'), style: Theme.of(context).textTheme.titleSmall),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.dialogCancelLabel),
        ),
        Semantics(
          identifier: 'recipe-photos-skip',
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(s.importRecipePhotosSkipAction),
          ),
        ),
        Semantics(
          identifier: 'recipe-photos-download',
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(s.importRecipePhotosDownloadAction),
          ),
        ),
      ],
    );
  }
}

String recipePhotoProblemText(S s, RecipePhotoProblem problem) =>
    switch (problem) {
      RecipePhotoProblem.invalidUrl => s.importRecipePhotoInvalidUrlReason,
      RecipePhotoProblem.privateAddress =>
        s.importRecipePhotoPrivateAddressReason,
      RecipePhotoProblem.tooLarge => s.importRecipePhotoTooLargeReason,
      RecipePhotoProblem.notAnImage => s.importRecipePhotoNotAnImageReason,
      RecipePhotoProblem.timedOut => s.importRecipePhotoTimedOutReason,
      RecipePhotoProblem.failed => s.importRecipePhotoFailedReason,
    };
