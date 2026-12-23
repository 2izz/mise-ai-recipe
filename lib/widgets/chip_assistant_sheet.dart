import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/recipe.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'cookie_mascot.dart';
import 'tactile_press.dart';

/// Peeking side-edge "Chip" cookie anchored along the right edge of the screen.
/// Vertically draggable so it never obstructs buttons or navigation, and taps
/// open the "Ask Chip" Gemini kitchen assistant bottom sheet.
class PeekingChipOverlay extends StatefulWidget {
  final Recipe? currentRecipe;

  const PeekingChipOverlay({super.key, this.currentRecipe});

  @override
  State<PeekingChipOverlay> createState() => _PeekingChipOverlayState();
}

class _PeekingChipOverlayState extends State<PeekingChipOverlay> {
  double? _topOffset;
  bool _isDragging = false;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final minTop = mq.padding.top + 88.0;
    final maxTop = (mq.size.height - mq.padding.bottom - 196.0).clamp(
      minTop + 40.0,
      double.infinity,
    );
    final currentTop =
        (_topOffset ?? (mq.size.height * 0.60)).clamp(minTop, maxTop);

    return Positioned(
      right: -14,
      top: currentTop,
      child: GestureDetector(
        key: const Key('peeking_chip_button'),
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (_) {
          setState(() => _isDragging = true);
        },
        onVerticalDragUpdate: (details) {
          setState(() {
            _topOffset = (currentTop + details.delta.dy).clamp(minTop, maxTop);
          });
        },
        onVerticalDragEnd: (_) {
          setState(() => _isDragging = false);
        },
        onTap: () {
          if (_isDragging) return;
          HapticFeedback.lightImpact();
          showChipAssistantSheet(
            context,
            currentRecipe: widget.currentRecipe,
          );
        },
        child: Tooltip(
          message: 'Ask Chip',
          child: AnimatedScale(
            scale: _isDragging ? 1.06 : 1.0,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            child: Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 12,
                    offset: const Offset(-2, 4),
                  ),
                ],
              ),
              child: const CookieMascot(
                size: 68,
                pose: MascotPose.peek,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the sleek "Ask Chip" editorial bottom-sheet kitchen chatbot powered
/// by the user's configured Gemini API key.
Future<void> showChipAssistantSheet(
  BuildContext context, {
  Recipe? currentRecipe,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _ChipAssistantSheetBody(currentRecipe: currentRecipe),
  );
}

class _ChatMessage {
  final String role; // 'user' | 'chip'
  final String text;

  const _ChatMessage({required this.role, required this.text});
}

class _ChipAssistantSheetBody extends StatefulWidget {
  final Recipe? currentRecipe;

  const _ChipAssistantSheetBody({this.currentRecipe});

  @override
  State<_ChipAssistantSheetBody> createState() =>
      _ChipAssistantSheetBodyState();
}

class _ChipAssistantSheetBodyState extends State<_ChipAssistantSheetBody> {
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final List<_ChatMessage> _messages = [];
  bool _isTyping = false;

  static const _suggestions = <String>[
    'Substitutes for an ingredient',
    'Tips for my saved recipes',
    'How do I use Mise?',
  ];

  @override
  void initState() {
    super.initState();
    final greeting = widget.currentRecipe != null
        ? 'Hey! I\'m Chip. Ask me anything about ${widget.currentRecipe!.title}, ingredient swaps, or how to use Mise.'
        : 'Hey! I\'m Chip, your Mise kitchen buddy. Ask me about ingredient swaps, baking fixes, your saved recipes, or how to use the app.';
    _messages.add(_ChatMessage(role: 'chip', text: greeting));
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _sendMessage([String? preset]) async {
    final text = (preset ?? _inputCtrl.text).trim();
    if (text.isEmpty || _isTyping) return;

    final app = AppStateScope.read(context);
    final history = _messages
        .map((m) => (role: m.role == 'user' ? 'user' : 'model', text: m.text))
        .toList();

    _inputCtrl.clear();
    HapticFeedback.lightImpact();

    setState(() {
      _messages.add(_ChatMessage(role: 'user', text: text));
      _isTyping = true;
    });
    _scrollToBottom();

    try {
      final res = await app.geminiService.askChipKitchenAssistant(
        userMessage: text,
        history: history,
        apiKey: app.geminiApiKey,
        savedRecipes: app.recipes,
        currentRecipe: widget.currentRecipe,
      );
      if (!mounted) return;
      setState(() {
        _isTyping = false;
        _messages.add(_ChatMessage(role: 'chip', text: res.reply));
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTyping = false;
        _messages.add(
          _ChatMessage(
            role: 'chip',
            text: e.toString().replaceFirst('Exception: ', ''),
          ),
        );
      });
      _scrollToBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mq = MediaQuery.of(context);
    final sheetHeight = (mq.size.height * 0.74).clamp(400.0, 680.0);

    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: SizedBox(
        height: sheetHeight,
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
              child: Row(
                children: [
                  const CookieMascot(size: 46, pose: MascotPose.chef),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Ask Chip', style: theme.textTheme.headlineSmall),
                        Text(
                          widget.currentRecipe != null
                              ? 'Helping with ${widget.currentRecipe!.title}'
                              : 'Cooking help, swaps & Mise tips',
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Message list
            Expanded(
              child: ListView.builder(
                controller: _scrollCtrl,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                itemCount: _messages.length + (_isTyping ? 1 : 0),
                itemBuilder: (context, index) {
                  if (_isTyping && index == _messages.length) {
                    return const _ChipTypingBubble();
                  }
                  final msg = _messages[index];
                  return _MessageBubble(message: msg);
                },
              ),
            ),

            // Quick suggestion pills (shown before user sends first prompt)
            if (_messages.length <= 1 && !_isTyping)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final prompt in _suggestions)
                        TactilePress(
                          onTap: () => _sendMessage(prompt),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: AppTheme.editorialCard(
                              context,
                              radius: 999,
                              elevated: false,
                            ),
                            child: Text(
                              prompt,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurface,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

            // Input bar
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: AppTheme.hairline(context),
                    width: 0.5,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('chip_chat_input'),
                      controller: _inputCtrl,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: const InputDecoration(
                        hintText: 'Ask Chip anything...',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TactilePress(
                    onTap: _isTyping ? null : () => _sendMessage(),
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: _isTyping
                            ? theme.colorScheme.primary.withValues(alpha: 0.4)
                            : theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.arrow_upward_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final _ChatMessage message;

  const _MessageBubble({required this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isUser = message.role == 'user';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisAlignment:
            isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isUser) ...[
            const CookieMascot(size: 30, pose: MascotPose.happy, animate: false),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: isUser
                  ? BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(16),
                        topRight: Radius.circular(16),
                        bottomLeft: Radius.circular(16),
                        bottomRight: Radius.circular(4),
                      ),
                    )
                  : BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(16),
                        topRight: Radius.circular(16),
                        bottomRight: Radius.circular(16),
                        bottomLeft: Radius.circular(4),
                      ),
                      border: Border.all(
                        color: AppTheme.hairline(context),
                        width: 0.5,
                      ),
                    ),
              child: Text(
                message.text,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 14,
                  height: 1.45,
                  color: isUser
                      ? theme.colorScheme.onPrimary
                      : theme.colorScheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChipTypingBubble extends StatelessWidget {
  const _ChipTypingBubble();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const CookieMascot(size: 32, pose: MascotPose.chef),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppTheme.hairline(context),
                width: 0.5,
              ),
            ),
            child: Text(
              'Chip is thinking...',
              style: theme.textTheme.bodySmall?.copyWith(
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
