import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_data_coordinator.dart';
import '../services/app_session.dart';
import '../services/device_location_service.dart';
import '../widgets/custom_widgets.dart';
import '../widgets/swipe_tab_view.dart';
import 'chat_list_page.dart';
import 'match_results_page.dart';
import 'matching_page.dart';
import 'settings_page.dart';

class MainPageController extends ChangeNotifier {
  MainPageController._();

  static final MainPageController instance = MainPageController._();
  int? _requestedIndex;
  int? _selectionTarget;
  Completer<void>? _selectionCompletion;

  bool get ready => hasListeners;

  int? takeRequestedIndex() {
    final value = _requestedIndex;
    _requestedIndex = null;
    return value;
  }

  Future<void> select(int index) {
    final target = index.clamp(0, 3);
    _selectionCompletion?.complete();
    final completion = Completer<void>();
    _selectionCompletion = completion;
    _selectionTarget = target;
    _requestedIndex = target;
    notifyListeners();
    // A listener may complete the selection synchronously when the requested
    // tab is already visible. Keep the local completer instead of reading the
    // nullable field again after notifyListeners().
    return completion.future.timeout(
      const Duration(seconds: 2),
      onTimeout: () {
        if (identical(_selectionCompletion, completion)) {
          _selectionCompletion = null;
          _selectionTarget = null;
        }
      },
    );
  }

  void completeSelection(int index) {
    if (_selectionTarget != index) return;
    _selectionTarget = null;
    final completion = _selectionCompletion;
    _selectionCompletion = null;
    if (completion != null && !completion.isCompleted) completion.complete();
  }
}

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> with WidgetsBindingObserver {
  final GlobalKey<ChatListPageState> _chatListKey = GlobalKey();
  final DeviceLocationService _deviceLocation = DeviceLocationService.instance;
  final AppDataCoordinator _dataCoordinator = AppDataCoordinator.instance;
  final int _sessionEpoch = AppSession.instance.epoch;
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
    MainPageController.instance.addListener(_handleExternalSelection);
    unawaited(_refreshLocationOnEntry());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final userId = AppSession.instance.userId;
      if (userId != null &&
          AppSession.instance.profileReady &&
          AppSession.instance.epoch == _sessionEpoch) {
        unawaited(
          _dataCoordinator
              .warmUp(userId: userId, sessionEpoch: _sessionEpoch)
              .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
        );
      }
    });
  }

  void _handleExternalSelection() {
    final index = MainPageController.instance.takeRequestedIndex();
    if (index != null && mounted) _onItemTapped(index);
  }

  Future<void> _refreshLocationOnEntry() async {
    final userId = AppSession.instance.userId;
    if (userId != null) await _deviceLocation.refreshOnAppEntry(userId);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_deviceLocation.refreshIfEnabled());
      final userId = AppSession.instance.userId;
      if (userId != null && AppSession.instance.profileReady) {
        unawaited(
          _dataCoordinator
              .refreshIfStale(userId, AppSession.instance.epoch)
              .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
        );
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    MainPageController.instance.removeListener(_handleExternalSelection);
    super.dispose();
  }

  void _onItemTapped(int index) {
    if (_selectedIndex == index) {
      if (index == 0) _chatListKey.currentState?.refreshFromParent();
      MainPageController.instance.completeSelection(index);
      return;
    }
    setState(() {
      if (index == 0 && _selectedIndex != 0) {
        _chatListKey.currentState?.refreshFromParent();
      }
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    // The common watercolor background stays fixed while tab content slides.
    final isOtter = DreamyColors.isEtherealDrift(context);
    return Scaffold(
      extendBody: true,
      backgroundColor: isOtter
          ? Colors.transparent
          : Theme.of(context).scaffoldBackgroundColor,
      body: SharedDreamyBackground(
        child: ScrollConfiguration(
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
                  onTransitionCompleted:
                      MainPageController.instance.completeSelection,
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
                      assetPath: 'assets/images/navbar_messages.webp',
                      label: '聊天',
                      voiceAnchorId: 'voice.nav.chat',
                    ),
                    FloatingNavItem(
                      assetPath: 'assets/images/navbar_heart.webp',
                      label: '配對',
                      voiceAnchorId: 'voice.nav.matching',
                    ),
                    FloatingNavItem(
                      assetPath: 'assets/images/navbar_profile.webp',
                      label: '個人',
                      voiceAnchorId: 'voice.nav.profile',
                    ),
                    FloatingNavItem(
                      assetPath: 'assets/images/otter_mascot_2.webp',
                      label: '設定',
                      voiceAnchorId: 'voice.nav.settings',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
