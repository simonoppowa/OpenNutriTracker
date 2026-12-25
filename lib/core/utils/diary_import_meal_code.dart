const _prefix = 'diary-import:';

/// The `code` of the meal behind an entry imported from another app's diary
/// (#1641), made from the entry's own [entryId]. Unique, like that of a
/// Quick Add entry, so an edit or a delete by code reaches one entry only.
String diaryImportMealCode(String entryId) => '$_prefix$entryId';

/// Whether [code] was made by [diaryImportMealCode].
bool isDiaryImportMealCode(String? code) => code?.startsWith(_prefix) ?? false;
