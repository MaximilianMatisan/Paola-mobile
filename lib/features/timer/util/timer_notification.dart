// Ongoing notification that mirrors the study timer on the lock screen and in the status bar for android
// drawn by system chronometer so app doesn't have to update it every second
//
// When a pomodoro phase or break ends, a separate alert notification is shown.
// If a counting-up timer runs for hours, a reminder asks whether it should
// still be running. Both work on Android and iOS.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:paola_mobile/core/l10n/app_language.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

/// Phase whose end is announced by [TimerNotification.scheduleEnds].
/// Each has its own notification id, so starting the break doesn't replace
/// the "Pomodoro finished" alert that was just shown.
enum TimerPhase {
  work(2),
  breakTime(3);

  final int alertId;
  const TimerPhase(this.alertId);
}

/// Alert for the end of [phase], shown [delay] after the current phase ends:
/// zero for the current phase itself, the break length for the break after it.
typedef EndAlert = ({
  TimerPhase phase,
  Duration delay,
  String title,
  String body,
});

enum NotificationStatus { allowed, appBlocked, channelBlocked }

/// Thrown when the timer notification can't be shown because notifications
/// are blocked.
class NotificationsBlocked implements Exception {
  final NotificationStatus status;
  NotificationsBlocked(this.status);

  @override
  String toString() => status == NotificationStatus.appBlocked
      ? AppLanguage.t.notificationsOffApp
      : AppLanguage.t.notificationsOffTimer;
}

class TimerNotification {
  static const _id = 1;
  static const _channelId = 'study_timer';
  static const _alertChannelId = 'timer_alerts';
  static const _reminderId = 4;

  /// How long a timer runs without a pause before [scheduleReminder] fires.
  static const reminderAfter = Duration(hours: 4);
  static final _plugin = FlutterLocalNotificationsPlugin();
  static const _settings = MethodChannel('paola/notification_settings');
  static bool _ready = false;

  /// The plugin is set up (Android and iOS). The permission, the end alerts
  /// and the reminder work on both, the rest only on Android ([_ready]).
  static bool _initialized = false;

  /// TODO momentan nur für android
  static bool get supported => Platform.isAndroid;

  static AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  static IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  static Future<void>? _permission;

  // End alerts are changed one after another, so pausing right after the start
  // (or while the permission dialog is open) can't be overtaken by scheduling.
  static Future<void> _endQueue = Future.value();

  /// Called once the plugin was initialized (see core/util/notifications.dart).
  static void init() {
    if (Platform.isAndroid) _ready = true;
    _initialized = true;
  }

  static Future<void> requestPermission() => _permission = _requestPermission();

  static Future<void> _requestPermission() async {
    if (!_initialized) return;
    await _android?.requestNotificationsPermission();
    await _ios?.requestPermissions(alert: true, sound: true, badge: true);
  }

  /// Whether the system will actually show the timer notifications.
  static Future<NotificationStatus> status() async {
    if (!_initialized) return NotificationStatus.allowed;
    if (await _ios?.checkPermissions() case final permissions?) {
      return permissions.isEnabled
          ? NotificationStatus.allowed
          : NotificationStatus.appBlocked;
    }
    if (!_ready) return NotificationStatus.allowed;
    final android = _android;
    if (await android?.areNotificationsEnabled() == false) {
      return NotificationStatus.appBlocked;
    }
    // Channels only exist after their first notification was posted.
    final channels = await android?.getNotificationChannels() ?? const [];
    final blocked = channels.any(
      (c) =>
          (c.id == _channelId || c.id == _alertChannelId) &&
          c.importance == Importance.none,
    );
    return blocked
        ? NotificationStatus.channelBlocked
        : NotificationStatus.allowed;
  }

  static Future<NotificationStatus> allow() async {
    if (!_ready) return NotificationStatus.allowed;
    await requestPermission();
    final result = await status();
    if (result != NotificationStatus.allowed) {
      await _settings.invokeMethod<void>('open');
    }
    return result;
  }

  /// Counts down to [end]; the notification disappears when it is reached.
  static Future<void> countdown(String title, DateTime end) => _show(
    title,
    when: end,
    countDown: true,
    timeout: end.difference(DateTime.now()),
  );

