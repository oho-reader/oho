## Architecture

- Shallow MVVM; responsibility-based files, no feature-module layers or forwarding barrels.
- `app/`: startup, composition, root/shell, app-owned resource cleanup.
- `domain/`: models, rules, read contracts; Dart SDK/domain dependencies only.
- `data/repositories/`: business data and coordination; acyclic dependencies.
- `data/stores/`: persistence via `Repository -> Store -> AppDatabase`; no Drift/generated types in repositories or UI.
- `data/services/`: runtime, files, networking, platform mechanisms; no repository dependencies.
- `data/preferences/`: persisted settings, not nominal repositories.
- `ui/<feature>/`: Views, ViewModels, cohesive presentation helpers; no extra nested layers.
- ViewModels: combine data and presentation state; no `BuildContext`, widgets, or navigation.
- Views: rendering, interaction, navigation; consume domain models, not database records.
- `ui/core/`: shared presentation; no concrete feature dependencies; widgets receive prepared data/callbacks.
- Riverpod + constructor injection; creators own cleanup, borrowers remove only their listeners/state.

## Commands

```sh
# Install locked dependencies after checkout or dependency changes.
flutter pub get --enforce-lockfile

# Check formatting before finishing code changes.
dart format --output=none --set-exit-if-changed lib test tool

# Run static analysis after code changes.
flutter analyze --no-pub

# Run the full test suite before finishing changes.
flutter test

# Run relevant tests during development, replacing the path with the affected test file or directory.
flutter test <test-path>
```

## Source development

When developing comic sources, go to `../oho-sources` and read `README.md`, `oho.js`, and `template.js`.
