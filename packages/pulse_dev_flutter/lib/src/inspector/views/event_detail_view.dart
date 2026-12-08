// ignore_for_file: public_member_api_docs, sort_constructors_first

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pulse_dev/pulse_dev.dart';

import '../network/curl.dart';
import 'json_tree_view.dart';

class EventDetailView extends StatefulWidget {
  final PulseEvent event;
  final String title;

  const EventDetailView({super.key, required this.event, required this.title});

  @override
  State<EventDetailView> createState() => _EventDetailViewState();
}

class _EventDetailViewState extends State<EventDetailView> {
  bool _raw = false;

  void _copy(String text, String message) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final json = widget.event.toJson();
    const encoder = JsonEncoder.withIndent('  ');
    final jsonStr = encoder.convert(json);
    final event = widget.event;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            icon: Icon(_raw ? Icons.account_tree : Icons.data_object),
            tooltip: _raw ? 'Show tree' : 'Show raw JSON',
            onPressed: () => setState(() => _raw = !_raw),
          ),
          if (event is NetworkEvent)
            IconButton(
              icon: const Icon(Icons.terminal),
              tooltip: 'Copy as cURL',
              onPressed: () =>
                  _copy(buildCurlCommand(event), 'cURL command copied'),
            ),
          IconButton(
            icon: const Icon(Icons.copy),
            tooltip: 'Copy JSON',
            onPressed: () => _copy(jsonStr, 'Copied to clipboard'),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: _raw
            ? SelectableText(
                jsonStr,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              )
            : JsonTreeView(data: json),
      ),
    );
  }
}
