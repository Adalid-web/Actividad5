/// Conservative cross-check against the reviewed field scope. An alias does
/// not prove that a crop/class is installed or that the result is accurate.
String? reviewedPlantCrop(String name) => switch (name.trim().toLowerCase()) {
  'vid' || 'uva' || 'grape' => 'grape',
  'papa' || 'patata' || 'potato' => 'potato',
  'maíz' || 'maiz' || 'maize' || 'corn' => 'maize',
  'tomate' || 'tomato' => 'tomato',
  _ => null,
};
bool compatiblePlantHypothesis(String crop, String label) {
  final family = reviewedPlantCrop(crop);
  return family != null &&
      label.startsWith('${family}_') &&
      label.length > family.length + 1;
}
