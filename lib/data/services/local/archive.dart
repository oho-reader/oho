/// Shared input and output limits for portable comic containers.
class ArchiveImporter {
  ArchiveImporter._();
  static const supportedExtensions = ['zip', 'cbz', 'rar', 'cbr', '7z', 'cb7'];
  static const maxPages = 10000;
  static const maxImageBytes = 64 * 1024 * 1024;
  static const maxExtractedBytes = 2 * 1024 * 1024 * 1024;
  static const imageExtensions = {
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.gif',
    '.bmp',
    '.avif',
    '.jxl',
  };
}
