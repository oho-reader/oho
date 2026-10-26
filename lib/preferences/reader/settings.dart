enum ReadingMode {
  leftToRight('从左到右'),
  rightToLeft('从右到左'),
  continuous('连续滚动');

  const ReadingMode(this.label);
  final String label;
}

/// Global reader choices. Reading position belongs to library history;
/// zoom and controls remain temporary session state.
class ReaderSettings {
  const ReaderSettings({
    this.mode = ReadingMode.leftToRight,
    this.preloadPages = 3,
  }) : assert(preloadPages >= 0 && preloadPages <= maxPreloadPages);

  static const maxPreloadPages = 10;

  final ReadingMode mode;
  final int preloadPages;

  Map<String, Object> toJson() => {
    'mode': mode.name,
    'preloadPages': preloadPages,
  };

  factory ReaderSettings.fromJson(Map<String, dynamic> json) {
    final mode = ReadingMode.values.where((mode) => mode.name == json['mode']);
    final preload = json['preloadPages'];
    return ReaderSettings(
      mode: mode.firstOrNull ?? ReadingMode.leftToRight,
      preloadPages: preload is int && preload >= 0 && preload <= maxPreloadPages
          ? preload
          : 3,
    );
  }
}
