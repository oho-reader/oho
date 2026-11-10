# Reader lifecycle

The reader separates chapter image ownership from page widget lifetimes. It also waits for route removal before completing final progress writes. A page can leave the viewport without ending the chapter, and a route can return a result before its widgets finish disposal.

## Chapter images belong to the ViewModel

`_ReaderPageState` in `lib/ui/reader/page.dart` creates and retains a `ReaderViewModel`. The ViewModel creates a `ChapterImageCache` in `_startCache` in `lib/ui/reader/view_model.dart`.

The reading surface passes that cache through `ReaderViewport` to `PageImage`. Page widgets request loads and render cached images. They borrow the cache and do not dispose its images when they leave the viewport. Successful page images remain cached for the chapter cache's lifetime.

On a chapter change, `ReaderViewModel.update` disposes the previous cache before starting another. `ReaderViewModel.dispose` also disposes the active cache. `ChapterImageCache.dispose` releases retained decoded image handles and page slots.

This cache is distinct from the application-level `ComicCache` used for comic data. Its implementation is in `lib/ui/reader/image_cache.dart`. Decoding clones the image handle, so the chapter cache owns a handle independently of Flutter's global image cache.

## Reading sessions belong to navigation

`ReadingNavigation.open` creates a `ReadingSessionViewModel` in `lib/ui/reader/session_view_model.dart`. The route borrows it, subscribes to its state, and forwards app suspension. The route removes its listener and lifecycle observer on disposal; it does not close the model.

The model owns initial preparation, the active prepared chapter, adjacent-chapter hints, serialized chapter switching, and progress writers for every activated chapter. Concurrent switch requests are ignored. Switching flushes the outgoing chapter before preparing the next; preparation failure leaves the outgoing chapter active. Views retain navigation and user feedback.

Preparing a chapter does not save progress. The reading surface reports its initial displayed position and subsequent changes through a callback bound to that prepared chapter. Reports from an outgoing surface therefore cannot become positions in the incoming chapter.

## Progress writes can outlive a widget

`ReadingProgress` in `lib/data/repositories/reading.dart` tracks the latest pending position. The first report flushes immediately. Later reports use a 300 ms debounce, and saves are serialized.

`flush` cancels the debounce timer, queues any pending position, and waits for queued saves. Repeated flushes do not save the same pending position twice.

The route forwards app suspension to the session model, which flushes retained progress writers. The image-owning `ReaderViewModel` and `ReaderPage` only report positions; they do not flush or own the persistence protocol.

Save failures are reported once per consecutive failure streak for each writer. They do not prevent switching or closing. A successful save resets error suppression. Failed positions are not automatically retried.

## Route completion precedes the final awaited flush

`ReadingNavigation.open` in `lib/ui/navigation.dart` awaits the route push result and then closes its session model, passing `route.completed` as the removal signal. The model's close sequence is:

1. Stop accepting chapter activation and new switch requests immediately.
2. Await route removal, continuing to accept final position reports from outgoing surfaces.
3. Flush every retained progress writer and wait for queued saves.
4. Release the model's notification state.

The page exits without waiting for network preparation or slow progress saves. The returned `open` future, however, completes only after removal and final persistence attempts. Initial or switched chapters that finish preparing after closing starts are ignored; their unused writers are not retained and never report progress. Late preparation errors are also ignored.

Waiting only for the push result, or flushing only the current chapter, omits part of this sequence. Closing is idempotent and does not await unfinished chapter preparation.

## Implementation references

| Responsibility | File |
| --- | --- |
| Navigation ownership, app lifecycle forwarding and feedback | `lib/ui/navigation.dart` |
| Session preparation, switching and final progress draining | `lib/ui/reader/session_view_model.dart` |
| Reading controls and position reporting | `lib/ui/reader/page.dart` |
| Chapter cache creation, replacement, and release | `lib/ui/reader/view_model.dart` |
| Decoded image ownership | `lib/ui/reader/image_cache.dart` |
| Cache borrowing by the reading surface | `lib/ui/reader/viewport.dart`, `lib/ui/reader/page_image.dart` |
| Debounced and serialized progress saves | `lib/data/repositories/reading.dart` |

## Automated coverage

`test/ui/reader/session_view_model_test.dart` exercises the session interface with a real history repository and an in-memory database. It covers final positions, outgoing chapter saves, slow writes, suspension, save failure suppression and recovery, switch serialization, adjacent hints, retry, and late preparation results during exit.

`test/ui/reading_navigation_test.dart` covers route opening before loading, retry, late initial results, adjacent navigation, suspension forwarding and progress persistence after route exit. Reader layout and chapter-edge tests remain in `test/ui/reader/`.

These tests do not verify decoded-image ownership on a device. Device verification steps are listed in [Set up and verify development](development.md).
