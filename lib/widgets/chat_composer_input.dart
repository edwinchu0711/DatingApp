import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../theme/app_typography.dart';
import 'package:flutter/services.dart';
import '../services/app_session.dart';
import 'custom_widgets/dreamy_colors.dart';
import 'custom_widgets/glass_widgets.dart';

/// Only chat composers opt into this keyboard policy. Other forms retain theirs.
class ChatComposerInput extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onTap;
  final bool enabled;
  final bool allowReadOnlyCompose;
  final String? hint;
  final double? fontSize;
  final EdgeInsetsGeometry? contentPadding;
  final double? borderWidth;
  final Color? borderColor;
  final BorderRadius? borderRadius;
  final StrutStyle? strutStyle;
  final double? minHeight;

  static bool get isNativeMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static EdgeInsets adaptivePadding(
    BuildContext context, {
    bool isDrift = false,
  }) {
    return EdgeInsets.symmetric(
      horizontal: 12,
      vertical: isDrift
          ? (isNativeMobile ? 11.5 : 12.0)
          : (isNativeMobile ? 16.0 : 14.0),
    );
  }

  const ChatComposerInput({
    super.key,
    required this.controller,
    this.focusNode,
    this.onSubmitted,
    this.onTap,
    this.enabled = true,
    this.allowReadOnlyCompose = false,
    this.hint,
    this.fontSize,
    this.contentPadding,
    this.borderWidth,
    this.borderColor,
    this.borderRadius,
    this.strutStyle,
    this.minHeight,
  });
  bool get _readOnlyBlocked =>
      AppSession.instance.readOnly && !allowReadOnlyCompose;
  bool get _canSend =>
      enabled && !_readOnlyBlocked && controller.text.trim().isNotEmpty;
  StrutStyle? get _effectiveStrutStyle {
    if (strutStyle != null) return strutStyle;
    if (!isNativeMobile) return null;
    return StrutStyle(
      fontSize: AppFontSize.resolve(fontSize),
      height: 1.0,
      forceStrutHeight: true,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppSession.instance,
    builder: (_, _) => Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        final keyboard = HardwareKeyboard.instance;
        final enter =
            event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter;
        if (!enter || (!keyboard.isControlPressed && !keyboard.isMetaPressed)) {
          return KeyEventResult.ignored;
        }
        final composing = controller.value.composing;
        if (composing.isValid && !composing.isCollapsed) {
          return KeyEventResult.ignored;
        }
        if (event is KeyDownEvent && _canSend) {
          onSubmitted?.call(controller.text);
        }
        return KeyEventResult.handled;
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight:
              minHeight ?? (DreamyColors.isEtherealDrift(context) ? 38 : 48),
        ),
        child: SystemInputField(
          controller: controller,
          focusNode: focusNode,
          onTap: onTap,
          enabled: enabled && !_readOnlyBlocked,
          minLines: 1,
          maxLines: 5,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          hint: hint,
          fontSize: AppFontSize.resolve(fontSize),
          contentPadding: contentPadding,
          borderWidth: borderWidth,
          borderColor: borderColor,
          borderRadius: borderRadius,
          strutStyle: _effectiveStrutStyle,
        ),
      ),
    ),
  );
}
