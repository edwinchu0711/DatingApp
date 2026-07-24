import 'package:flutter/material.dart';

import '../widgets/custom_widgets.dart';
import 'chat_list_page.dart';
import 'match_results_page.dart';
import 'matching_page.dart';
import 'settings_page.dart';

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  int _selectedIndex = 1;

  late final List<Widget> _pages = [
    const ChatListPage(),
    const MatchingPage(),
    const SettingsPage(),
    MatchResultsPage(key: MatchResultsPage.sharedKey),
  ];

  void _onItemTapped(int index) {
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    // Otter theme uses per-page watercolor DreamyBackground, so the outer
    // scaffold must be transparent to let those show through. Other themes
    // keep their solid scaffold color.
    final isOtter = DreamyColors.isEtherealDrift(context);
    return Scaffold(
      extendBody: true,
      backgroundColor: isOtter ? Colors.transparent : Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        children: [
          Positioned.fill(
            child: IndexedStack(index: _selectedIndex, children: _pages),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: FloatingNavBar(
              selectedIndex: _selectedIndex,
              onSelected: _onItemTapped,
              items: const [
                FloatingNavItem(
                  icon: Icons.chat_bubble_outline,
                  activeIcon: Icons.chat_bubble,
                  label: '聊天',
                ),
                FloatingNavItem(
                  icon: Icons.favorite_border,
                  activeIcon: Icons.favorite,
                  label: '心動對頻',
                ),
                FloatingNavItem(
                  icon: Icons.person_outline,
                  activeIcon: Icons.person,
                  label: '個人頁面',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
