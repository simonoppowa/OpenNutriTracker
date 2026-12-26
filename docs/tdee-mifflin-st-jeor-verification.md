# The Mifflin-St Jeor option: equation, activity levels, limits

Companion to [`tdee-iom-2005-verification.md`](tdee-iom-2005-verification.md).
Issue [#1311](https://github.com/simonoppowa/OpenNutriTracker/issues/1311).

## Bottom line

1. **IOM 2005 stays the default.** A profile that never opens the setting, and
   every stored config and backup from before it, calculates as it did.
2. **Mifflin-St Jeor gives energy at rest, not a daily total.** The app
   multiplies it by a physical activity level (PAL) from EFSA 2013:
   **1.4 / 1.6 / 1.8 / 2.0**.
3. **IOM's PA coefficients are not used with it.** They are fitted inside the
   IOM equation; sedentary is 1.00 there, which would return resting energy
   alone.
4. **The result still differs from most other apps.** They multiply by 1.2 to
   1.9, a set for which no primary source was found. See
   [Why not 1.2 to 1.9](#why-not-12-to-19).

## The equation

Mifflin MD, St Jeor ST, Hill LA, Scott BJ, Daugherty SA, Koh YO. *A new
predictive equation for resting energy expenditure in healthy individuals.*
Am J Clin Nutr 1990;51(2):241–247,
[doi:10.1093/ajcn/51.2.241](https://doi.org/10.1093/ajcn/51.2.241),
[PMID 2305711](https://pubmed.ncbi.nlm.nih.gov/2305711/). From the abstract:

| | Resting energy expenditure (kcal/day) |
| --- | --- |
| Males | `10 × weight [kg] + 6.25 × height [cm] − 5 × age [y] + 5` |
| Females | `10 × weight [kg] + 6.25 × height [cm] − 5 × age [y] − 161` |

This is the simplified form. The abstract also prints the regression it was
rounded from (9.99, 6.25, 4.92, 166 × sex, 161) and says that simplifying it
"did not affect its predictive value".

## The activity levels

EFSA Panel on Dietetic Products, Nutrition and Allergies (NDA). *Scientific
Opinion on Dietary Reference Values for energy.* EFSA Journal 2013;11(1):3005,
[doi:10.2903/j.efsa.2013.3005](https://doi.org/10.2903/j.efsa.2013.3005). EFSA
estimates daily energy as predicted resting energy × PAL, the step needed here,
and names four levels. The app has four, in the same order:

| App | EFSA's wording | PAL |
| --- | --- | --- |
| Sedentary | low active (sedentary) | 1.4 |
| Low active | moderately active | 1.6 |
| Active | active | 1.8 |
| Very active | very active | 2.0 |

EFSA predicts resting energy with Henry 2005, not Mifflin-St Jeor. A PAL is
defined as total over resting energy, so it does not belong to one resting
equation, but the pairing is the app's, not EFSA's.

**Cross-check.** Dividing the app's IOM 2005 result by the Mifflin-St Jeor
resting energy gives the PAL that IOM implies. For a man (30 y, 180 cm, 80 kg)
that is 1.47 / 1.61 / 1.78 / 2.09, for a woman (30 y, 165 cm, 60 kg) 1.45 /
1.63 / 1.80 / 2.04. The EFSA values sit next to both rows, which supports the
one-to-one mapping.

**They do not fall in IOM's bands of the same name.** IOM's bands are
half-open: sedentary 1.0 to below 1.4, low active 1.4 to below 1.6, active 1.6
to below 1.9, very active 1.9 to below 2.5. So EFSA's 1.4 is the first value of
IOM's low active band and 1.6 the first of its active band; 1.8 and 2.0 fall in
the band of the same name. The mapping goes by the order and wording of the
levels and by the cross-check above, not by the bands.

### Why not 1.2 to 1.9

Many calculators use 1.2 / 1.375 / 1.55 / 1.725 / 1.9, often credited to
Harris-Benedict. A search on 2026-12-24 found calculator sites repeating the
set and no study behind it. It has five levels to the app's four, and 1.2 for
sedentary is below the 1.40 that FAO/WHO/UNU 2001 gives as the start of the
sustainable range. For the man above it gives 2136 kcal, 478 below IOM and 356
below the EFSA pairing.

### Why not the app's own 1.25 / 1.5 / 1.75 / 2.2

[`pal_calc.dart`](../lib/core/utils/calc/pal_calc.dart) uses these to pick an
IOM band, where only the band matters. The IOM note lists them as unattributed.
As multipliers they would set the result directly.

## Gender and calorie profile

Same routing as IOM, through one shared function in
[`tdee_calc.dart`](../lib/core/utils/calc/tdee_calc.dart):

| Profile | Constant |
| --- | --- |
| Male; non-binary, testosterone-typical | + 5 |
| Female; non-binary, estrogen-typical | − 161 |
| Non-binary, averaged or not chosen | mean of both results |

## Ages, BMI, floors

- **Ages.** Derived from 498 healthy people aged 19 to 78. The app does not
  clamp or refuse outside that: the line continues, as the IOM equation's does
  below 19. The setting states the range, and shows users under 19 the notice
  onboarding shows them. Above 78 there is no extra notice.
- **BMI.** The sample held 264 normal-weight and 234 obese people, and one
  equation covers both. The IOM equation in use (p. 204) has no BMI branch
  either, so no BMI-dependent step was lost or added.
- **Floors.** The 1200 / 1500 kcal warning compares the finished goal, so it
  works for both equations. Neither equation raises a goal to the floor.

## What the switch does

kcal/day to maintain weight, without logged activity:

| Person | Activity | IOM 2005 | Mifflin-St Jeor | Difference |
| --- | --- | --- | --- | --- |
| Man, 30 y, 180 cm, 80 kg | Sedentary | 2614 | 2492 | −122 |
| | Low active | 2859 | 2848 | −11 |
| | Active | 3165 | 3204 | +39 |
| | Very active | 3716 | 3560 | −156 |
| Woman, 30 y, 165 cm, 60 kg | Sedentary | 1912 | 1848 | −64 |
| | Low active | 2156 | 2112 | −44 |
| | Active | 2383 | 2376 | −6 |
| | Very active | 2697 | 2640 | −56 |
| Woman, 70 y, 155 cm, 55 kg | Sedentary | 1499 | 1411 | −88 |
| Woman, 45 y, 165 cm, 95 kg | Active | 2758 | 2871 | +114 |

The weight-goal adjustment, the manual offset and logged activity are added to
either in the same way.

## Not verified

- **Full text of both papers.** The equation, sample and ages come from the
  PubMed record, the PAL values and wording from the abstract EFSA's publisher
  deposited with Crossref. The journal pages refused automated access.
- **A published worked example.** None was found, so the fixtures in
  [`tdee_mifflin_st_jeor_test.dart`](../test/unit_test/tdee_mifflin_st_jeor_test.dart)
  are calculated by hand from the abstracts.
- **Academy of Nutrition and Dietetics.** Search extracts of its adult weight
  management guideline describe multiplying Mifflin-St Jeor by an activity
  factor from IOM's four PAL bands (1.0–1.4, 1.4–1.6, 1.6–1.9, 1.9–2.5). The
  document itself could not be read, so nothing here rests on it.
