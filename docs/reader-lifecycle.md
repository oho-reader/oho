# Reader lifecycle

The reader separates chapter image ownership from page widget lifetimes. It also waits for route removal before completing final progress writes. A page can leave the viewport without ending the chapter, and a route can return a result before its widgets finish disposal.

## Chapter images belong to the ViewModel

`_ReaderPageState` in `lib/ui/reader/page.dart` creates and retains a `ReaderViewModel`. The ViewModel creates a `ChapterImageCache` in `_startCache` in `lib/ui/reader/view_model.dart`.

The reading surface passes that cache through `ReaderViewport` to `PageImage`. Page widgets request loads and render cached images. They borrow the cache and do not dispose its images when they leave the viewport. Successful page images remain cached for the chapter cache's lifetime.

On a chapter change, `ReaderViewModel.update` disposes the previous cache before starting another. `ReaderViewModel.dispose` also disposes the active cache. `ChapterImageCache.dispose` releases retained decoded image handles and page slots.

This cache is distinct from the application-level `ComicCache` used for comic data. Its implementation is in `lib/ui/reader/image_cache.dart`. Decoding clones the image handle, so the chapter cache owns a handle independently of Flutter's global image cache.

## Progress writes can outlive a widget

`ReadingProgress` in `lib/data/repositories/reading.dart` tracks the latest pending position. The first report flushes immediately. Later reports use a 300 ms debounce, and saves are serialized.

`flush` cancels the debounce timer, queues any pending position, and waits for queued saves. Repeated flushes do not save the same pending position twice.

The reader flushes progress on app suspension. Chapter switching awaits the current writer's flush before preparing the next reading session.

Both `ReaderViewModel.dispose` and `_ReadingRouteState.dispose` start flushes without awaiting them. Widget disposal alone therefore does not establish that persistence has completed.

## Route completion precedes the final awaited flush

`ReadingNavigation.open` in `lib/ui/navigation.dart` retains the progress writers created for the initial chapter and any switched chapters. Its exit sequence is:

1. Await the route push result.
2. Await `route.completed`, so route removal and disposal can finish queuing the final position.
3. Await the flush of every retained progress writer.

Waiting only for the push result, or flushing only the current chapter, omits part of this sequence. The final awaited flush covers writers from the entire reading route, not just the last visible chapter.

## Implementation references

| Responsibility | File |
| --- | --- |
| Reader page and app lifecycle handling | `lib/ui/reader/page.dart` |
| Chapter cache creation, replacement, and release | `lib/ui/reader/view_model.dart` |
| Decoded image ownership | `lib/ui/reader/image_cache.dart` |
| Cache borrowing by the reading surface | `lib/ui/reader/viewport.dart`, `lib/ui/reader/page_image.dart` |
| Debounced and serialized progress saves | `lib/data/repositories/reading.dart` |
| Route completion and final awaited flushes | `lib/ui/navigation.dart` |

The current test suite has no reader-specific lifecycle tests. These details describe the implementation, not a tested guarantee against future regressions. Device verification steps are listed in [Set up and verify development](development.md).
