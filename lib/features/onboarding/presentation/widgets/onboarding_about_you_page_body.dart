import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/adaptive/fold_split.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/presentation/sources_screen.dart';
import 'package:opennutritracker/core/presentation/widgets/calories_profile_info_dialog.dart';
import 'package:opennutritracker/core/utils/bounds/validator.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_gender_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_fold_row.dart';
import 'package:opennutritracker/generated/l10n.dart';

class OnboardingAboutYouPageBody extends StatefulWidget {
  final Function(
    bool active,
    UserGenderSelectionEntity? gender,
    CaloriesProfileEntity? caloriesProfile,
    DateTime? birthday,
  ) setPageContent;

  final UserGenderSelectionEntity? initialGender;
  final CaloriesProfileEntity? initialCaloriesProfile;
  final DateTime? initialBirthday;

  /// Set in iPhone Duo's book pose: gender on the leading side of the fold,
  /// age on the trailing side.
  final FoldColumns? foldColumns;

  const OnboardingAboutYouPageBody({
    super.key,
    required this.setPageContent,
    this.initialGender,
    this.initialCaloriesProfile,
    this.initialBirthday,
    this.foldColumns,
  });

  @override
  State<OnboardingAboutYouPageBody> createState() =>
      _OnboardingAboutYouPageBodyState();
}

class _OnboardingAboutYouPageBodyState
    extends State<OnboardingAboutYouPageBody> {
  final _dateInput = TextEditingController();
  DateTime? _selectedDate;

  UserGenderSelectionEntity? _selectedGender;
  CaloriesProfileEntity? _selectedCaloriesProfile;

  @override
  void initState() {
    super.initState();
    _selectedGender = widget.initialGender;
    _selectedCaloriesProfile = widget.initialCaloriesProfile;
    _selectedDate = widget.initialBirthday;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_selectedDate != null && _dateInput.text.isEmpty) {
      _dateInput.text =
          MaterialLocalizations.of(context).formatCompactDate(_selectedDate!);
    }
  }

  UserGenderEntity _toEntity(UserGenderSelectionEntity selection) {
    switch (selection) {
      case UserGenderSelectionEntity.genderMale:
        return UserGenderEntity.male;
      case UserGenderSelectionEntity.genderFemale:
        return UserGenderEntity.female;
      case UserGenderSelectionEntity.genderNonBinary:
        return UserGenderEntity.nonBinary;
    }
  }

  void _onGenderSelected(UserGenderSelectionEntity selection) {
    setState(() {
      _selectedGender = selection;
      if (selection != UserGenderSelectionEntity.genderNonBinary) {
        _selectedCaloriesProfile = null;
      }
      checkCorrectInput();
    });
  }

  Future<void> _openCaloriesProfileDialog() async {
    final selected = await showDialog<CaloriesProfileEntity>(
      context: context,
      builder: (context) => CaloriesProfileInfoDialog(
        initialProfile:
            _selectedCaloriesProfile ?? CaloriesProfileEntity.averaged,
      ),
    );
    if (selected == null) return;
    setState(() {
      _selectedCaloriesProfile = selected;
      checkCorrectInput();
    });
  }

  @override
  Widget build(BuildContext context) {
    final showNonBinaryNotice =
        _selectedGender == UserGenderSelectionEntity.genderNonBinary;
    final birthday = _selectedDate;
    final showAdultEquationNotice =
        birthday != null && ValueValidator.isUnderAdultAge(birthday);
    final leading = <Widget>[
      Row(
        children: [
          Expanded(
            child: AutoSizeText(
              S.of(context).genderLabel,
              maxLines: 1,
              minFontSize: 16,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: S.of(context).sourcesIconTooltip,
            icon: const Icon(Icons.info_outline),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const SourcesScreen())),
          ),
        ],
      ),
      Text(
        S.of(context).onboardingGenderQuestionSubtitle,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 16.0),
      Wrap(
        spacing: 8.0,
        runSpacing: 8.0,
        children: [
          _buildGenderChip(UserGenderSelectionEntity.genderMale),
          _buildGenderChip(UserGenderSelectionEntity.genderFemale),
          _buildGenderChip(UserGenderSelectionEntity.genderNonBinary),
        ],
      ),
      if (showNonBinaryNotice) ...[
        const SizedBox(height: 12.0),
        Container(
          padding: const EdgeInsets.all(12.0),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 18,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      S.of(context).onboardingNonBinaryDisclaimer,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8.0),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _openCaloriesProfileDialog,
                  icon: const Icon(Icons.tune_outlined, size: 18),
                  label: Text(
                    (_selectedCaloriesProfile ?? CaloriesProfileEntity.averaged)
                        .getName(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 32.0),
    ];
    final trailing = <Widget>[
      Text(
        S.of(context).ageLabel,
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      Text(
        S.of(context).onboardingBirthdayQuestionSubtitle,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 16.0),
      Semantics(
        identifier: 'onboarding-birthday-field',
        child: TextFormField(
          controller: _dateInput,
          readOnly: true,
          decoration: InputDecoration(
            hintText: S.of(context).onboardingEnterBirthdayLabel,
            labelText: S.of(context).onboardingEnterBirthdayLabel,
            prefixIcon: const Icon(Icons.calendar_month_outlined),
            filled: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onTap: onDateInputClicked,
        ),
      ),
      if (showAdultEquationNotice) ...[
        const SizedBox(height: 12.0),
        _buildAdultEquationNotice(),
      ],
    ];
    final columns = widget.foldColumns;
    if (columns != null) {
      return OnboardingFoldRow(
        columns: columns,
        leading: leading,
        trailing: trailing,
      );
    }
    return SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [...leading, ...trailing],
      ),
    );
  }

  /// Shown for 13–18 year olds. The calorie goal is still calculated, but
  /// the IOM 2005 equations behind it are the adult set, and saying so is
  /// more honest than quietly handing a teenager an adult number.
  Widget _buildAdultEquationNotice() {
    return Container(
      padding: const EdgeInsets.all(12.0),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline,
            size: 18,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              S.of(context).onboardingAdultEquationNotice,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGenderChip(UserGenderSelectionEntity selection) {
    final entity = _toEntity(selection);
    return Semantics(
      identifier: 'onboarding-gender-${selection.name}',
      child: ChoiceChip(
        label: Text(entity.getName(context)),
        avatar: entity.getIcon(size: 18),
        selected: _selectedGender == selection,
        onSelected: (_) => _onGenderSelected(selection),
      ),
    );
  }

  void onDateInputClicked() async {
    final selected = _selectedDate;
    final pickedDate = await showDatePicker(
      context: context,
      // Nobody scrolls month by month to 1994, so the picker opens on the
      // year grid.
      initialDatePickerMode: DatePickerMode.year,
      initialDate: selected != null
          ? ValueValidator.clampBirthday(selected)
          : ValueValidator.getInitialBirthdayDate(),
      firstDate: ValueValidator.getFirstDate(),
      lastDate: ValueValidator.getLastDate(),
    );
    if (pickedDate == null || !mounted) return;
    final localizations = MaterialLocalizations.of(context);
    final formattedDate = localizations.formatCompactDate(pickedDate);
    setState(() {
      _selectedDate = pickedDate;
      _dateInput.text = formattedDate;
      checkCorrectInput();
    });
  }

  void checkCorrectInput() {
    if (_selectedGender != null && _selectedDate != null) {
      widget.setPageContent(
        true,
        _selectedGender,
        _selectedCaloriesProfile,
        _selectedDate,
      );
    } else {
      widget.setPageContent(false, null, null, null);
    }
  }
}
