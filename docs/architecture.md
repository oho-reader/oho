# Architecture

## Directory responsibilities

The application code is organized by responsibility:

- `lib/app/`: startup, application resource assembly and release, the app root, and the top-level shell.
- `lib/domain/`: pure Dart application models, constraints, behavior, and read interfaces.
- `lib/data/repositories/`: data entry points, business coordination, and related background work.
- `lib/data/services/`: database, files, networking, source runtime, and platform capabilities.
- `lib/data/services/database/`: `AppDatabase`, schema, migrations, transactions, and stores.
- `lib/data/models/`: models needed at external boundaries.
- `lib/ui/<feature>/`: feature pages, ViewModels, and cohesive presentation code.
- `lib/ui/core/`: presentation components and state shared across features.
- `lib/ui/navigation.dart`: routes and navigation orchestration.
- `lib/utils/`: pure helpers without business ownership, state, or external resource lifetimes.

The top-level code directories can be listed with:

```powershell
	Get-ChildItem lib -Directory
```

## Dependency boundaries

`domain` depends only on the Dart SDK and other domain files. It has no dependency on Flutter, Drift, Riverpod, data, or UI.

Repositories coordinate business operations and expose domain models. A repository can explicitly depend on another repository, but the dependency graph remains acyclic. Services depend on lower-level capabilities. They do not call back into repositories through callbacks or providers.

Repositories and services use constructor injection. `lib/app/providers.dart` contains resource injection anchors and data capability factories. Feature ViewModel providers live with their features.

## Database access

Database access follows `Repository -> Store -> AppDatabase`. Repositories do not use the Drift DSL, generated tables, or transaction objects directly. Database records are mapped within data, and UI consumes domain models.

A store groups a complete database operation and can access several tables. Related database changes happen in one transaction. Repositories coordinate file and network operations outside that transaction.

The application uses one shared database connection. `AppDependencies.load` in `lib/app/dependencies.dart` creates the database and assembles repositories with stores backed by that connection.

## Source runtime memory

`JsfSourceRuntime` owns each source worker and all temporary JS handles. Binary values cross both directions as ArrayBuffers/Uint8Arrays, including nested host arguments and hook results; JSF's JSON snapshots are used only after binary buffers have been separated. Byte views transfer only their visible range. Temporary recursive JS closures explicitly release captured buffer references rather than waiting for cycle collection.

Image transforms are admitted one at a time per source, with a bounded waiting queue, so reader and download concurrency do not multiply the JS image working set. Other hooks remain asynchronous. Per-source caches and collection budgets live in the source repository. Heap and image-size limits do not guarantee device-wide memory availability.

## Downloads

`DownloadQueue` owns durable task transitions and their observable state. It stages changes, persists them through `DownloadsStore`, and then updates the existing task objects and notifies listeners. Queue-wide and comic-scoped pause/resume operations commit in one transaction. Startup also commits paused task states before exposing the restored queue. Clearing a task error writes an explicit database null.

`DownloadRepository` retains network work, checkpoint files, worker revisions, scheduling, and final cleanup. Ordinary pause/resume invalidates affected work only after the queue commit succeeds. A failed command reports an error without changing committed task state or stopping unrelated work.

The worker resolves and persists metadata for all runnable chapters before downloading images. Resolved chapter content stays in memory for the current task revision; pause, retry, network invalidation, and restart require fresh source resolution. Image work still follows queue order without preempting the active chapter. Metadata failures affect only their chapter, while persistence failures stop dispatch.

Completed chapters are published to the local library immediately but retain a `completed` task row while their comic has unfinished tasks. Publication and the completed-row update, or final comic-wide queue removal, commit in one store transaction. Completed rows retain their page counts and queue positions across restart, are excluded from scheduling and controls, and cannot be cancelled as unfinished work. Cancelling the last unfinished task also clears the comic's completed queue rows without deleting published chapters. Both download list levels and comic progress use this same batch, not all historical local chapters. Comic thumbnails keep a comic-scoped identity across chapter transitions.

Page progress is backed by committed checkpoint files, not a database write per page. Chapter metadata and its matching checkpoint count are published together. A background queue write failure stops dispatch until a successful manual resume; network changes and newly enqueued tasks do not release that stop. An interrupted task can retain its last committed downloading state and becomes runnable again after manual recovery.

Disk exhaustion stops work even if saving paused states also fails. The queue retains the storage warning and last committed task states rather than publishing an uncommitted pause. The downloads page keeps manual resume available while the queue is stopped.

`test/data/repositories/download_transitions_test.dart` exercises these failure rules through the repository with a real in-memory database and rejected writes. Ordering, checkpoint, and retry behavior remain covered by the download ordering and retry tests.

## Presentation responsibilities

Riverpod remains the state-management mechanism. ViewModels combine data, maintain presentation state, and call repositories. They do not hold `BuildContext`, create widgets, or navigate.

Views own layout, gestures, focus, scrolling, animation, navigation, and feedback. Simple subscriptions use lightweight providers rather than a ViewModel that only forwards calls.

`ui/core` does not depend on concrete feature pages. Shared comic presentation code has the following owners:

