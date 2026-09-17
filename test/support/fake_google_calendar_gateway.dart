import 'package:dating_app/services/ayue_v3_api_service.dart';
import 'package:dating_app/services/google_calendar_api_service.dart';

class FakeGoogleCalendarGateway implements GoogleCalendarGateway {
  FakeGoogleCalendarGateway({
    this.status = const GoogleCalendarConnectionStatus(
      state: GoogleCalendarConnectionState.unavailable,
      connected: false,
    ),
    this.events = const <AyueCalendarEvent>[],
    Uri? authorizationUri,
    this.fetchedAt,
  }) : authorizationUri =
           authorizationUri ??
           Uri.parse('https://accounts.google.com/o/oauth2/v2/auth');

  GoogleCalendarConnectionStatus status;
  List<AyueCalendarEvent> events;
  Uri authorizationUri;
  DateTime? fetchedAt;
  Object? statusError;
  Object? eventsError;
  int statusCalls = 0;
  int eventCalls = 0;
  int authorizationCalls = 0;
  int disconnectCalls = 0;

  @override
  Future<GoogleCalendarConnectionStatus> getStatus() async {
    statusCalls++;
    final error = statusError;
    if (error != null) throw error;
    return status;
  }

  @override
  Future<Uri> beginAuthorization() async {
    authorizationCalls++;
    return authorizationUri;
  }

  @override
  Future<GoogleCalendarEventsPage> getEvents({
    required DateTime from,
    required DateTime to,
  }) async {
    eventCalls++;
    final error = eventsError;
    if (error != null) throw error;
    return GoogleCalendarEventsPage(
      events: events,
      fetchedAt: fetchedAt,
      truncated: false,
    );
  }

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
    status = const GoogleCalendarConnectionStatus.disconnected();
  }
}