  /// Counts up from [start].
  static Future<void> stopwatch(String title, DateTime start) =>
      _show(title, when: start, countDown: false);

  /// Static notification while the timer is paused.
  static Future<void> paused(String title, String time) =>
      _show(title, body: AppLanguage.t.pausedAt(time));

  /// Removes the timer notification and the pending reminder.
  static Future<void> cancel() async {
    await cancelReminder();
    if (_ready) await _plugin.cancel(id: _id);
  }

  /// Shows [alerts] with sound, relative to [phaseEnd]. The alert for a break
  /// is scheduled together with the work before it, since iOS suspends the app
  /// in the background and nothing could schedule it once the break starts.
  static Future<void> scheduleEnds(DateTime phaseEnd, List<EndAlert> alerts) =>
      _changeEnds(() async {
        await _permission;
        // Blocked: nothing would show; on Android [_show] reports it.
        if (await status() != NotificationStatus.allowed) return;
        for (final (:phase, :delay, :title, :body) in alerts) {
          final at = phaseEnd.add(delay);
          // The permission dialog may have been open for that long.
          if (!at.isAfter(DateTime.now())) continue;
          await _schedule(phase.alertId, at, title, body);
        }
      });

  /// Cancels the end alert of [phase], or of both phases (paused or
  /// discarded timer).
  static Future<void> cancelEnd([TimerPhase? phase]) => _changeEnds(() async {
    for (final p in phase == null ? TimerPhase.values : [phase]) {
      await _plugin.cancel(id: p.alertId);
    }
  });

  static Future<void> _changeEnds(Future<void> Function() change) {
    if (!_initialized) return Future.value();
    final result = _endQueue.then((_) => change());
    _endQueue = result.catchError((Object _) {});
    return result;
  }

  /// Asks at [at] whether the timer should still be running, in case the
  /// user forgot to stop it. Replaces an earlier reminder.
  static Future<void> scheduleReminder(DateTime at) async {
    if (!_initialized || !at.isAfter(DateTime.now())) return;
    await _permission;
    if (await status() != NotificationStatus.allowed) return;
    final t = AppLanguage.t;
    await _schedule(
      _reminderId,
      at,
      t.stillRunningTitle,
      t.stillRunningBody(reminderAfter.inHours),
    );
  }

  static Future<void> cancelReminder() async {
    if (_initialized) await _plugin.cancel(id: _reminderId);
  }

  /// Shows an alert with sound at [at]; on iOS with the defaults set in
  /// core/util/notifications.dart.
  static Future<void> _schedule(
    int id,
    DateTime at,
    String title,
    String body,
  ) async {
    // Exact alarms are granted via USE_EXACT_ALARM in the manifest; if the
    // system still refuses, the alert may arrive a little late.
    final exact = await _android?.canScheduleExactNotifications() ?? false;
    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(at, tz.UTC),
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _alertChannelId,
          AppLanguage.t.channelAlerts,
          channelDescription: AppLanguage.t.channelAlertsDesc,
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          category: AndroidNotificationCategory.alarm,
          autoCancel: true,
        ),
      ),
    );
  }

  /// Throws if the notification can't be shown, so the caller can report it.
  static Future<void> _show(
    String title, {
    String? body,
    DateTime? when,
    bool countDown = false,
    Duration? timeout,
  }) async {
    if (!Platform.isAndroid) return;
    if (!_ready) throw StateError('notifications not initialized');
    await _permission;
    final current = await status();
    if (current != NotificationStatus.allowed) {
      throw NotificationsBlocked(current);
    }
    await _plugin.show(
      id: _id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          AppLanguage.t.channelTimer,
          channelDescription: AppLanguage.t.channelTimerDesc,
          playSound: false,
          enableVibration: false,
          onlyAlertOnce: true,
          ongoing: true,
          autoCancel: false,
          visibility: NotificationVisibility.public,
          category: AndroidNotificationCategory.stopwatch,
          showWhen: when != null,
          when: when?.millisecondsSinceEpoch,
          usesChronometer: when != null,
          chronometerCountDown: countDown,
          timeoutAfter: timeout?.inMilliseconds,
        ),
      ),
    );
  }
}
