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
    MatchingPage(onOpenMatchResults: () => _onItemTapped(2)),
    MatchResultsPage(key: MatchResultsPage.sharedKey),
    const SettingsPage(),
  ];

  void _onItemTapped(int index) {
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      backgroundColor: Colors.transparent,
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
                  label: '配對',
                ),
                FloatingNavItem(
                  icon: Icons.style_outlined,
                  activeIcon: Icons.style,
                  label: '結果',
                ),
                FloatingNavItem(
                  icon: Icons.person_outline,
                  activeIcon: Icons.person,
                  label: '我的',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
