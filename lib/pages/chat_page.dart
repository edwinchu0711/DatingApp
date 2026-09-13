import 'package:dating_app/theme/app_typography.dart';
import 'package:flutter/material.dart';

class ChatPage extends StatelessWidget {
  const ChatPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.chat_bubble_outline, size: 80, color: Colors.grey),
          SizedBox(height: 16),
          Text(
            '聊天功能',
            style: TextStyle(fontSize: AppFontSize.large, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 8),
          Text(
            '即將推出',
            style: TextStyle(fontSize: AppFontSize.medium, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
