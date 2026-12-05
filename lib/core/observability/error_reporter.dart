import 'package:sentry_flutter/sentry_flutter.dart';

import 'sentry_settings.dart';

import 'package:slnews_mobile/core/utils/app_log.dart';

/// Reports an unexpected error to Sentry when the build has a DSN.
///
/// Every failure is also logged locally, so a build without reporting still says
/// what happened. Callers pass a short `where` tag instead of a sentence: it is
/// what makes `list.filter(tag:where:sync)` useful in the Sentry UI.
void reportError(Object error, {StackTrace? stackTrace, String? where}) {
  AppLog.debug('SLNews error${where == null ? '' : ' [$where]'}: $error');
  if (!SentrySettings.fromEnvironment().isEnabled) return;

  Sentry.captureException(
    error,
    stackTrace: stackTrace,
    withScope: (Scope scope) {
      if (where != null) scope.setTag('where', where);
    },
  );
}

/// Sends a harmless event so a configured project can be verified by hand.
///
/// Reachable in debug builds or an explicit `SENTRY_VERIFY` release candidate.
Future<String?> sendTestEvent() async {
  if (!SentrySettings.fromEnvironment().isEnabled) return null;
  final sentryId = await Sentry.captureMessage(
    'SLNews release verification',
    level: SentryLevel.info,
    withScope: (Scope scope) {
      scope.setTag('verification', 'release');
      scope.setTag('verification_kind', 'message');
    },
  );
  return _idOrNull(sentryId);
}

/// Throws and captures a deliberate exception, the workflow Sentry's Flutter guide
/// recommends for verifying a project end to end.
Future<String?> sendTestException() async {
  if (!SentrySettings.fromEnvironment().isEnabled) return null;
  try {
    throw StateError('This is test exception');
  } catch (error, stackTrace) {
    final sentryId = await Sentry.captureException(
      error,
      stackTrace: stackTrace,
      withScope: (Scope scope) {
        scope.setTag('verification', 'release');
        scope.setTag('verification_kind', 'exception');
      },
    );
    return _idOrNull(sentryId);
  }
}

/// Sentry returns an all-zero id when the SDK dropped the event; treat that as a
/// failure rather than showing a bogus "sent" id.
String? _idOrNull(SentryId id) => id == SentryId.empty() ? null : id.toString();
