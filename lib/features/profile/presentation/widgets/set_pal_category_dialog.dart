import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/generated/l10n.dart';

class SetPALCategoryDialog extends StatelessWidget {
  const SetPALCategoryDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return SimpleDialog(
      title: Text(S.of(context).selectPalCategoryLabel),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Dimens.spacing24,
            0,
            Dimens.spacing24,
            Dimens.spacing8,
          ),
          child: Text(S.of(context).onboardingActivityQuestionSubtitle),
        ),
        SimpleDialogOption(
          child: Text(S.of(context).palSedentaryLabel),
          onPressed: () {
            Navigator.pop(context, UserPALEntity.sedentary);
          },
        ),
        SimpleDialogOption(
          child: Text(S.of(context).palLowLActiveLabel),
          onPressed: () {
            Navigator.pop(context, UserPALEntity.lowActive);
          },
        ),
        SimpleDialogOption(
          child: Text(S.of(context).palActiveLabel),
          onPressed: () {
            Navigator.pop(context, UserPALEntity.active);
          },
        ),
        SimpleDialogOption(
          child: Text(S.of(context).palVeryActiveLabel),
          onPressed: () {
            Navigator.pop(context, UserPALEntity.veryActive);
          },
        ),
      ],
    );
  }
}
