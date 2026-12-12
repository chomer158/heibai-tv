import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../app_scope.dart';
import 'focus_ring.dart';
import 'translated_text.dart';

class ChoiceOption<T> {
  const ChoiceOption(this.value, this.label, {this.translate});
  final T value;
  final String label;
  final String? translate;
}

/// 一组带标题的选项；用于把站源按类型分开显示。
class ChoiceSection<T> {
  const ChoiceSection(this.label, this.options);
  final String label;
  final List<ChoiceOption<T>> options;
}

class ChoiceGrid {
  const ChoiceGrid({
    required this.phone,
    required this.wide,
    required this.television,
    required this.wideWidth,
    required this.televisionWidth,
  });
  final int phone;
  final int wide;
  final int television;
  final double wideWidth;
  final double televisionWidth;

  static const sources = ChoiceGrid(
    phone: 3,
    wide: 3,
    television: 2,
    wideWidth: 420,
    televisionWidth: 400,
  );
  static const categories = ChoiceGrid(
    phone: 4,
    wide: 5,
    television: 4,
    wideWidth: 520,
    televisionWidth: 440,
  );
}

typedef ChoiceAction = ({String label, IconData icon, VoidCallback onPressed});

Future<T?> showChoicePanel<T>({
  required BuildContext context,
  required String title,
  required List<ChoiceOption<T>> options,
  required T? selected,
  required ChoiceGrid grid,
  ChoiceAction? action,
  List<ChoiceSection<T>>? sections,
  bool searchable = false,
  ChoiceOption<T>? pinned,
  String? pinnedLabel,
}) {
  final form = AppScope.formFactorOf(context);
  final twoLine = options.any((option) => option.translate != null);
  final columns = switch (form) {
    FormFactor.phone => grid.phone,
    FormFactor.pad || FormFactor.window => grid.wide,
    FormFactor.television => grid.television,
  };
  Widget panel(BuildContext context) => _ChoicePanel<T>(
    form: form,
    title: title,
    options: options,
    selected: selected,
    twoLine: twoLine,
    columns: twoLine ? math.max(2, columns - 1) : columns,
    action: action,
    sections: sections,
    searchable: searchable,
    pinned: pinned,
    pinnedLabel: pinnedLabel,
  );
  switch (form) {
    case FormFactor.phone:
      return showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        constraints: const BoxConstraints(maxHeight: 640),
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
        builder: panel,
      );
    case FormFactor.pad || FormFactor.window:
      return showAnchoredPanel<T>(
        context: context,
        width: grid.wideWidth,
        builder: panel,
      );
    case FormFactor.television:
      return showGeneralDialog<T>(
        context: context,
        barrierDismissible: true,
        barrierLabel: MaterialLocalizations.of(
          context,
        ).modalBarrierDismissLabel,
        barrierColor: Colors.black54,
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (context, _, _) => Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            elevation: 8,
            child: SizedBox(
              width: grid.televisionWidth,
              height: double.infinity,
              child: panel(context),
            ),
          ),
        ),
        transitionBuilder: (_, animation, _, child) => SlideTransition(
          position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          ),
          child: child,
        ),
      );
  }
}

Future<T?> showAnchoredPanel<T>({
  required BuildContext context,
  required double width,
  required WidgetBuilder builder,
  ThemeData? theme,
}) {
  final navigator = Navigator.of(context);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  final anchor = context.findRenderObject()! as RenderBox;
  return navigator.push(
    _AnchoredRoute<T>(
      anchor:
          anchor.localToGlobal(Offset.zero, ancestor: overlay) & anchor.size,
      width: width,
      builder: builder,
      theme: theme,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    ),
  );
}

class _ChoicePanel<T> extends StatefulWidget {
  const _ChoicePanel({
    required this.form,
    required this.title,
    required this.options,
    required this.selected,
    required this.twoLine,
    required this.columns,
    required this.action,
    this.sections,
    this.searchable = false,
    this.pinned,
    this.pinnedLabel,
  });
  final FormFactor form;
  final String title;
  final List<ChoiceOption<T>> options;
  final T? selected;
  final bool twoLine;
  final int columns;
  final ChoiceAction? action;
  final List<ChoiceSection<T>>? sections;
  final bool searchable;
  final ChoiceOption<T>? pinned;
  final String? pinnedLabel;

