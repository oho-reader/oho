enum HomeCard {
  history('历史'),
  readLater('稍后再看'),
  localComics('本地'),
  imageFavorites('图片收藏'),
  following('追更');

  const HomeCard(this.label);
  final String label;
}

enum FavoriteOpenAction {
  menu('显示菜单'),
  details('查看详情'),
  read('阅读'),
  offline('离线阅读');

  const FavoriteOpenAction(this.label);
  final String label;
}

enum ThemeAppearance { light, dark, system }

enum ThemePalette {
  dynamicColors('系统动态', null),
  pink('淡粉色', 0xFFF4B8C8),
  red('红色', 0xFFF44336),
  orange('橙色', 0xFFFF9800),
  amber('琥珀色', 0xFFFFC107),
  yellow('黄色', 0xFFFFEB3B),
  lime('酸橙色', 0xFFCDDC39),
  lightGreen('浅绿色', 0xFF8BC34A),
  green('绿色', 0xFF4CAF50),
  teal('青色', 0xFF009688),
  cyan('蓝绿色', 0xFF00BCD4),
  lightBlue('浅蓝色', 0xFF03A9F4),
  blue('蓝色', 0xFF2196F3),
  indigo('靛蓝色', 0xFF3F51B5),
  purple('紫色', 0xFF9C27B0),
  deepPurple('深紫色', 0xFF673AB7),
  blueGrey('蓝灰色', 0xFF607D8B),
  brown('棕色', 0xFF795548),
  grey('灰色', 0xFF9E9E9E);

  const ThemePalette(this.label, this.seed);
  final String label;
  final int? seed;
}
