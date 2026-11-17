/// Oho API v1. No engine-specific JavaScript APIs are part of the contract.
const sourceBootstrap = r'''
(() => {
  'use strict';
  const bridge = globalThis.__ohoHost;
  delete globalThis.__ohoHost;
  let plugin;
  let loading = true;
  const diagnosticOrigins = new WeakMap();
  const diagnosticCalls = new WeakMap();
  const diagnosticIdentities = new WeakMap();
  class SourceError extends Error {
    constructor(code, message) { super(message); this.name = 'SourceError'; this.code = code; }
  }
  async function host(method, args = {}, context) {
    if (loading) throw new SourceError('notReady', 'Host calls are not allowed at module scope');
    const response = await bridge(method, args, context ? diagnosticCalls.get(context) : null);
    if (!response.ok) {
      const error = new SourceError(response.error.code, response.error.message);
      if (typeof response.error.diagnosticOperation === 'string') {
        diagnosticOrigins.set(error, response.error.diagnosticOperation);
      }
      throw error;
    }
    return response.value;
  }
  const store = namespace => Object.freeze({
    get: key => host('store.get', {namespace, key}),
    set: (key, value) => host('store.set', {namespace, key, value}),
    remove: key => host('store.remove', {namespace, key}),
  });
  Object.defineProperty(globalThis, 'oho', {value: Object.freeze({
    apiVersion: 1,
    Error: SourceError,
    http: Object.freeze({request: (request, context) => host('http.request', request, context)}),
    html: Object.freeze({select: (html, selector) => host('html.select', {html, selector})}),
    settings: Object.freeze({get: key => host('settings.get', {key})}),
    storage: store('state'),
    secrets: store('secret'),
    cookies: Object.freeze({
      get: url => host('cookies.get', {url}),
      set: (url, cookies) => host('cookies.set', {url, cookies}),
      clear: () => host('cookies.clear'),
    }),
    webview: Object.freeze({open: options => host('webview.open', options)}),
    crypto: Object.freeze({
      md5: bytes => host('crypto.md5', {bytes}),
      sha256: bytes => host('crypto.sha256', {bytes}),
      hmacSha256: options => host('crypto.hmacSha256', options),
      aesEcbDecrypt: options => host('crypto.aesEcbDecrypt', options),
      encode: (text, encoding = 'utf8') => host('crypto.encode', {text, encoding}),
      decode: (bytes, encoding = 'utf8') => host('crypto.decode', {bytes, encoding}),
    }),
    image: Object.freeze({
      info: bytes => host('image.info', {bytes}),
      compose: options => host('image.compose', options),
    }),
    log: (message, context, fields = {}) => {
      const {related, ...data} = fields;
      if (related) {
        const identity = diagnosticIdentities.get(related);
        if (identity) {
          data.relatedOperation = identity.operation;
          data.relatedSession = identity.session;
        } else data.relatedUnavailable = true;
      }
      return host('log', {message: String(message), fields: data}, context);
    },
  }), writable: false, configurable: false});
  globalThis.defineSource = value => {
    if (plugin) throw new SourceError('invalidPlugin', 'Call defineSource exactly once');
    if (!value || typeof value !== 'object') throw new SourceError('invalidPlugin', 'Expected source object');
    plugin = value;
  };
  globalThis.__ohoLoad = () => {
    if (!plugin) throw new SourceError('invalidPlugin', 'Missing defineSource');
    const readingMode = plugin.readingMode === undefined ? 'chapters' : plugin.readingMode;
    if (!['chapters', 'gallery'].includes(readingMode)) throw new SourceError('invalidPlugin', 'Invalid readingMode');
    if (plugin.getChapters !== undefined) throw new SourceError('invalidPlugin', 'Return the complete chapters in getComic instead of getChapters');
    const required = ['getComic', 'resolveImage', ...(readingMode === 'gallery' ? ['getGallery'] : ['getChapter'])];
    const optional = ['getRecommendations', 'getChapter', 'getGallery', 'getThumbnails', 'onImageError', 'getHome', 'getListFilters', 'getComments', 'getCommentReplies', 'setLike', 'resolveInput', 'formatTagQuery', 'getFavoriteStates', 'setFavorite', 'resolveCover', 'transformImage', 'search', 'getList', 'getCategories', 'getFavoriteFolders', 'getFavoriteComics', 'createFavoriteFolder', 'renameFavoriteFolder', 'deleteFavoriteFolder', 'addFavorite', 'removeFavorite', 'removeFavoriteRecords', 'getSettings', 'onAction', 'onSettingChanged'];
    for (const name of required) {
      if (typeof plugin[name] !== 'function') throw new SourceError('invalidPlugin', 'Missing ' + name);
    }
    for (const name of optional) {
      if (plugin[name] !== undefined && typeof plugin[name] !== 'function') {
        throw new SourceError('invalidPlugin', name + ' must be a function');
      }
    }
    const methods = [...new Set([...required, ...optional])].filter(name => typeof plugin[name] === 'function');
    const description = JSON.parse(JSON.stringify({
      methods,
      display: plugin.display,
      readingMode,
      ...(plugin.pagination !== undefined ? {pagination: plugin.pagination} : {}),
      ...(plugin.tagSystem !== undefined ? {tagSystem: plugin.tagSystem} : {}),
      ...(plugin.filterScope !== undefined ? {filterScope: plugin.filterScope} : {}),
      settings: plugin.settings || [],
      explore: plugin.explore || [],
      searchFilters: plugin.searchFilters || [],
      listFilters: plugin.listFilters || [],
      ...(plugin.favorites ? {favorites: plugin.favorites} : {}),
    }));
    delete globalThis.defineSource;
    loading = false;
    return description;
  };
  globalThis.__ohoInvoke = async (method, args, invocation, diagnostic) => {
    const context = Object.freeze({});
    diagnosticCalls.set(context, invocation);
    if (diagnostic) diagnosticIdentities.set(context, diagnostic);
    try {
      if (typeof plugin[method] !== 'function') throw new SourceError('unsupported', 'Unsupported method: ' + method);
      const value = await plugin[method](args, context);
      return {ok: true, value: value === undefined ? null : value};
    } catch (error) {
      return {ok: false, error: {
        code: typeof error.code === 'string' ? error.code : 'scriptError',
        message: String(error.message || error), stack: String(error.stack || ''),
        ...(diagnosticOrigins.has(error) ? {diagnosticOperation: diagnosticOrigins.get(error)} : {}),
      }};
    }
  };
})();
''';
