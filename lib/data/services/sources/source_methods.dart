/// Canonical descriptor for all supported source contract methods.
enum SourceMethod {
  getHome('Load home'),
  getSearchFilters('Load search filters', routine: true),
  getListFilters('Load filters', routine: true, argumentKeys: {'target'}),
  getComments('Load comments', argumentKeys: {'comicId', 'page'}),
  getCommentReplies(
    'Load replies',
    argumentKeys: {'comicId', 'commentId', 'page'},
  ),
  setLike('Update comic like', argumentKeys: {'comicId', 'isLiked'}),
  resolveInput('Resolve input', argumentKeys: {'input'}),
  formatTagQuery('Format tag query', argumentKeys: {'namespace', 'name'}),
  getFavoriteStates('Load favorite status', argumentKeys: {'comicIds'}),
  setFavorite('Update favorite', argumentKeys: {'comicId', 'folderId'}),
  getComic('Load comic details', argumentKeys: {'comicId'}),
  getRecommendations('Load recommendations', argumentKeys: {'comicId'}),
  getChapter('Load chapter', argumentKeys: {'comicId', 'chapterId'}),
  getGallery('Load gallery', argumentKeys: {'comicId'}),
  getThumbnails(
    'Load thumbnails',
    routine: true,
    argumentKeys: {'comicId', ..._pagination},
  ),
  onImageError(
    'Recover image',
    routine: true,
    argumentKeys: {..._image, 'attempt'},
  ),
  resolveImage('Resolve image', routine: true, argumentKeys: _image),
  resolveCover('Resolve cover', routine: true, argumentKeys: {'url'}),
  transformImage('Transform image', routine: true),
  search('Search comics', argumentKeys: {'query', 'filters', ..._pagination}),
  getList(
    'Load comic list',
    argumentKeys: {'target', 'filters', ..._pagination},
  ),
  getCategories('Load categories'),
  getFavoriteFolders('Load folders'),
  getFavoriteComics(
    'Load favorites',
    argumentKeys: {'folderId', ..._pagination},
  ),
  createFavoriteFolder('Create folder', argumentKeys: {'name'}),
  renameFavoriteFolder('Rename folder', argumentKeys: {'folderId', 'name'}),
  deleteFavoriteFolder('Delete folder', argumentKeys: {'folderId'}),
  addFavorite('Add favorite', argumentKeys: {'comicIds', 'folderId'}),
  removeFavorite('Remove favorite', argumentKeys: {'comicIds', 'folderId'}),
  removeFavoriteRecords(
    'Remove favorites',
    argumentKeys: {'favoriteIds', 'folderId'},
  ),
  getSettings('Load source settings', routine: true),
  onAction('Run source action', argumentKeys: {'key'}),
  onSettingChanged('Update source setting', argumentKeys: {'key'});

  const SourceMethod(
    this.label, {
    this.routine = false,
    this.argumentKeys = const {},
  });

  static const _pagination = {'page', 'cursor', 'seek'};
  static const _image = {'comicId', 'chapterId', 'pageIndex'};

  final String label;
  final bool routine;
  final Set<String> argumentKeys;

  static final Map<String, SourceMethod> _byName = values.asNameMap();
  static final Set<String> names = Set.unmodifiable(_byName.keys);

  static SourceMethod? tryByName(String? name) =>
      name == null ? null : _byName[name];
}
