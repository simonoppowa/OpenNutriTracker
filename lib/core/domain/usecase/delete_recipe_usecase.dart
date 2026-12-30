import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/meal_photo_usage_data_source.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';

// Non-cascading: past IntakeDBO entries that referenced this recipe are
// retained because they hold a frozen snapshot of the meal at log time.
// Their kcal/macros stay accurate; deleting "I ate vanilla cake on Tuesday"
// would feel destructive for an artifact the user spent time creating.
class DeleteRecipeUseCase {
  static final _log = Logger('DeleteRecipeUseCase');

  final RecipeRepository _repository;
  final FavouriteMealRepository _favouriteMealRepository;
  final MealPhotoUsageDataSource _photoUsage;

  DeleteRecipeUseCase(
    this._repository,
    this._favouriteMealRepository,
    this._photoUsage,
  );

  /// A starred recipe stays on Favourites as its snapshot (#1307), so every
  /// profile's snapshot is brought up to the version being deleted first.
  /// The lock keeps a profile switch out between the two steps.
  Future<void> delete(String id) => withTrackedDayLock(() async {
    final imagePath = _repository.getRecipeById(id)?.imagePath;
    await _favouriteMealRepository.keepLatestRecipeSnapshot(id);
    await _repository.deleteRecipe(id);
    await _deletePhoto(id, imagePath);
  });

  /// Removes the recipe's own photo file, unless something that outlives the
  /// recipe still shows it: a diary entry, a favourite, a prepared food or
  /// another recipe's ingredient. A path that does not belong to this recipe —
  /// a restored backup can hold any — is left alone. The recipe is already
  /// gone, so a file that cannot be removed is only logged.
  Future<void> _deletePhoto(String id, String? imagePath) async {
    if (imagePath !=
        UserImageStorage.relativePathFor(UserImageKind.recipe, id)) {
      return;
    }
    try {
      if (await _photoUsage.isUsedByAnyEntry(imagePath!)) return;
      await UserImageStorage.delete(imagePath);
    } catch (error, stackTrace) {
      _log.warning(
        'Could not remove a deleted recipe photo',
        error,
        stackTrace,
      );
    }
  }
}
