import 'dart:async';
import 'dart:math' as math;

import 'package:dating_app/theme/app_typography.dart';
import 'package:flutter/material.dart';

import '../services/ayue_v3_api_service.dart';
import 'custom_widgets.dart';

/// A location input backed by the server's Google Places API (New) proxy.
///
/// The field keeps the provider session token alive for the autocomplete and
/// details requests that belong to one selection, while still allowing users
/// to submit free-form locations when Places is unavailable.
class GooglePlaceSearchField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String hint;

  const GooglePlaceSearchField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
  });

  @override
  State<GooglePlaceSearchField> createState() => _GooglePlaceSearchFieldState();
}

class _GooglePlaceSearchFieldState extends State<GooglePlaceSearchField> {
  final AyueV3ApiService _placesService = AyueV3ApiService();
  Timer? _searchTimer;
  int _searchEpoch = 0;
  bool _suppressSearch = false;
  String? _placeSessionToken;
  bool _searching = false;
  bool _hadNoResults = false;
  String? _searchError;
  List<Map<String, dynamic>> _suggestions = const [];

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_scheduleSearch);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SystemInputField(
                controller: widget.controller,
                label: widget.label,
                hint: widget.hint,
                minLines: 2,
                maxLines: 2,
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              key: const ValueKey('date-place-search-location'),
              tooltip: '使用 Google Maps 搜尋地點',
              visualDensity: VisualDensity.compact,
              onPressed: () => _scheduleSearch(immediate: true),
              icon: const Icon(Icons.search_rounded, size: 20),
            ),
          ],
        ),
        if (_searching)
          Padding(
            padding: const EdgeInsets.only(top: 5, left: 4),
            child: Text(
              '正在透過 Google Places API (New) 搜尋…',
              style: TextStyle(
                color: DreamyColors.textSubColor(context),
                fontSize: AppFontSize.small,
              ),
            ),
          ),
        if (_searchError != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    _searchError!,
                    style: const TextStyle(
                      color: Color(0xFFB14F49),
                      fontSize: AppFontSize.small,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _scheduleSearch(immediate: true),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  child: const Text('重試'),
                ),
              ],
            ),
          ),
        if (_hadNoResults)
          Padding(
            padding: const EdgeInsets.only(top: 5, left: 4),
            child: Text(
              '找不到符合的 Google 地點，你仍可直接輸入文字。',
              style: TextStyle(
                color: DreamyColors.textSubColor(context),
                fontSize: AppFontSize.small,
              ),
            ),
          ),
        if (_suggestions.isNotEmpty) ...[
          const SizedBox(height: 5),
          Material(
            color: DreamyColors.surface(context),
            borderRadius: BorderRadius.circular(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 10, 3),
                  child: Text(
                    'Google Places API (New) 地點建議',
                    style: TextStyle(
                      color: DreamyColors.textSubColor(context),
                      fontSize: AppFontSize.small,
                    ),
                  ),
                ),
                ..._suggestions.map(_suggestionTile),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _suggestionTile(Map<String, dynamic> suggestion) {
    final name = suggestion['name']?.toString().trim() ?? '';
    final description = suggestion['description']?.toString().trim() ?? '';
    final address = suggestion['address']?.toString().trim() ?? '';
    return InkWell(
      onTap: () => _selectSuggestion(suggestion),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name.isEmpty ? description : name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: DreamyColors.textPrimaryColor(context),
                fontSize: AppFontSize.small,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (address.isNotEmpty || description.isNotEmpty)
              Text(
                address.isEmpty ? description : address,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: DreamyColors.textSubColor(context),
                  fontSize: AppFontSize.small,
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _scheduleSearch({bool immediate = false}) {
    _searchTimer?.cancel();
    if (_suppressSearch) {
      _suppressSearch = false;
      return;
    }
    final query = widget.controller.text.trim();
    final requestId = ++_searchEpoch;
    if (query.length < 2) {
      _placeSessionToken = null;
      if (mounted) {
        setState(() {
          _searching = false;
          _suggestions = const [];
          _hadNoResults = false;
          _searchError = immediate ? '請先輸入至少 2 個字再搜尋。' : null;
        });
      }
      return;
    }
    _placeSessionToken ??= _newPlaceSessionToken();
    if (mounted) {
      setState(() {
        _searching = true;
        _suggestions = const [];
        _hadNoResults = false;
        _searchError = null;
      });
    }

    Future<void> search() async {
      try {
        final suggestions = await _placesService.autocompletePlaces(
          input: query,
          sessionToken: _placeSessionToken,
        );
        if (!mounted || requestId != _searchEpoch) return;
        setState(() {
          _searching = false;
          _suggestions = suggestions.take(5).toList(growable: false);
          _hadNoResults = suggestions.isEmpty;
          _searchError = null;
        });
      } catch (error) {
        if (!mounted || requestId != _searchEpoch) return;
        setState(() {
          _searching = false;
          _suggestions = const [];
          _hadNoResults = false;
          _searchError = _searchErrorMessage(error);
        });
      }
    }

    if (immediate) {
      unawaited(search());
    } else {
      _searchTimer = Timer(
        const Duration(milliseconds: 450),
        () => unawaited(search()),
      );
    }
  }

  String _searchErrorMessage(Object error) {
    final message = error.toString();
    if (message.contains('google_places_rate_limited')) {
      return 'Google 地點搜尋目前達到請求上限，請稍後再試；你仍可直接輸入文字。';
    }
    if (message.contains('502') || message.contains('503')) {
      return '地點搜尋服務暫時無法連線，請稍後重試；你仍可直接輸入文字。';
    }
    return '目前無法取得地點建議，請稍後重試；你仍可直接輸入文字。';
  }

  void _selectSuggestion(Map<String, dynamic> suggestion) {
    _searchTimer?.cancel();
    _searchEpoch += 1;
    final name = suggestion['name']?.toString().trim() ?? '';
    final description = suggestion['description']?.toString().trim() ?? '';
    final address = suggestion['address']?.toString().trim() ?? '';
    final placeId = suggestion['place_id']?.toString().trim() ?? '';
    final sessionToken = _placeSessionToken;
    setState(() {
      _searching = true;
      _suggestions = const [];
    });
    () async {
      Map<String, dynamic>? details;
      if (placeId.isNotEmpty && sessionToken != null) {
        try {
          details = await _placesService.getPlaceDetails(
            placeId: placeId,
            sessionToken: sessionToken,
          );
        } catch (_) {
          // Keep the prediction usable if the terminating details request fails.
        }
      }
      if (!mounted) return;
      final resolved = details ?? suggestion;
      final resolvedName = resolved['name']?.toString().trim() ?? name;
      final resolvedDescription =
          resolved['description']?.toString().trim() ?? description;
      final resolvedAddress = resolved['address']?.toString().trim() ?? address;
      final location = _placeNameAndAddress(
        name: resolvedName,
        address: resolvedAddress,
        description: resolvedDescription,
      );
      if (location.isNotEmpty) {
        _suppressSearch = true;
        _setControllerText(location);
      }
      _placeSessionToken = null;
      setState(() {
        _searching = false;
        _suggestions = const [];
        _hadNoResults = false;
        _searchError = null;
      });
    }();
  }

  String _placeNameAndAddress({
    required String name,
    required String address,
    required String description,
  }) {
    final details = address.isNotEmpty ? address : description;
    if (name.isEmpty) return details;
    if (details.isEmpty || details == name) return name;
    if (details.contains(name)) return details;
    return '$name\n$details';
  }

  void _setControllerText(String value) {
    widget.controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  String _newPlaceSessionToken() {
    final random = math.Random.secure();
    final suffix = List.generate(
      16,
      (_) => random.nextInt(36).toRadixString(36),
    ).join();
    return '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-$suffix';
  }

  @override
  void dispose() {
    widget.controller.removeListener(_scheduleSearch);
    _searchTimer?.cancel();
    _placeSessionToken = null;
    _placesService.dispose();
    super.dispose();
  }
}
