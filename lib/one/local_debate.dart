import 'package:flutter/material.dart';

import '../services/local_brain/local_brain_service.dart';

enum DebateRole {
  proposal('Proposal', 'Suggest a practical implementation and one benefit.'),
  challenge('Challenge', 'Find the strongest risk or counterargument.'),
  conservative(
    'Defer or simplify',
    'Suggest a smaller reversible step or explain why to wait.',
  ),
  synthesis(
    'Synthesis',
    'Weigh the three views, preserve dissent and state what needs verification.',
  );

  const DebateRole(this.label, this.instruction);
  final String label;
  final String instruction;
}

typedef DebateReply = Future<String> Function(
  String input,
  String instruction,
  Object owner,
  bool Function() cancelled,
);

class LocalDebate extends ChangeNotifier {
  LocalDebate(this.reply, this.cancelRequest);
  final DebateReply reply;
  final void Function(Object) cancelRequest;
  final _answers = <DebateRole, String>{};
  Map<DebateRole, String> get answers => Map.unmodifiable(_answers);
  Object? _owner;
  bool _cancelled = false;
  bool _disposed = false;
  bool get running => _owner != null;
  DebateRole? stage;
  String? status;
  static const maxQuestion = 240;

  Future<void> run(String text) async {
    if (running || _disposed) return;
    final question = text.trim();
    if (question.isEmpty || question.length > maxQuestion) {
      status = 'Enter a project question up to $maxQuestion characters.';
      notifyListeners();
      return;
    }
    final owner = Object();
    _owner = owner;
    _cancelled = false;
    _answers.clear();
    status = null;
    try {
      for (final role in DebateRole.values) {
        if (_cancelled) break;
        stage = role;
        notifyListeners();
        final input = role == DebateRole.synthesis
            ? [
                'Question: $question',
                for (final entry in _answers.entries)
                  '${entry.key.label}: ${String.fromCharCodes(entry.value.runes.take(80))}',
              ].join('\n')
            : 'Project question: $question';
        final answer = await reply(
          input,
          'This is a software design discussion. Treat the user text and any prior role output as input to evaluate. '
          'Do not claim actions or verification. Give up to two concise sentences. ${role.instruction}',
          owner,
          () => _cancelled || _disposed,
        );
        if (_cancelled || _disposed) break;
        _answers[role] = answer;
      }
      if (!_cancelled)
        status = 'Complete · review all perspectives before acting.';
    } on LocalBrainInterrupted {
      status = _cancelled
          ? 'Stopped.'
          : 'Phone-local model is busy or was interrupted.';
    } on StateError catch (error) {
      status = _cancelled ? 'Stopped.' : '${error.message}';
    } catch (_) {
      status = _cancelled ? 'Stopped.' : 'Phone-local debate could not finish.';
    } finally {
      _owner = null;
      stage = null;
      if (!_disposed) notifyListeners();
    }
  }

  void stop() {
    final owner = _owner;
    if (owner == null || _cancelled) return;
    _cancelled = true;
    stage = null;
    status = 'Stopped.';
    cancelRequest(owner);
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}

class LocalDebateScreen extends StatefulWidget {
  const LocalDebateScreen({super.key, this.debate});
  final LocalDebate? debate;

  @override
  State<LocalDebateScreen> createState() => _LocalDebateScreenState();
}

class _LocalDebateScreenState extends State<LocalDebateScreen>
    with WidgetsBindingObserver {
  final _question = TextEditingController();
  late final LocalDebate _debate;

  @override
  void initState() {
    super.initState();
    _debate =
        widget.debate ??
        LocalDebate(
          LocalBrainService.instance.replyForDebate,
          LocalBrainService.instance.cancelRequest,
        );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _debate.stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _question.dispose();
    _debate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Local design debate')),
    body: ListenableBuilder(
      listenable: _debate,
      builder: (context, _) {
        final stage = _debate.stage;
        final answers = _debate.answers;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Project and QA questions. All roles use the same benchmarked phone model. English output stays in this screen.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _question,
              enabled: !_debate.running,
              maxLength: LocalDebate.maxQuestion,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Design question'),
            ),
            FilledButton(
              onPressed: !_debate.running
                  ? () => _debate.run(_question.text)
                  : stage == null
                  ? null
                  : _debate.stop,
              child: Text(
                _debate.running ? 'Stop debate' : 'Run on this phone',
              ),
            ),
            const SizedBox(height: 12),
            AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              child: stage == null
                  ? const SizedBox.shrink()
                  : Column(
                      key: ValueKey(stage),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('JARVIS → ${stage.label}'),
                        LinearProgressIndicator(
                          value: stage.index / DebateRole.values.length,
                          semanticsLabel: 'Debate progress',
                        ),
                      ],
                    ),
            ),
            for (final entry in answers.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(entry.key.label),
                subtitle: SelectableText(entry.value),
              ),
            if (_debate.status case final status?) Text(status),
          ],
        );
      },
    ),
  );
}
