import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/ui/core/comics/comic_pagination_view_model.dart';
import 'package:oho/ui/core/comics/comic_seek_dialog.dart';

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
    final page = await showDialog<int>(
      context: context,
      builder: (_) => _PageDialog(
        currentPage: snapshot.index + 1,
        totalPages: snapshot.totalPages,
      ),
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

class _PageDialog extends StatefulWidget {
  const _PageDialog({required this.currentPage, required this.totalPages});
  final int currentPage;
  final int? totalPages;

  @override
  State<_PageDialog> createState() => _PageDialogState();
}

class _PageDialogState extends State<_PageDialog> {
  final _form = GlobalKey<FormState>();
  late final _input = TextEditingController(text: '${widget.currentPage}')
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: '${widget.currentPage}'.length,
    );

  void _submit() {
    if (_form.currentState!.validate()) {
      Navigator.pop(context, int.parse(_input.text.trim()));
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('跳转到指定页'),
    content: Form(
      key: _form,
      child: TextFormField(
        controller: _input,
        autofocus: true,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: '目标页数',
          helperText: widget.totalPages == null
              ? null
              : '共${widget.totalPages}页',
        ),
        validator: (value) {
          final text = value?.trim() ?? '';
          final page = RegExp(r'^[0-9]+$').hasMatch(text)
              ? int.tryParse(text)
              : null;
          if (page == null ||
              page < 1 ||
              (widget.totalPages != null && page > widget.totalPages!)) {
            return '无效的页码';
          }
          return null;
        },
        onFieldSubmitted: (_) => _submit(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      TextButton(onPressed: _submit, child: const Text('确认')),
    ],
  );
}
