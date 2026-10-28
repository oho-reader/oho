/// App-owned protocol fixture, intentionally independent of the developer template.
const sourceFixture = r'''
/* @oho-source
{
  "id": "example.demo",
  "name": "Demo source",
  "version": "0.1.0",
  "apiVersion": 1
}
*/
const settings = [
  {key: 'cdn', type: 'dropdown', label: 'Image CDN', default: 'https://example.org',
   options: [{value: 'https://example.org', label: 'Default'},
             {value: 'https://cdn.example.org', label: 'Alternative'}]},
  {key: 'highQuality', type: 'switch', label: 'High quality', default: true},
  {key: 'token', type: 'textfield', label: 'Access token', secret: true},
  {key: 'test', type: 'button', label: 'Test plugin'},
];
const comic = {id: 'demo', title: 'Demo comic', tags: [{kind: 'author', name: 'Author'}]};
function checkComic(id) {
  if (id !== 'demo') throw new oho.Error('notFound', 'Comic not found');
}
defineSource({
  settings,
  explore: [{id: 'latest', title: 'Latest', target: {kind: 'latest'}}],
  async getComic({comicId}) {
    checkComic(comicId);
    return {...comic, description: 'Fixture', status: 'ongoing'};
  },
  async getChapters({comicId}) {
    checkComic(comicId);
    return {items: [{id: 'main', title: 'Chapter 1', order: 1}], nextCursor: null};
  },
  async getChapter({comicId, chapterId}) {
    checkComic(comicId);
    if (chapterId !== 'main') throw new oho.Error('notFound', 'Chapter not found');
    return {title: 'Chapter 1', pages: [{id: '1', path: '/demo/1.jpg'}, {id: '2', path: '/demo/2.jpg'}]};
  },
  async resolveImage({page}) {
    return {url: (await oho.settings.get('cdn')) + page.path, headers: {Referer: 'https://example.org/'}};
  },
  async search({query}) {
    return {items: query.toLowerCase().includes('demo') ? [comic] : [], nextCursor: null};
  },
  async getList() {return {items: [comic], nextCursor: null};},
  async resolveCover({url}) {return {url, headers: {Referer: 'https://example.org/'}};},
  async getSettings() {
    return [...settings, {key: 'result', type: 'text', label: 'Test runs', value: String((await oho.storage.get('testCount')) || 0)}];
  },
  async onAction({key}) {
    if (key !== 'test') throw new oho.Error('unsupported', 'Unknown action');
    await oho.storage.set('testCount', ((await oho.storage.get('testCount')) || 0) + 1);
    return {message: 'Plugin is working'};
  },
  async onSettingChanged() {},
});
''';
