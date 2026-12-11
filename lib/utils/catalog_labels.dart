// Textos que se muestran para los valores guardados en Firestore. Son los
// únicos que admite el seeder (GENRES y SEASONS en tools/seeder/seed.mjs).
// Los usan los filtros del catálogo y la tarjeta de perfume.

/// Género guardado -> texto visible.
const Map<String, String> genreLabels = {
  'male': 'Hombre',
  'female': 'Mujer',
  'unisex': 'Unisex',
};

/// Temporada guardada -> texto visible.
const Map<String, String> seasonLabels = {
  'spring': 'Primavera',
  'summer': 'Verano',
  'fall': 'Otoño',
  'winter': 'Invierno',
};