| Responsibility | Location |
| --- | --- |
| Cross-page comic subscriptions | `lib/ui/core/comics/state.dart` |
| Favorite and reading-progress annotations | `lib/ui/core/comics/annotations.dart` |
| Favorite editing flows | `lib/ui/favorites/` |

## Shared UI conventions

Application-wide colors, shapes, sizes, and elevation belong in `lib/ui/theme.dart`. Feature pages do not introduce local overrides for an existing shared control.

| Responsibility | Shared implementation |
| --- | --- |
| Icon-only floating actions with required tooltips and explicit Hero identities | `lib/ui/core/app_floating_action_button.dart` |
| Reorderable settings rows with an enabled switch | `lib/ui/core/settings/reorderable_toggle_list.dart` |
| Immediate whole-item press feedback, non-interactive drag regions, and reorder haptics | `lib/ui/core/reorderable_item.dart` |
| Ordinary cancel and confirm dialogs, including destructive action colors | `lib/ui/core/feedback/confirmation_dialog.dart` |
| Installed source names and the Local label | `sourceNamesProvider` in `lib/ui/core/comics/state.dart` |
| Loading and error feedback that preserves the content subtree | `lib/ui/core/feedback/loading_overlay.dart` |
| Full-page errors with optional retry | `lib/ui/core/feedback/page_error.dart` |

Floating actions use `Scaffold.floatingActionButton` for safe-area, keyboard, and Snackbar avoidance. The reader's chapter-edge scaffold lives inside the reading surface's existing safe area, with the toolbar overlaid by the reader page.

Shared widgets receive presentation data and callbacks. Pages retain provider subscriptions, persistence, navigation, and operation-specific validation. Rich previews and multi-choice dialogs remain feature-owned. Unknown source names fall back to the source ID.

## Resource ownership

The creator ultimately releases a resource. Borrowers remove their own listeners and presentation state without closing the shared resource.

`AppBootstrap` in `lib/app/bootstrap.dart` owns loaded `AppDependencies` and the process logger transferred from `main`. If dependency loading finishes after bootstrap disposal, the late result is closed rather than published.

`AppDependencies.close` releases application-owned resources, waits for preference saves, closes downloads and sources, and finally closes the shared database. `OhoApp` in `lib/app/app.dart` exposes those resources through provider overrides. Those overrides do not transfer ownership to borrowers.

Default providers can own resources they create. For example, the default `appLogProvider` and `comicCacheProvider` register cleanup for their own resources. Application overrides borrow the corresponding application-owned resources instead.

Provider factories remain lazy. Asynchronous factories account for disposal before completion. For example, `searchFilterPreferencesProvider` disposes a late-created model when its provider is no longer mounted.

`ReadingNavigation` creates the route-scoped `ReadingSessionViewModel`. The route borrows its session state and forwards lifecycle events without closing it. Navigation closes the model after the route push result; the model waits for route removal before draining final progress writes and releasing its notification state. Chapter image ownership remains in `ReaderViewModel`.

Reader image ownership and progress writes have additional route-completion requirements, described in [Reader lifecycle](reader-lifecycle.md).

## Portable backups

`lib/app/backup.dart` owns live-setting coordination for backup export and restore: drain pending saves, call `BackupRepository`, and refresh settings after an app replacement restore. It borrows existing models through providers without taking ownership. Unused catalog and filter providers stay lazy; provider factories retain disposal and late-result cleanup. Replacement loading is not awaited, and its later errors remain provider errors rather than restore warnings.

`BackupViewModel` owns operation state, feedback text, and favorite-view invalidation. The coordinator returns a refresh result without presentation text. `BackupRepository` retains the portable-key allowlist, archive validation, storage replacement, and rollback. Merge imports and favorites backups do not replace app preferences.

The allowlist includes user-configured comment keywords. It deliberately excludes translation attempt and Wi-Fi probe timestamps, source configuration and credentials, caches, and local content files. App lock and task-switcher protection remain native, device-local settings: restoring data must not change the target device's protection state.

When adding a persisted setting, explicitly decide whether it is portable. For portable settings, update the allowlist and value validation, save draining, restore refresh, and backup round-trip coverage. For exclusions, record the reason. `test/ui/backup_settings_test.dart` exercises the current portable settings and known probe-state exclusions; it does not automatically discover future unregistered keys. Save draining is not a global write lock.

## App lock

`AppLockRepository` owns the lock state and uses `local_auth` for system device authentication, including device credentials. `AppLockGate` covers the entire navigator without disposing its routes. It obscures content on temporary inactivity and locks on background entry; authentication is single-flight and cancellation never grants access.

`AppPrivacy` bridges native task-switcher protection. Its native persisted flag is the single source for both the app-lock preference and snapshot protection, so protection is available before Flutter starts. This device-local setting is not included in portable backups. iOS retains a blur cover until Flutter paints a safe frame; Android disables recents screenshots where supported and uses a native cover during inactivity, with `FLAG_SECURE` on older systems. Ordinary focused foreground screenshots remain allowed.

## File organization

Business directories use responsibility-based filenames. A small feature can remain in one file. Files are split or combined by cohesive responsibility, not by a fixed file-count target.

The project avoids forwarding-only layers, mechanical abstract and implementation pairs, and repository-wide barrel files.
