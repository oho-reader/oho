enum ReadingMode {
  leftToRight('从左到右'),
  rightToLeft('从右到左'),
  continuous('连续滚动');

  const ReadingMode(this.label);
  final String label;
}

/// Application-wide reader choices; position and zoom belong to the session.
class ReaderSettings {
  const ReaderSettings({
    this.mode = ReadingMode.leftToRight,
    this.preloadPages = 3,
    this.tapToTurn = false,
    this.doubleTapZoom = true,
    this.longPressZoom = false,
  }) : assert(preloadPages >= 0 && preloadPages <= maxPreloadPages);

  static const maxPreloadPages = 10;

  final ReadingMode mode;
  final int preloadPages;
  final bool tapToTurn;
  final bool doubleTapZoom;
  final bool longPressZoom;

  ReaderSettings copyWith({
    ReadingMode? mode,
    int? preloadPages,
    bool? tapToTurn,
    bool? doubleTapZoom,
    bool? longPressZoom,
  }) => ReaderSettings(
    mode: mode ?? this.mode,
    preloadPages: preloadPages ?? this.preloadPages,
    tapToTurn: tapToTurn ?? this.tapToTurn,
    doubleTapZoom: doubleTapZoom ?? this.doubleTapZoom,
    longPressZoom: longPressZoom ?? this.longPressZoom,
  );

  Map<String, Object> toJson() => {
    'mode': mode.name,
    'preloadPages': preloadPages,
    'tapToTurn': tapToTurn,
    'doubleTapZoom': doubleTapZoom,
    'longPressZoom': longPressZoom,
  };

  factory ReaderSettings.fromJson(Map<String, dynamic> json) {
    final mode = ReadingMode.values.where((mode) => mode.name == json['mode']);
    final preload = json['preloadPages'];
    return ReaderSettings(
      mode: mode.firstOrNull ?? ReadingMode.leftToRight,
      tapToTurn: json['tapToTurn'] == true,
      doubleTapZoom: json['doubleTapZoom'] != false,
      longPressZoom: json['longPressZoom'] == true,
      preloadPages: preload is int && preload >= 0 && preload <= maxPreloadPages
          ? preload
          : 3,
    );
  }
}

/// Zero-based page and the fraction of its height above the viewport.
/// Zoom is deliberately not part of persistent reading progress.
class ReadingPosition {
  const ReadingPosition({
    this.pageIndex = 0,
    this.pageOffset = 0,
    this.completed = false,
  });

  final int pageIndex;
  final double pageOffset;
  final bool completed;
}

/// Whether a missing saved chapter blocks reading or falls back to the first
/// chapter in an offline-only directory.
enum ReadingResumePolicy { requireSavedChapter, firstAvailableChapter }
