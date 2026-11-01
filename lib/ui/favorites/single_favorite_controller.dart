import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../models/favorites/favorites.dart';
import '../../services/favorites/network_favorites.dart';
import '../../models/sources/api.dart';

enum FavoriteWriteStatus { success, failed, unknown }

class FavoriteWriteResult {
  const FavoriteWriteResult(this.status, this.message);
  final FavoriteWriteStatus status;
  final String message;
}

/// Receipts are scoped to (desired folder, comic), not inferred memberships.
/// Unknown outcomes cannot be resubmitted in this session until reads prove success.
class SingleFavoriteController extends ChangeNotifier {
  SingleFavoriteController(this.service, this.items, {required this.canRemove});
  final NetworkFavorites service;
  final List<FavoriteItem> items;
  bool canRemove;
  final states = <String, NetworkFavoriteState>{};
  final results = <(String?, String), FavoriteWriteResult>{};
  bool loading = false;
  bool writing = false;
  String? error;
  int writeVersion = 0;
  bool _disposed = false;
  bool get busy => loading || writing;
  void _publish() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    if (busy || _disposed) return;
    loading = true;
    _publish();
    await _read();
    loading = false;
    _publish();
  }

  Future<void> _read() async {
    states.clear();
    error = null;
    final ids = items.map((item) => item.identity.id).toSet().toList();
    for (var start = 0; start < ids.length; start += 200) {
      try {
        final values = await service.states(
          ids.sublist(start, math.min(start + 200, ids.length)),
        );
        if (_disposed) return;
        for (final value in values) {
          states[value.comicId] = value;
        }
      } catch (failure) {
        if (_disposed) return;
        error = '无法读取网络收藏状态：$failure';
      }
    }
    for (final entry in results.entries.toList()) {
      final (folder, id) = entry.key;
      final state = states[id];
      if (entry.value.status == FavoriteWriteStatus.success) {
        if ((folder == null && state?.isFavorited == true) ||
            (folder != null && state?.isFavorited == false) ||
            (folder != null &&
                state?.folderIds != null &&
                !state!.folderIds!.contains(folder))) {
          results.remove(entry.key);
        }
        continue;
      }
      if (entry.value.status != FavoriteWriteStatus.unknown) continue;
      final confirmed = folder == null
          ? state?.isFavorited == false
          : state?.isFavorited == true &&
                state?.folderIds?.contains(folder) == true;
      if (confirmed) {
        _acknowledge(entry.key, '已核对：操作已完成');
        writeVersion++;
      }
    }
  }

  bool canWrite(String? folderId) =>
      !busy &&
      (folderId != null || canRemove) &&
      items.any((item) {
        final id = item.identity.id;
        final status = states[id]?.isFavorited;
        final receipt = results[(folderId, id)]?.status;
        return status != null &&
            (folderId != null || status) &&
            receipt != FavoriteWriteStatus.success &&
            receipt != FavoriteWriteStatus.unknown;
      });

  Future<void> submit({NetworkFavoriteFolder? folder}) async {
    if (!canWrite(folder?.id) || _disposed) return;
    writing = true;
    error = null;
    _publish();
    var attempted = false;
    try {
      for (final item in items) {
        if (_disposed) return;
        final id = item.identity.id;
        final key = (folder?.id, id);
        final previous = results[key]?.status;
        if (previous == FavoriteWriteStatus.success ||
            previous == FavoriteWriteStatus.unknown) {
          continue;
        }
        final status = states[id]?.isFavorited;
        if (status == null) {
          results[key] = const FavoriteWriteResult(
            FavoriteWriteStatus.failed,
            '状态未知，未写入，请重试读取状态',
          );
          continue;
        }
        if (folder == null && !status) {
          _acknowledge(key, '未收藏，无需取消');
          continue;
        }
        attempted = true;
        try {
          await service.set(id, folder: folder);
          _acknowledge(
            key,
            folder == null ? '已确认取消网络收藏' : '已确认保存到“${folder.name}”',
          );
        } catch (failure) {
          final uncertain =
              failure is! SourceException ||
              {
                'outcomeUnknown',
                'timeout',
                'networkError',
                'runtimeClosed',
                'cancelled',
              }.contains(failure.code);
          results[key] = FavoriteWriteResult(
            uncertain
                ? FavoriteWriteStatus.unknown
                : FavoriteWriteStatus.failed,
            uncertain ? '结果未知，需核对；不会自动重试：$failure' : '操作失败：$failure',
          );
        }
        _publish();
      }
      await _read();
    } finally {
      if (attempted) writeVersion++;
      writing = false;
      _publish();
    }
  }

  void _acknowledge((String?, String) key, String message) {
    results.removeWhere(
      (other, result) =>
          other.$2 == key.$2 &&
          other != key &&
          result.status == FavoriteWriteStatus.success,
    );
    results[key] = FavoriteWriteResult(FavoriteWriteStatus.success, message);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
