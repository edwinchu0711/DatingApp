import 'package:flutter/material.dart';

class MatchChatPage extends StatefulWidget {
  const MatchChatPage({super.key});

  @override
  State<MatchChatPage> createState() => _MatchChatPageState();
}

class _MatchChatPageState extends State<MatchChatPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            // Top Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: const Text('＜', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  ),
                  const Spacer(),
                  PopupMenuButton<int>(
                    offset: const Offset(0, 40),
                    color: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Match Maker', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.black87)),
                          SizedBox(width: 4),
                          Text('∨', style: TextStyle(color: Colors.black87)),
                        ],
                      ),
                    ),
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 1,
                        child: Row(
                          children: [
                            Text('✓', style: TextStyle(color: Colors.pink, fontWeight: FontWeight.bold)),
                            SizedBox(width: 8),
                            Text('即時配對', style: TextStyle(color: Colors.black87)),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 2,
                        child: Row(
                          children: [
                            SizedBox(width: 20), // Placeholder for checkmark
                            Text('精準配對', style: TextStyle(color: Colors.black87)),
                          ],
                        ),
                      ),
                    ],
                    onSelected: (value) {},
                  ),
                  const Spacer(),
                  const SizedBox(width: 24), // Balance the left back button
                ],
              ),
            ),
            
            // Message List
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16.0),
                children: [
                  _buildAiMessage(),
                  const SizedBox(height: 16),
                  _buildUserMessage(),
                  const SizedBox(height: 16),
                  _buildAiMessage(),
                  const SizedBox(height: 16),
                  _buildUserMessage(),
                ],
              ),
            ),

            // Bottom Input Row
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: Colors.white,
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.favorite_border, color: Colors.pink),
                    onPressed: () {
                      _showConfirmationDialog(context);
                    },
                  ),
                  Expanded(
                    child: Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const TextField(
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send, color: Colors.blueAccent),
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAiMessage() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('🌸', style: TextStyle(fontSize: 24)),
        const SizedBox(width: 8),
        Container(
          width: 220,
          height: 50,
          decoration: BoxDecoration(
            color: const Color(0xFF6B4E71), // dark purple
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ],
    );
  }

  Widget _buildUserMessage() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Container(
          width: 220,
          height: 50,
          decoration: BoxDecoration(
            color: const Color(0xFFE8D7F4), // light pink/purple
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ],
    );
  }

  void _showConfirmationDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          contentPadding: const EdgeInsets.all(24),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '確定要根據現有資料進行「即時配對」嗎？',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消', style: TextStyle(color: Colors.grey, fontSize: 16)),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(context); // dismiss confirm
                      _showResultDialog(context); // show result
                    },
                    child: const Text('配對', style: TextStyle(color: Colors.pink, fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ],
          ),
        );
      }
    );
  }

  void _showResultDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Text('找到了！', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text('已自動為您找尋最適合的對象', style: TextStyle(fontSize: 14, color: Colors.grey)),
                const SizedBox(height: 24),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('配對理由：', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 8),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('• ........................', style: TextStyle(color: Colors.grey)),
                ),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('• ........................', style: TextStyle(color: Colors.grey)),
                ),
                const SizedBox(height: 24),
                const Text('已送出聊天邀請，等待對方回應...', style: TextStyle(fontSize: 14)),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () {
                      Navigator.pop(context); // dismiss the dialog
                    },
                    child: const Text('確認', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    );
  }
}
