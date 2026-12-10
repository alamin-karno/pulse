// ignore_for_file: public_member_api_docs, sort_constructors_first

import 'package:flutter/material.dart';
import 'package:pulse_dev/pulse_dev.dart';

import '../errors/error_groups.dart';
import '../inspector_state.dart';
import 'event_detail_view.dart';

/// Lists captured errors and exceptions, grouping identical ones (same type
/// and origin) into one row with an `×N` count. Tapping a row opens the
/// newest occurrence.
class ErrorTab extends StatelessWidget {
  const ErrorTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: InspectorState.instance,
      builder: (context, _) {
        final state = InspectorState.instance;
        final groups = groupErrors([...state.errors, ...state.exceptions]);

        if (groups.isEmpty) {
          return const Center(child: Text('No errors captured yet.'));
        }

        return ListView.builder(
          itemCount: groups.length,
          itemBuilder: (context, index) =>
              _ErrorGroupTile(group: groups[index]),
        );
      },
    );
  }
}

class _ErrorGroupTile extends StatelessWidget {
  const _ErrorGroupTile({required this.group});

  final ErrorGroup group;

  @override
  Widget build(BuildContext context) {
    final event = group.latest;
    final isException = event is ExceptionEvent;
    final details = group.details;
    final where = [
      if (details?.widget != null) details!.widget!,
      details?.location ?? group.topUserFrame,
      event.context.route,
    ].whereType<String>().join(' · ');
    final time = event.timestamp;

    return ListTile(
      leading: Icon(
        isException ? Icons.warning : Icons.error,
        color: isException ? Colors.orange : Colors.red,
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              group.type,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (group.count > 1)
            Container(
              margin: const EdgeInsets.only(left: 8),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '×${group.count}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(group.message, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (where.isNotEmpty)
            Text(
              where,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
        ],
      ),
      isThreeLine: where.isNotEmpty,
      trailing: Text(
        '${time.hour}:${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}',
        style: const TextStyle(fontSize: 12),
      ),
      onTap: () {
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (context) => EventDetailView(
            event: event,
            title: isException ? 'Exception Details' : 'Error Details',
          ),
        ));
      },
    );
  }
}
