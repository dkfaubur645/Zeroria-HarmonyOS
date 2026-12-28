// Keep the four historical HarmonyOS paper IDs. Android uses 1 for dark
// and 3 for parchment, so only those two IDs are swapped at the sync boundary.
export class AppTheme {
  static readerBackground(themeMode: number, systemDarkMode: boolean): string {
    if (systemDarkMode) return '#151515';
    return ['#FAF7F0', '#F4E4C6', '#DCE8D2', '#151515', '#ECECEC', '#12342F'][themeMode] ?? '#FAF7F0';
  }

  static readerTextColor(themeMode: number, systemDarkMode: boolean): string {
    if (systemDarkMode) return '#E8E1D7';
    return ['#24211D', '#302415', '#243321', '#E8E1D7', '#202020', '#DDE8D5'][themeMode] ?? '#24211D';
  }

  static readerSecondaryTextColor(themeMode: number, systemDarkMode: boolean): string {
    return systemDarkMode || themeMode === 3 || themeMode === 5 ? '#C2BEB7' : '#68645D';
  }
}
