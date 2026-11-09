# Oho

Oho is a general-purpose comic reader for Android and iOS. It does not provide comic content. Users import sources to access content from supported websites.

The app presents comics from different sources through one interface, with local favorites, downloads, and reading history. It also supports comics imported from directories and archives.

## Development

The app uses Flutter, Riverpod, and Drift. See [Set up and verify development](docs/development.md) for environment setup, device execution, tests, and code generation.

## Documentation

- [Agent instructions](AGENTS.md): project constraints and task-specific reading.
- [Architecture](docs/architecture.md): directory responsibilities, dependency boundaries, and resource ownership.
- [Reader lifecycle](docs/reader-lifecycle.md): chapter image ownership and progress persistence on exit.

## Comic sources

Sources, their API reference, and the development template are maintained in the separate `oho-sources` repository. The links below assume that both repositories share a parent directory:

- [Source repository](../oho-sources/README.md)
- [Source API reference](../oho-sources/oho.js)
- [Source template](../oho-sources/template.js)

The app repository does not maintain a second copy of the source contract.
