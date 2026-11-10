# Glossary

## Library scope

- **Imported**: comics imported from directories or archives.
- **Downloaded**: completed downloads published to the local library.
- **Local**: the on-device scope, including Imported and Downloaded comics.

## Reading

- **Reading session**: the lifetime of one reader route, including initial chapter preparation, any chapter switches, and final progress persistence. Navigation owns its final cleanup; views borrow its state.
- **Prepared chapter**: loaded chapter content, its starting position, and its chapter-bound progress writer. Preparation alone does not save progress. A chapter that finishes preparing after session closing begins is not activated.
