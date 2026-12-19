import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../services/connection_store.dart';
import '../services/netplane_service.dart';
import '../src/rust/api/client.dart';
import 'home_page.dart';

/// Connection transport options.
enum Transport { websocket, udp }

const _transportLabels = {
  Transport.websocket: 'Websocket',
  Transport.udp: 'UDP',
};

/// On iOS, show the native edit menu instead of shadcn's
Widget _contextMenuBuilder(
  BuildContext context,
  EditableTextState editableTextState,
) {
  if (SystemContextMenu.isSupportedByField(editableTextState)) {
    return SystemContextMenu.editableText(editableTextState: editableTextState);
  }
  return ShadInputState.defaultContextMenuBuilder(context, editableTextState);
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _serverController = TextEditingController();
  final _linkCodeController = TextEditingController();
  Transport _transport = Transport.websocket;

  bool _showLinkCode = false;
  bool _connecting = false;
  String? _error;
  StreamSubscription<ConnectionEvent>? _sub;

  @override
  void initState() {
    super.initState();
    _restoreSaved();
  }

  /// Prefill the form with the last successful connection so a disconnect
  /// doesn't force the user to type the link code again.
  Future<void> _restoreSaved() async {
    final saved = await ConnectionStore.instance.load();
    if (saved == null || !mounted) return;
    setState(() {
      _serverController.text = saved.host;
      _linkCodeController.text = saved.linkCode;
      _transport = Transport.values.firstWhere(
        (t) => t.name == saved.transport,
        orElse: () => _transport,
      );
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _serverController.dispose();
    _linkCodeController.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final host = _serverController.text.trim();
    final linkCode = _linkCodeController.text.trim();
    if (host.isEmpty || linkCode.isEmpty) {
      setState(() => _error = 'Server name and link code are required.');
      return;
    }

    setState(() {
      _connecting = true;
      _error = null;
    });

    try {
      final events = await NetplaneService.instance.startConnection(
        host: host,
        linkCode: linkCode,
        transport: _transport.name, // "websocket" | "udp"
      );

      await _sub?.cancel();
      _sub = events.listen(
        _onEvent,
        onError: (Object e) => _fail(e.toString()),
      );
    } catch (e) {
      _fail(e.toString());
    }
  }

  void _onEvent(ConnectionEvent event) {
    switch (event) {
      case ConnectionEvent_Connecting():
        break;
      case ConnectionEvent_Connected():
        unawaited(
          ConnectionStore.instance.save(
            ConnectionSettings(
              host: _serverController.text.trim(),
              linkCode: _linkCodeController.text.trim(),
              transport: _transport.name,
            ),
          ),
        );
        if (!mounted) return;
        Navigator.of(
          context,
        ).pushReplacement(MaterialPageRoute(builder: (_) => const HomePage()));
      case ConnectionEvent_Disconnected():
        if (mounted) setState(() => _connecting = false);
      case ConnectionEvent_Error(:final field0):
        _fail(field0);
    }
  }

  void _fail(String message) {
    if (kDebugMode) {
      print(message);
    }

    if (!mounted) return;
    setState(() {
      _connecting = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);

    return Scaffold(
      backgroundColor: theme.colorScheme.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SvgPicture.asset(
                    'assets/home_logo.svg',
                    // The logo is a 213x50 wordmark; keep its aspect ratio.
                    width: 204,
                    height: 48,
                    colorFilter: ColorFilter.mode(
                      theme.colorScheme.primary,
                      BlendMode.srcIn,
                    ),
                  ),
                  const SizedBox(height: 24),
                  ShadInput(
                    controller: _serverController,
                    placeholder: const Text('Enter server name'),
                    contextMenuBuilder: _contextMenuBuilder,
                    autocorrect: false,
                    enableSuggestions: false,
                    smartDashesType: SmartDashesType.disabled,
                    smartQuotesType: SmartQuotesType.disabled,
                  ),
                  const SizedBox(height: 12),
                  ShadInput(
                    controller: _linkCodeController,
                    placeholder: const Text('Enter link code'),
                    contextMenuBuilder: _contextMenuBuilder,
                    autocorrect: false,
                    enableSuggestions: false,
                    smartDashesType: SmartDashesType.disabled,
                    smartQuotesType: SmartQuotesType.disabled,
                    obscureText: !_showLinkCode,
                    trailing: ShadButton.ghost(
                      width: 24,
                      height: 24,
                      padding: EdgeInsets.zero,
                      decoration: const ShadDecoration(
                        secondaryBorder: ShadBorder.none,
                        secondaryFocusedBorder: ShadBorder.none,
                      ),
                      onPressed: () =>
                          setState(() => _showLinkCode = !_showLinkCode),
                      child: Icon(
                        _showLinkCode ? LucideIcons.eyeOff : LucideIcons.eye,
                        size: 16,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ShadSelect<Transport>(
                    // Rebuild when a restored value arrives: initialValue is
                    // only read when the select is first created.
                    key: ValueKey(_transport),
                    initialValue: _transport,
                    placeholder: const Text('Select transport'),
                    options: Transport.values
                        .map(
                          (t) => ShadOption(
                            value: t,
                            child: Text(_transportLabels[t]!),
                          ),
                        )
                        .toList(),
                    selectedOptionBuilder: (context, value) =>
                        Text(_transportLabels[value]!),
                    onChanged: (value) {
                      if (value != null) setState(() => _transport = value);
                    },
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: theme.textTheme.small.copyWith(
                        color: theme.colorScheme.destructive,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 24),
                  ShadButton(
                    enabled: !_connecting,
                    onPressed: _connect,
                    child: Text(_connecting ? 'Connecting…' : 'Connect'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
