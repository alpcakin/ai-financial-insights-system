import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/models/topic_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/news_provider.dart';
import '../../providers/topic_provider.dart';
import '../../widgets/layout.dart';

/// Opens the Interests screen. The feed's filters list what the user follows, so
/// the feed is read again afterwards.
Future<void> openInterests(BuildContext context, WidgetRef ref) async {
  await Navigator.push(context, MaterialPageRoute(builder: (_) => const TopicsScreen()));
  if (!context.mounted) return;
  await ref.read(newsProvider.notifier).refresh(ref.read(authProvider).token ?? '');
}

class TopicsScreen extends ConsumerStatefulWidget {
  const TopicsScreen({super.key});

  @override
  ConsumerState<TopicsScreen> createState() => _TopicsScreenState();
}

class _TopicsScreenState extends ConsumerState<TopicsScreen> {
  final Set<String> _expanded = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() => ref.read(topicProvider.notifier).load(ref.read(authProvider).token ?? '');

  void _toggle(TopicCategory category) {
    final token = ref.read(authProvider).token ?? '';
    ref.read(topicProvider.notifier).toggle(token, category);
  }

  void _toggleSector(String id) {
    setState(() => _expanded.contains(id) ? _expanded.remove(id) : _expanded.add(id));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(topicProvider);
    final count = state.followedCount;

    ref.listen(topicProvider.select((s) => s.error), (_, error) {
      if (error != null && ref.read(topicProvider).groups.isNotEmpty) showMessage(context, error);
    });

    final List<Widget> content;
    if (state.groups.isEmpty) {
      content = [
        if (state.error != null)
          StateMessage.error(title: 'The categories did not load', detail: state.error!, onRetry: _load)
        else
          const LoadingRows(),
      ];
    } else {
      content = [
        SectionHeader(count == 0 ? 'You follow nothing yet' : 'You follow $count'),
        _Following(
          items: [
            for (final g in state.groups) ...[
              if (g.parent.followed) g.parent,
              ...g.children.where((c) => c.followed),
            ],
            ...state.ownTopics,
          ],
          onRemove: _toggle,
        ),
        _OwnTopicsSection(onToggle: _toggle),
        const SectionHeader('All categories'),
        ...ruled([
          for (final group in state.groups)
            _Sector(
              group: group,
              expanded: _expanded.contains(group.parent.id),
              onExpand: () => _toggleSector(group.parent.id),
              onToggle: _toggle,
            ),
        ]),
      ];
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Interests'), titleSpacing: 0),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.only(bottom: 32),
        children: content,
      ),
    );
  }
}

/// Everything the user follows in one place, so it can be checked and
/// removed without scrolling through the catalog.
class _Following extends StatelessWidget {
  final List<TopicCategory> items;
  final void Function(TopicCategory) onRemove;

  const _Following({required this.items, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: pageMargin),
      child: items.isEmpty
          ? Text(
              'Add your own topic or open a category below. Stories about what you follow reach your feed, '
              'next to the news about your assets.',
              style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
            )
          : ChipWrap(
              children: [
                for (final item in items)
                  InputChip(
                    key: Key('unfollow-${item.id}'),
                    label: Text(item.name),
                    deleteIcon: const Icon(Icons.close_rounded, size: 18),
                    deleteButtonTooltipMessage: 'Unfollow ${item.name}',
                    onDeleted: () => onRemove(item),
                  ),
              ],
            ),
    );
  }
}

/// Topics the user writes: a company, a person, an event. Matching names are
/// suggested while typing, so the same topic is not added twice.
class _OwnTopicsSection extends ConsumerStatefulWidget {
  final void Function(TopicCategory) onToggle;

  const _OwnTopicsSection({required this.onToggle});

  @override
  ConsumerState<_OwnTopicsSection> createState() => _OwnTopicsSectionState();
}

class _OwnTopicsSectionState extends ConsumerState<_OwnTopicsSection> {
  static const _maxLength = 40;

