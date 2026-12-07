/// Medidas da folha, em frações da largura. Usadas igualmente na tela e
/// no PDF, para o papel exportado ficar idêntico ao do caderno.
class PageGeometry {
  /// Proporção A4 (altura / largura).
  static const aspect = 1.41421356;

  /// Espaço entre as linhas do papel pautado.
  static const lineSpacing = 0.052;

  /// Linha onde começa o texto (abaixo do título).
  static const firstLine = 3.2 * lineSpacing;

  /// Altura reservada ao título.
  static const titleTop = 0.9 * lineSpacing;

  static const leftMargin = 0.11;
  static const rightMargin = 0.05;
  static const bottomMargin = 1.0 * lineSpacing;

  /// Tamanho da letra em relação ao espaço entre linhas.
  static const fontRatio = 0.62;

  static int linesPerPage() =>
      ((aspect - firstLine - bottomMargin) / lineSpacing).floor();
}
