import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'custom_widgets/dreamy_colors.dart';

/// Validate links from historical and current Ayue message metadata.
Uri? ayueSourceUri(Object? value) {
  if (value is! String || value.trim().length > 2000) return null;
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  final host = uri.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
  if (!host.contains('.') ||
      host.contains(':') ||
      host == 'localhost' ||
      host.endsWith('.localhost') ||
      host.endsWith('.local') ||
      RegExp(r'^[0-9.]+$').hasMatch(host)) {
    return null;
  }
  return uri;
}

class AyueSourceLink {
  final String title;
  final Uri uri;

  const AyueSourceLink({required this.title, required this.uri});
}

List<AyueSourceLink> parseAyueSources(Object? rawSources) {
  if (rawSources is! List) return const [];
  final sources = <AyueSourceLink>[];
  final seen = <String>{};
  for (final raw in rawSources.whereType<Map>().take(20)) {
    final uri = ayueSourceUri(raw['url']);
    if (uri == null) continue;
    final key = uri.replace(fragment: '').toString();
    if (!seen.add(key)) continue;
    final rawTitle = raw['title']?.toString().trim() ?? '';
    final title = rawTitle.isEmpty ? uri.host : rawTitle;
    sources.add(
      AyueSourceLink(
        title: String.fromCharCodes(title.runes.take(140)),
        uri: uri,
      ),
    );
    if (sources.length == 5) break;
  }
  return sources;
}

class AyueSourcesSurface extends StatefulWidget {
  final Object? sources;
  final Future<bool> Function(Uri)? openSource;

  const AyueSourcesSurface({super.key, required this.sources, this.openSource});

  @override
  State<AyueSourcesSurface> createState() => _AyueSourcesSurfaceState();
}

class _AyueSourcesSurfaceState extends State<AyueSourcesSurface> {
  bool _expanded = false;

  Future<void> _open(Uri uri) async {
    var opened = false;
    try {
      opened =
          await (widget.openSource?.call(uri) ??
              launchUrl(
                uri,
                mode: kIsWeb
                    ? LaunchMode.platformDefault
                    : LaunchMode.externalApplication,
                webOnlyWindowName: '_blank',
              ));
    } catch (_) {
      // Opening an external source must never interrupt the chat surface.
    }
    if (!opened && mounted) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('目前無法開啟這個參考來源，請稍後再試。')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final sources = parseAyueSources(widget.sources);
    if (sources.isEmpty) return const SizedBox.shrink();
    final foreground = DreamyColors.textPrimaryColor(context);
    final secondary = DreamyColors.textSubColor(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: DreamyColors.brand(context).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: foreground.withValues(alpha: 0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Icon(Icons.link_rounded, size: 17, color: foreground),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '參考來源 · ${sources.length}',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 20,
                    color: secondary,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) const SizedBox(height: 4),
          if (_expanded)
            for (final source in sources)
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _open(source.uri),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              source.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: foreground,
                                    decoration: TextDecoration.underline,
                                    decorationColor: foreground.withValues(
                                      alpha: 0.45,
                                    ),
                                  ),
                            ),
                            Text(
                              source.uri.host,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(
                                context,
                              ).textTheme.bodySmall?.copyWith(color: secondary),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.open_in_new_rounded,
                        size: 16,
                        color: secondary,
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
