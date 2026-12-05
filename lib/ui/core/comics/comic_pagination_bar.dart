import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/ui/core/comics/comic_pagination_view_model.dart';
import 'package:oho/ui/core/comics/comic_seek_dialog.dart';
import 'package:oho/ui/core/feedback/text_input_dialog.dart';

/// Shared list navigation, hidden while loading, with page-number validation.
class ComicPaginationBar extends StatefulWidget {
  const ComicPaginationBar({
    super.key,
    required this.state,
    required this.onPrevious,
    required this.onNext,
    required this.onJump,
    this.onSeek,
  });

  final ComicPaginationState state;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final ValueChanged<int> onJump;
  final ValueChanged<ComicSeekRequest>? onSeek;

  @override
  State<ComicPaginationBar> createState() => _ComicPaginationBarState();
}

class _ComicPaginationBarState extends State<ComicPaginationBar> {
  Future<void> _jump() async {
    final snapshot = widget.state;
    if (snapshot.isCursor) {
      final current = snapshot.current;
      if (current?.seek == null ||
          current?.position == null ||
          widget.onSeek == null) {
        return;
      }
      final request = await showDialog<ComicSeekRequest>(
        context: context,
        builder: (_) => ComicSeekDialog(
          anchor: current!.position!,
          capabilities: current.seek!,
        ),
      );
      if (!mounted || request == null || !identical(widget.state, snapshot)) {
        return;
      }
      widget.onSeek!(request);
      return;
    }
    final totalPages = snapshot.totalPages;
    final page = await showTextInputDialog<int>(
      context,
      title: '跳转到指定页',
      initialValue: '${snapshot.index + 1}',
      labelText: '目标页数',
      helperText: totalPages == null ? null : '共$totalPages页',
      keyboardType: TextInputType.number,
      selectAll: true,
      validator: (value) {
        final text = value.trim();
        final page = RegExp(r'^[0-9]+$').hasMatch(text)
            ? int.tryParse(text)
            : null;
        if (page == null ||
            page < 1 ||
            (totalPages != null && page > totalPages)) {
          return '无效的页码';
        }
        return null;
      },
      parse: (value) => int.parse(value.trim()),
    );
    // A source/query change while the dialog was open invalidates its range.
    if (!mounted || page == null || !identical(widget.state, snapshot)) return;
    widget.onJump(page);
  }

  @override
  Widget build(BuildContext context) {
    final onSeekUnavailable = widget.onSeek == null;
    final state = widget.state;
    if (state.loading || state.singlePage) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final navigationStyle = FilledButton.styleFrom(
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      shape: const StadiumBorder(),
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: FilledButton(
                style: navigationStyle,
                onPressed: state.canPrevious ? widget.onPrevious : null,
                child: const Text('上一页'),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 4,
              child: TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  backgroundColor: colors.surfaceContainerHigh,
                  foregroundColor: colors.onSurface,
                  disabledForegroundColor: state.isCursor
                      ? colors.onSurface
                      : null,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed:
                    (state.isCursor &&
                            (state.current?.seek == null ||
                                onSeekUnavailable)) ||
                        state.loading ||
                        (state.current == null && state.error == null)
                    ? null
                    : _jump,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    state.isCursor && state.current?.seek != null
                        ? '跳转'
                        : '第${state.index + 1}${state.totalPages == null ? '' : '/${state.totalPages}'}页',
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 3,
              child: FilledButton(
                style: navigationStyle,
                onPressed: state.canNext ? widget.onNext : null,
                child: const Text('下一页'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
