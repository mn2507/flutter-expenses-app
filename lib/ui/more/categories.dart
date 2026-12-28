import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../data/models.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

Future<void> openCategoryForm(BuildContext context, {Category? existing, CategoryKind? kind, String? parentId}) =>
    openModal<void>(
      context,
      CategoryForm(existing: existing, kind: kind ?? CategoryKind.expense, parentId: parentId),
      maxWidth: 480,
    );

/// Expense and income categories with their subcategories.
class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(categoriesProvider);
    return DefaultTabController(
      length: 2,
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: const Text('Categories'),
            bottom: const TabBar(
              tabs: [
                Tab(text: 'Expenses'),
                Tab(text: 'Income'),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'categories-add',
            onPressed: () =>
                openCategoryForm(context, kind: CategoryKind.values[DefaultTabController.of(context).index]),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add category'),
          ),
          body: TabBarView(
            children: [for (final kind in CategoryKind.values) _CategoryList(kind: kind, all: all)],
          ),
        ),
      ),
    );
  }
}

class _CategoryList extends StatelessWidget {
  const _CategoryList({required this.kind, required this.all});

  final CategoryKind kind;
  final List<Category> all;

  @override
  Widget build(BuildContext context) {
    int byOrder(Category a, Category b) {
      if (a.archived != b.archived) return a.archived ? 1 : -1;
      final c = a.order.compareTo(b.order);
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    }

    final parents = [
      for (final c in all)
        if (c.kind == kind && c.parentId == null) c,
    ]..sort(byOrder);
    final muted = context.scheme.onSurfaceVariant;

    Widget tile(Category c, {bool child = false}) => Opacity(
      opacity: c.archived ? 0.5 : 1,
      child: ListTile(
        contentPadding: EdgeInsets.only(left: child ? 44 : 8, right: 4),
        leading: CategoryBadge(c, size: child ? 36 : 44),
        title: Text(c.name, style: TextStyle(fontWeight: child ? FontWeight.w500 : FontWeight.w600)),
        subtitle: c.archived ? const Text('Archived') : null,
        trailing: child
            ? null
            : IconButton(
                tooltip: 'Add subcategory',
                icon: Icon(Icons.add_rounded, color: muted),
                onPressed: () => openCategoryForm(context, kind: kind, parentId: c.id),
              ),
        onTap: () => openCategoryForm(context, existing: c),
      ),
    );

    return ContentWidth(
      child: ListView(
        padding: EdgeInsets.fromLTRB(8, 8, 8, bottomInset(context)),
        children: [
          for (final p in parents) ...[
            tile(p),
            for (final c in [
              for (final c in all)
                if (c.parentId == p.id) c,
            ]..sort(byOrder))
              tile(c, child: true),
          ],
        ],
      ),
    );
  }
}

class CategoryForm extends ConsumerStatefulWidget {
  const CategoryForm({super.key, this.existing, required this.kind, this.parentId});

  final Category? existing;
  final CategoryKind kind;
  final String? parentId;

  @override
  ConsumerState<CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends ConsumerState<CategoryForm> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late String _icon;
  late Color _color;
  late String? _parentId = widget.existing?.parentId ?? widget.parentId;
  late bool _archived = widget.existing?.archived ?? false;

  CategoryKind get _kind => widget.existing?.kind ?? widget.kind;

  @override
  void initState() {
    super.initState();
    final parent = ref.read(categoryMapProvider)[_parentId];
    _icon = widget.existing?.icon ?? parent?.icon ?? 'other';
    _color = Color(widget.existing?.color ?? parent?.color ?? argb(appPalette[12]));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      toast('Give the category a name.');
      return;
    }
    final old = widget.existing;
    await ref
        .read(categoriesProvider.notifier)
        .upsert(
          Category(
            id: old?.id ?? newId(),
            name: name,
            kind: _kind,
            icon: _icon,
            color: argb(_color),
            parentId: _parentId,
            archived: _archived,
            order: old?.order ?? ref.read(categoriesProvider).length,
          ),
        );
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final c = widget.existing!;
    final used = ref.read(transactionsProvider).where((t) => t.categoryId == c.id).length;
    final ok = await confirm(
      context,
      title: 'Delete "${c.name}"?',
      message: [
        if (used > 0) '$used transactions become uncategorized.',
        'Its subcategories are deleted too.',
      ].join(' '),
    );
    if (!ok) return;
    await ref.read(actionsProvider).deleteCategory(c);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final old = widget.existing;
    final all = ref.watch(categoriesProvider);
    final hasChildren = old != null && all.any((c) => c.parentId == old.id);
    final parents = [
      for (final c in all)
        if (c.kind == _kind && c.parentId == null && c.id != old?.id && !c.archived) c,
    ]..sort((a, b) => a.order.compareTo(b.order));

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(old == null ? 'New ${_kind.name} category' : 'Edit category'),
        actions: [
          if (old != null)
            IconButton(tooltip: 'Delete category', icon: const Icon(Icons.delete_outline_rounded), onPressed: _delete),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(onPressed: _save, child: const Text('Save')),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                GestureDetector(
                  onTap: () async {
                    final icon = await pickIcon(context, selected: _icon, color: _color);
                    if (icon != null) setState(() => _icon = icon);
                  },
                  child: IconBadge(icon: iconFor(_icon), color: _color, size: 60),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: TextField(
                    controller: _name,
                    autofocus: old == null,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Name'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Tap the icon to change it.',
              style: context.text.bodySmall?.copyWith(color: context.scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            Text('Color', style: context.text.labelLarge),
            const SizedBox(height: 10),
            ColorSwatches(selected: _color, onChanged: (c) => setState(() => _color = c)),
            if (!hasChildren) ...[
              const SizedBox(height: 20),
              Text('Inside', style: context.text.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Top level'),
                    selected: _parentId == null,
                    onSelected: (_) => setState(() => _parentId = null),
                  ),
                  for (final p in parents)
                    ChoiceChip(
                      avatar: Icon(iconFor(p.icon), size: 18, color: Color(p.color)),
                      label: Text(p.name),
                      selected: _parentId == p.id,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _parentId = p.id),
                    ),
                ],
              ),
            ],
            if (old != null) ...[
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Archived'),
                subtitle: const Text('Hidden when adding transactions. History is kept.'),
                value: _archived,
                onChanged: (v) => setState(() => _archived = v),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
