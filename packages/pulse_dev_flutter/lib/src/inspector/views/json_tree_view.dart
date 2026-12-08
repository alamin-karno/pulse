// ignore_for_file: public_member_api_docs

import 'package:flutter/material.dart';

/// A collapsible tree view of a JSON-like value (maps, lists, scalars).
///
/// Objects and arrays up to [initiallyExpandedDepth] levels deep start
/// expanded; deeper ones start collapsed and show a `{n}` / `[n]` summary.
/// Tap a node to toggle it. Scalar values are selectable.
class JsonTreeView extends StatelessWidget {
  const JsonTreeView({
    super.key,
    required this.data,
    this.initiallyExpandedDepth = 1,
  });

  final Object? data;
  final int initiallyExpandedDepth;

  @override
  Widget build(BuildContext context) {
    return DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
      child: _JsonNode(
        label: null,
        value: data,
        depth: 0,
        initiallyExpandedDepth: initiallyExpandedDepth,
      ),
    );
  }
}

class _JsonNode extends StatefulWidget {
  const _JsonNode({
    super.key,
    required this.label,
    required this.value,
    required this.depth,
    required this.initiallyExpandedDepth,
  });

  final String? label;
  final Object? value;
  final int depth;
  final int initiallyExpandedDepth;

  @override
  State<_JsonNode> createState() => _JsonNodeState();
}

class _JsonNodeState extends State<_JsonNode> {
  late bool _expanded = widget.depth < widget.initiallyExpandedDepth;

  bool get _isContainer => widget.value is Map || widget.value is List;

  @override
  Widget build(BuildContext context) {
    final indent = EdgeInsets.only(left: widget.depth == 0 ? 0 : 14);
    if (!_isContainer) {
      return Padding(
        padding: indent.add(const EdgeInsets.symmetric(vertical: 2)),
        child: SelectableText.rich(
          TextSpan(children: [
            if (widget.label != null)
              TextSpan(
                text: '${widget.label}: ',
                style: TextStyle(color: Colors.purple.shade400),
              ),
            _scalarSpan(widget.value),
          ]),
        ),
      );
    }

    final entries = _entries(widget.value!);
    final open = widget.value is Map ? '{' : '[';
    final close = widget.value is Map ? '}' : ']';
    final header = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          _expanded ? Icons.arrow_drop_down : Icons.arrow_right,
          size: 16,
        ),
        Flexible(
          child: Text.rich(TextSpan(children: [
            if (widget.label != null)
              TextSpan(
                text: '${widget.label}: ',
                style: TextStyle(color: Colors.purple.shade400),
              ),
            TextSpan(
              text: _expanded ? open : '$open${entries.length}$close',
              style: const TextStyle(color: Colors.grey),
            ),
          ])),
        ),
      ],
    );

    return Padding(
      padding: indent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: header,
            ),
          ),
          if (_expanded) ...[
            for (final entry in entries)
              _JsonNode(
                key: ValueKey(entry.key),
                label: entry.key,
                value: entry.value,
                depth: widget.depth + 1,
                initiallyExpandedDepth: widget.initiallyExpandedDepth,
              ),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(close, style: const TextStyle(color: Colors.grey)),
            ),
          ],
        ],
      ),
    );
  }

  static List<MapEntry<String, Object?>> _entries(Object value) {
    if (value is Map) {
      return [
        for (final e in value.entries) MapEntry(e.key.toString(), e.value),
      ];
    }
    final list = value as List;
    return [for (var i = 0; i < list.length; i++) MapEntry('$i', list[i])];
  }

  static TextSpan _scalarSpan(Object? value) {
    if (value == null) {
      return const TextSpan(text: 'null', style: TextStyle(color: Colors.grey));
    }
    if (value is String) {
      return TextSpan(
        text: '"$value"',
        style: TextStyle(color: Colors.green.shade700),
      );
    }
    if (value is num) {
      return TextSpan(
        text: '$value',
        style: TextStyle(color: Colors.blue.shade700),
      );
    }
    if (value is bool) {
      return TextSpan(
        text: '$value',
        style: TextStyle(color: Colors.orange.shade800),
      );
    }
    return TextSpan(text: value.toString());
  }
}