  @override
  State<_ChoicePanel<T>> createState() => _ChoicePanelState<T>();
}

class _ChoicePanelState<T> extends State<_ChoicePanel<T>> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<ChoiceSection<T>> _visibleSections() {
    final all = widget.sections ?? [ChoiceSection<T>('', widget.options)];
    final query = _query.trim().toLowerCase();
    final out = <ChoiceSection<T>>[];
    for (final section in all) {
      final options = query.isEmpty
          ? section.options
          : [
              for (final option in section.options)
                if (option.label.toLowerCase().contains(query)) option,
            ];
      if (options.isEmpty) continue;
      out.add(ChoiceSection<T>(section.label, options));
    }
    return out;
  }

  Widget _sectionedGrid(
    BuildContext context,
    List<ChoiceSection<T>> sections,
  ) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final television = widget.form == FormFactor.television;
    final spacing = television ? 12.0 : 8.0;
    final extent = switch ((widget.form, widget.twoLine)) {
      (FormFactor.phone, false) => 44.0,
      (FormFactor.phone, true) => 58.0,
      (FormFactor.pad || FormFactor.window, false) => 36.0,
      (FormFactor.pad || FormFactor.window, true) => 50.0,
      (FormFactor.television, false) => 48.0,
      (FormFactor.television, true) => 64.0,
    };
    return CustomScrollView(
      shrinkWrap: true,
      slivers: [
        for (final section in sections) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 8),
              child: Row(
                children: [
                  Text(
                    section.label,
                    style: text.titleSmall?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    tr('{0} 个', [section.options.length]),
                    style: text.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Divider(
                      height: 1,
                      color: colors.outlineVariant.withValues(alpha: .5),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            sliver: SliverGrid.builder(
              itemCount: section.options.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: widget.columns,
                mainAxisSpacing: spacing,
                crossAxisSpacing: spacing,
                mainAxisExtent: extent,
              ),
              itemBuilder: (context, index) => _ChoiceCell<T>(
                option: section.options[index],
                selected: section.options[index].value == widget.selected,
                form: widget.form,
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final television = widget.form == FormFactor.television;
    final spacing = television ? 12.0 : 8.0;
    final filtered = _visibleSections();
    final sections = [
      if (widget.pinned != null && _query.trim().isEmpty)
        ChoiceSection<T>(widget.pinnedLabel ?? tr('正在使用'), [
          widget.pinned!,
        ]),
      ...filtered,
    ];
    final header = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                style: (television ? text.headlineSmall : text.titleLarge)
                    ?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize:
                          television || widget.form == FormFactor.phone
                          ? null
                          : 17,
                    ),
              ),
              Text(
                tr('{0} 个', [widget.options.length]),
                style: (television ? text.bodyMedium : text.bodySmall)
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
        if (widget.form == FormFactor.phone)
          IconButton(
            tooltip: tr('关闭'),
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded),
          ),
      ],
    );
    return Padding(
      padding: switch (widget.form) {
        FormFactor.phone => const EdgeInsets.fromLTRB(16, 0, 4, 20),
        FormFactor.pad ||
        FormFactor.window => const EdgeInsets.fromLTRB(16, 12, 16, 12),
        FormFactor.television => const EdgeInsets.fromLTRB(32, 36, 48, 32),
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          if (widget.searchable) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TextField(
                controller: _search,
                onChanged: (value) => setState(() => _query = value),
                textInputAction: TextInputAction.search,
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  hintText: tr('搜索站源'),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
          SizedBox(height: television ? 20 : 12),
          Flexible(
            child: Padding(
              padding: EdgeInsets.only(
                right: widget.form == FormFactor.phone ? 12 : 0,
              ),
              child: widget.sections != null
                  ? sections.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              tr('没有找到'),
                              style: text.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          )
                        : _sectionedGrid(context, sections)
                  : GridView.builder(
                      shrinkWrap: true,
                      padding: EdgeInsets.all(television ? 12 : 6),
                      itemCount: widget.options.length,
                      gridDelegate:
                          SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: widget.columns,
                            mainAxisSpacing: spacing,
                            crossAxisSpacing: spacing,
                            mainAxisExtent: switch ((
                              widget.form,
                              widget.twoLine,
                            )) {
                              (FormFactor.phone, false) => 44,
                              (FormFactor.phone, true) => 58,
                              (
                                FormFactor.pad || FormFactor.window,
                                false,
                              ) => 36,
                              (
                                FormFactor.pad || FormFactor.window,
                                true,
                              ) => 50,
                              (FormFactor.television, false) => 48,
                              (FormFactor.television, true) => 64,
                            },
                          ),
                      itemBuilder: (context, index) => _ChoiceCell<T>(
                        option: widget.options[index],
                        selected:
                            widget.options[index].value == widget.selected,
                        form: widget.form,
                      ),
                    ),
            ),
          ),
          if (widget.action case final action?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FocusRing(
                radius: 999,
                child: TextButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    action.onPressed();
                  },
                  icon: Icon(action.icon),
                  label: Text(action.label),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ChoiceCell<T> extends StatelessWidget {
  const _ChoiceCell({
    required this.option,
    required this.selected,
    required this.form,
  });
  final ChoiceOption<T> option;
  final bool selected;
  final FormFactor form;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = switch (form) {
      FormFactor.phone => 12.0,
      FormFactor.pad || FormFactor.window => 10.0,
      FormFactor.television => 14.0,
    };
    return FocusRing(
      radius: radius,
      child: Material(
        color: selected ? colors.secondaryContainer : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: selected
              ? BorderSide.none
              : BorderSide(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          autofocus: selected,
          focusColor: Colors.transparent,
          onTap: () => Navigator.pop(context, option.value),
          child: Semantics(
            selected: selected,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      option.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: form == FormFactor.television ? 15 : 14,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: selected
                            ? colors.onSecondaryContainer
                            : colors.onSurface,
                      ),
                    ),
                    if (option.translate case final source?)
                      TranslatedText(
                        source,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: form == FormFactor.television ? 13 : 11,
                          color: selected
                              ? colors.onSecondaryContainer
                              : colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AnchoredRoute<T> extends PopupRoute<T> {
  _AnchoredRoute({
    required this.anchor,
    required this.width,
    required this.builder,
    this.theme,
    required this.barrierLabel,
  });
  final Rect anchor;
  final double width;
  final WidgetBuilder builder;
  final ThemeData? theme;
  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 150);

  @override
  Widget buildPage(BuildContext context, _, _) {
    final activeTheme = theme ?? Theme.of(context);
    final colors = activeTheme.colorScheme;
    final panel = Material(
      color: colors.surfaceContainerHigh,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Builder(builder: builder),
    );
    return CustomSingleChildLayout(
      delegate: _AnchoredLayout(anchor, width),
      child: theme != null ? Theme(data: activeTheme, child: panel) : panel,
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    _,
    Widget child,
  ) => FadeTransition(
    opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
    child: child,
  );
}

class _AnchoredLayout extends SingleChildLayoutDelegate {
  const _AnchoredLayout(this.anchor, this.width);
  final Rect anchor;
  final double width;
  static const _margin = 16.0;
  static const _gap = 6.0;

  bool _placeAbove(double maxHeight) {
    final below = maxHeight - anchor.bottom - _gap - _margin;
    final above = anchor.top - _gap - _margin;
    return below < 220 && above > below;
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxWidth = math.min(width, constraints.maxWidth - _margin * 2);
    final above = _placeAbove(constraints.maxHeight);
    final available = above
        ? anchor.top - _gap - _margin
        : constraints.maxHeight - anchor.bottom - _gap - _margin;
    return BoxConstraints(
      maxWidth: maxWidth,
      minWidth: maxWidth,
      maxHeight: math.max(0, available),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final x = (anchor.right - childSize.width).clamp(
      _margin,
      math.max(_margin, size.width - childSize.width - _margin),
    );
    final y = _placeAbove(size.height)
        ? math.max(_margin, anchor.top - _gap - childSize.height)
        : anchor.bottom + _gap;
    return Offset(x.toDouble(), y.toDouble());
  }

  @override
  bool shouldRelayout(_AnchoredLayout oldDelegate) =>
      anchor != oldDelegate.anchor || width != oldDelegate.width;
}
