import 'package:flutter/material.dart';

// Stable tab identities; display order is determined by the shell's tab list.
enum AppTab {
  home('Home', Icons.home_outlined),
  favorites('Favorites', Icons.favorite_outline),
  explore('Explore', Icons.explore_outlined),
  category('Category', Icons.category_outlined);

  const AppTab(this.label, this.icon);

  final String label;
  final IconData icon;
}
