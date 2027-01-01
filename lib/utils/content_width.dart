// Ancho del contenido en PC, el mismo en el catálogo y en el detalle del
// perfume: el 60 % de la ventana, para que en monitores anchos el contenido
// llene la pantalla, y nunca menos de 1240 px (o todo el ancho menos los
// márgenes, si la ventana es más estrecha)

/// Margen mínimo a cada lado del contenido en PC.
const double desktopSideMargin = 32;

const double _contentBaseWidth = 1240;
const double _contentWidthFactor = 0.6;

/// Ancho del contenido centrado para una ventana de [windowWidth] px.
double desktopContentWidth(double windowWidth) {
  // Lo normal: 1240 px, o menos si la ventana no da para tanto
  double width = windowWidth - 2 * desktopSideMargin;
  if (width > _contentBaseWidth) width = _contentBaseWidth;

  // En monitores anchos, el 60 % de la ventana si es más
  final double wide = windowWidth * _contentWidthFactor;
  if (wide > width) width = wide;

  return width;
}
