/// Hand-written stand-ins for MyFitnessPal's nutrition file. Only the header
/// and the way values are written follow the format in
/// `docs/diary-import.md`; no line comes from anyone's export.
const mfpHeader =
    'Date,Meal,Time,Calories,Fat (g),Saturated Fat,Polyunsaturated Fat,'
    'Monounsaturated Fat,Trans Fat,Cholesterol,Sodium (mg),Potassium,'
    'Carbohydrates (g),Fiber,Sugar,Protein (g),Vitamin A,Vitamin C,Calcium,'
    'Iron,Note';

/// One line under [mfpHeader].
String mfpLine(
  String date,
  String meal, {
  String time = '',
  String kcal = '500.0',
  String fat = '10.0',
  String carbs = '60.0',
  String protein = '40.0',
  String sodium = '300.0',
  String note = '',
}) =>
    '$date,$meal,$time,$kcal,$fat,1.0,2.0,3.0,0.5,20.0,$sodium,400.0,'
    '$carbs,5.0,6.0,$protein,7.0,8.0,9.0,10.0,$note';

String mfpFile(List<String> lines) =>
    '${[mfpHeader, ...lines].join('\r\n')}\r\n';
