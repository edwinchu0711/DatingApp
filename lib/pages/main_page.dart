import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_session.dart';
import '../services/device_location_service.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/swipe_tab_view.dart';
import 'chat_list_page.dart';
import 'match_results_page.dart';
import 'matching_page.dart';
import 'settings_page.dart';

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> with WidgetsBindingObserver {
  final GlobalKey<ChatListPageState> _chatListKey = GlobalKey();
  final DeviceLocationService _deviceLocation = DeviceLocationService.instance;
  int _selectedIndex = 1;

  late final List<Widget> _pages = [
    ChatListPage(key: _chatListKey),
    const MatchingPage(),
    const SettingsPage(),
    const SettingsPage(settingsTab: true),
    MatchResultsPage(key: MatchResultsPage.sharedKey),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshLocationOnEntry());
  }

  Future<void> _refreshLocationOnEntry() async {
    final userId = AppSession.instance.userId;
    if (userId != null) await _deviceLocation.refreshOnAppEntry(userId);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_deviceLocation.refreshIfEnabled());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onItemTapped(int index) {
    setState(() {
      if (index == 0 && _selectedIndex != 0) {
        _chatListKey.currentState?.refreshFromParent();
      }
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Otter theme uses per-page watercolor DreamyBackground, so the outer
    // scaffold must be transparent to let those show through. Other themes
    // keep their solid scaffold color.
    final isOtter = DreamyColors.isEtherealDrift(context);
    return Scaffold(
      extendBody: true,
      backgroundColor: isOtter
          ? Colors.transparent
          : Theme.of(context).scaffoldBackgroundColor,
      body: ScrollConfiguration(
        behavior: ScrollConfiguration.of(
          context,
        ).copyWith(overscroll: false, physics: const ClampingScrollPhysics()),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: SwipeTabView(
                index: _selectedIndex,
                onChanged: _onItemTapped,
                children: _pages.take(4).toList(),
              ),
            ),
            // Preserve the existing non-navigation match-results controller;
            // it must not become an extra page reachable by swiping.
            Offstage(child: TickerMode(enabled: false, child: _pages[4])),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FloatingNavBar(
                selectedIndex: _selectedIndex,
                onSelected: _onItemTapped,
                items: const [
                  FloatingNavItem(
                    assetPath: 'assets/images/NavBar 訊息-1.webp',
                    label: '聊天',
                  ),
                  FloatingNavItem(
                    assetPath: 'assets/images/NavBar 愛心.webp',
                    label: '配對',
                  ),
                  FloatingNavItem(
                    assetPath: 'assets/images/NavBar 使用者主頁.webp',
                    label: '個人',
                  ),
                  FloatingNavItem(
                    assetPath: 'assets/images/otter_mascot_2.webp',
                    label: '設定',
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