  final _controller = TextEditingController();
  Timer? _debounce;
  List<TopicCategory> _suggestions = const [];
  String? _error;
  bool _adding = false;

  String get _token => ref.read(authProvider).token ?? '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    setState(() => _error = null);
    final query = text.trim();
    if (query.length < 2) {
      setState(() => _suggestions = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final found = await ref.read(topicProvider.notifier).search(_token, query);
      if (!mounted || _controller.text.trim() != query) return;
      setState(() => _suggestions = found.take(5).toList());
    });
  }

  void _clear() {
    _debounce?.cancel();
    _controller.clear();
    setState(() => _suggestions = const []);
  }

  Future<void> _add() async {
    final name = _controller.text.trim();
    if (name.isEmpty || _adding) return;
    setState(() {
      _adding = true;
      _error = null;
    });
    final error = await ref.read(topicProvider.notifier).addTopic(_token, name);
    if (!mounted) return;
    setState(() {
      _adding = false;
      _error = error;
    });
    if (error == null) _clear();
  }

  void _pick(TopicCategory topic) {
    if (!topic.followed) widget.onToggle(topic);
    _clear();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Add your own topic'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: pageMargin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('A company, a person or an event. Up to 10.', style: context.text.bodySmall),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('topic-input'),
                      controller: _controller,
                      onChanged: _onChanged,
                      onSubmitted: (_) => _add(),
                      textInputAction: TextInputAction.done,
                      inputFormatters: [LengthLimitingTextInputFormatter(_maxLength)],
                      decoration: const InputDecoration(hintText: 'New York elections'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SubmitButton(label: 'Add', busy: _adding, onPressed: _add),
                ],
              ),
              if (_error != null) ...[const SizedBox(height: 10), FormError(_error!)],
            ],
          ),
        ),
        if (_suggestions.isNotEmpty) ...[
          const SizedBox(height: 8),
          ...ruled([for (final topic in _suggestions) _Suggestion(topic: topic, onTap: () => _pick(topic))]),
        ],
      ],
    );
  }
}

class _Suggestion extends StatelessWidget {
  final TopicCategory topic;
  final VoidCallback onTap;

  const _Suggestion({required this.topic, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: pageMargin, vertical: 13),
        child: Row(
          children: [
            Expanded(child: Text(topic.name, overflow: TextOverflow.ellipsis, style: context.text.labelLarge)),
            const SizedBox(width: 12),
            Text(
              topic.followed
                  ? 'Following'
                  : topic.isOwnTopic
                      ? 'Topic'
                      : 'Category',
              style: context.text.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// A sector that opens to its categories. Closed by default, so the whole
/// catalog fits on about one screen; the line under it tells what is followed inside.
class _Sector extends StatelessWidget {
  final TopicGroup group;
  final bool expanded;
  final VoidCallback onExpand;
  final void Function(TopicCategory) onToggle;

  const _Sector({required this.group, required this.expanded, required this.onExpand, required this.onToggle});

  Widget _chip(TopicCategory category, String label) => FilterChip(
        label: Text(label),
        selected: category.followed,
        onSelected: (_) => onToggle(category),
      );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final followedChildren = group.children.where((c) => c.followed).length;
    final count = group.children.length;
    final followed = group.parent.followed
        ? 'Following all of it'
        : followedChildren > 0
            ? 'Following $followedChildren of $count'
            : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: expanded,
          child: InkWell(
            key: Key('sector-${group.parent.id}'),
            onTap: onExpand,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(pageMargin, 12, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(group.parent.name, style: context.text.titleSmall),
                        const SizedBox(height: 2),
                        Text(
                          followed ?? (count == 1 ? '1 category' : '$count categories'),
                          style: context.text.bodySmall?.copyWith(color: followed == null ? null : c.accent),
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(Icons.expand_more_rounded, color: c.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !expanded
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(pageMargin, 0, pageMargin, 12),
                  child: ChipWrap(
                    children: [
                      _chip(group.parent, 'All of ${group.parent.name}'),
                      for (final child in group.children) _chip(child, child.name),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
