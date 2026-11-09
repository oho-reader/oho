# Oho

## Product scope

Oho is a general-purpose comic reader for Android and iOS. It does not provide comic content. Users import sources, and the app provides a unified interface with local favorites, downloads, and reading history.

Sources, their contract, and the development template are maintained in the separate `oho-sources` repository. Links assume a sibling checkout. Resolve its location before source work if it is stored elsewhere.

## Required constraints

- This is early-stage development. Do not add backward compatibility. Old data may become invalid after changes.
- Never change version numbers, including source versions.
- Keep `domain` dependent only on the Dart SDK and domain files.
- Keep database access in `Repository -> Store -> AppDatabase`. Repositories do not use Drift DSL, generated tables, or transaction objects directly. UI consumes domain models.
- Keep repository dependencies acyclic. Services do not call back into repositories.
- Retain Riverpod and constructor injection for repositories and services.
- ViewModels combine data and presentation state. They do not hold `BuildContext`, create widgets, or navigate. Views own interaction and navigation.
- Resource creators own final cleanup. Borrowers release only their own listeners and state.
- Keep `ui/core` independent of concrete feature pages.
- Use responsibility-based files. Avoid forwarding-only layers, mechanical abstract and implementation pairs, and repository-wide barrels.

## Terminology

- Imported: comics imported from directories or archives.
- Downloaded: completed downloads that have been published to the local library.
- Local: the on-device scope, which can include both Imported and Downloaded comics.

## Read for the task

Read the relevant documents before editing. Do not load every document for every task.

| Task | Read first |
| --- | --- |
| Setup, running, tests, static analysis, or code generation | [Set up and verify development](docs/development.md) |
| Repository, Store, provider, shared presentation, cross-layer, or resource ownership changes | [Architecture](docs/architecture.md) |
| Reader cache, chapter switching, exit, or progress persistence changes | [Reader lifecycle](docs/reader-lifecycle.md) |
| Source contract or runtime integration changes | Source repository [README](../oho-sources/README.md), [API reference](../oho-sources/oho.js), and [template](../oho-sources/template.js) |

Read the target source files and related tests before changing them. Follow an existing example of the pattern being modified. Use the development guide for verification commands.
