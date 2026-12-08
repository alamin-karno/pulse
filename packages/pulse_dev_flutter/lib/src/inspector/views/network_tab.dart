// ignore_for_file: public_member_api_docs, sort_constructors_first

import 'package:flutter/material.dart';

import '../inspector_state.dart';
import '../network/network_filter.dart';
import 'event_detail_view.dart';

class NetworkTab extends StatefulWidget {
  const NetworkTab({super.key});

  @override
  State<NetworkTab> createState() => _NetworkTabState();
}

class _NetworkTabState extends State<NetworkTab> {
  final TextEditingController _query = TextEditingController();
  NetworkFilter _filter = NetworkFilter.parse('');

  static const _syntaxHelp = 'Filter: text, status:4xx, status:>=400, '
      'status:error, method:post, host:api, ms:>500, -exclude';

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() => _filter = NetworkFilter.parse(value));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            key: const ValueKey('pulse-network-filter'),
            controller: _query,
            onChanged: _onChanged,
            autocorrect: false,
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search),
              hintText: 'status:4xx ms:>500 host:api -health',
              helperText: _syntaxHelp,
              helperMaxLines: 2,
              border: const OutlineInputBorder(),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: 'Clear filter',
                      onPressed: () {
                        _query.clear();
                        _onChanged('');
                      },
                    ),
            ),
          ),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: InspectorState.instance,
            builder: (context, _) {
              final all = InspectorState.instance.networkEvents;
              final network = _filter.apply(all);

              if (all.isEmpty) {
                return const Center(
                  child: Text('No network events captured yet.'),
                );
              }
              if (network.isEmpty) {
                return Center(
                  child: Text('No requests match (${all.length} captured).'),
                );
              }

              return ListView.builder(
                itemCount: network.length,
                itemBuilder: (context, index) {
                  final event = network[index];
                  final bool isError =
                      (event.statusCode != null && event.statusCode! >= 400) ||
                          !event.success;

                  return ListTile(
                    leading: Icon(
                      Icons.network_check,
                      color: isError ? Colors.red : Colors.green,
                    ),
                    title: Text(
                      '${event.method.toUpperCase()} ${Uri.tryParse(event.url)?.path ?? event.url}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      'Status: ${event.statusCode ?? "Unknown"} | '
                      '${event.duration.inMilliseconds}ms',
                    ),
                    trailing: Text(
                      '${event.timestamp.hour}:${event.timestamp.minute.toString().padLeft(2, '0')}:${event.timestamp.second.toString().padLeft(2, '0')}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onTap: () {
                      Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (context) => EventDetailView(
                          event: event,
                          title: 'Network Details',
                        ),
                      ));
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
