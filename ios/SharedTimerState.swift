//
//  SharedTimerState.swift
//  Runner
//
//  Created by Maximilian Matisan on 18.08.26.
//

import Foundation
import ActivityKit
import UserNotifications

enum SharedTimerState {
    static let appGroupId = "group.maxi.test.interactivenotification.a"
    static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupId)!
    }
    
    static func key(_ activityId: String, _ name: String) -> String {
        "\(activityId)_\(name)"
    }
    
    static func isPaused(id: String) -> Bool {
        defaults.bool(forKey: key(id, "isPaused"))
    }
    static func accumulatedSeconds(id: String) -> Int {
        Int(defaults.string(forKey: key(id,"accumulatedSeconds")) ?? "0") ?? 0
    }
    static func currentSegmentStartTime(id: String) -> Int {
        Int(defaults.string(forKey: key(id, "currentSegmentStartTimeMs")) ?? "0") ?? 0
    }
    
    static func totalSeconds(id: String) -> Int {
        if (isPaused(id: id)) {
            return accumulatedSeconds(id: id)
        }
        let currentTimeMs = Int(Date().timeIntervalSince1970 * 1000)
        return accumulatedSeconds(id: id) + ((currentTimeMs - currentSegmentStartTime(id: id))/1000)
        
    }
    
    static func toggle(id: String) async {
        // Once the phase is over the next one is already running, and Flutter
        // ignores the toggle. Its alert has to stay as well.
        let phaseOver = remainingSeconds(id: id) <= 0
        if (isPaused(id: id)) {
            resumeTimer(id: id)
            if !phaseOver { await scheduleEndAlerts(id: id) }
        } else {
            pauseTimer(id: id)
            if !phaseOver { cancelEndAlerts(id: id) }
        }
    }

    // MARK: End alerts
    // Flutter schedules the alerts for the end of a phase (TimerNotification in
    // Dart) but is suspended on the lock screen, so the buttons there move or
    // cancel them. The ids are the ones Flutter uses, so it replaces these
    // alerts when it comes back.

    private static func endAlerts(id: String) -> [[String: Any]] {
        defaults.array(forKey: key(id, "endAlerts")) as? [[String: Any]] ?? []
    }

    private static func remainingSeconds(id: String) -> Int {
        let phase = Int(defaults.string(forKey: key(id, "phaseSeconds")) ?? "0") ?? 0
        return phase - totalSeconds(id: id)
    }

    static func cancelEndAlerts(id: String) {
        let ids = endAlerts(id: id).compactMap { $0["id"] as? Int }.map(String.init)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    // The app still counts as in the foreground while the lock screen is lit.
    // flutter_local_notifications then decides whether an alert is shown, and
    // hides every alert that doesn't carry its own keys.
    private static func presentationOptions(alertId: Int) -> [String: Any] {
        [
            "NotificationId": alertId,
            "payload": "",
            "presentAlert": true,
            "presentSound": true,
            "presentBadge": false,
            "presentBanner": true,
            "presentList": true,
        ]
    }

    private static func scheduleEndAlerts(id: String) async {
        let remaining = remainingSeconds(id: id)
        for alert in endAlerts(id: id) {
            guard let alertId = alert["id"] as? Int,
                  let delay = alert["delaySeconds"] as? Int,
                  remaining + delay > 0
            else { continue }
            let content = UNMutableNotificationContent()
            content.title = alert["title"] as? String ?? ""
            content.body = alert["body"] as? String ?? ""
            content.sound = .default
            content.userInfo = presentationOptions(alertId: alertId)
            // Fails if notifications are turned off; the timer works without.
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(
                identifier: String(alertId),
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(
                    timeInterval: TimeInterval(remaining + delay),
                    repeats: false
                )
            ))
        }
    }

    // The final state alone loses pauses that also ended on the lock screen.
    private static let changesKey = "pendingTimerChanges"
    private static let finishedAtKey = "pendingFinishedAtMs"
    private static let moodKey = "pendingSelfAssessmentMood"
    private static let discardedKey = "pendingBreakDiscarded"

    private static func recordChange(paused: Bool, atMs: Int) {
        var changes = defaults.array(forKey: changesKey) ?? []
        changes.append(["paused": paused, "atMs": atMs] as [String: Any])
        defaults.set(changes, forKey: changesKey)
    }

    // Read the changes together with a possible stop and rating, even if
    // the Live Activity has already ended by the time Flutter resumes.
    static func consumeTimerUpdate() -> [String: Any] {
        let store = defaults
        var update: [String: Any] = [:]
        for key in [changesKey, finishedAtKey, moodKey, discardedKey] {
            update[key] = store.object(forKey: key)
            store.removeObject(forKey: key)
        }
        store.removeObject(forKey: "pendingFinishedSeconds")
        return update
    }

    static func pauseTimer(id: String) {
        let currentTimeMs = Int(Date().timeIntervalSince1970 * 1000)
        
        defaults.set(String(totalSeconds(id: id)), forKey: key(id, "accumulatedSeconds"))
        defaults.set(String(currentTimeMs), forKey: key(id, "currentSegmentStartTimeMs"))
        defaults.set(true, forKey: key(id, "isPaused"))
        recordChange(paused: true, atMs: currentTimeMs)
    }
    private static func resumeTimer(id: String) {
        let currentTimeMs = Int(Date().timeIntervalSince1970 * 1000)
        
        defaults.set(String(currentTimeMs), forKey: key(id, "currentSegmentStartTimeMs"))
        defaults.set(false, forKey: key(id, "isPaused"))
        recordChange(paused: false, atMs: currentTimeMs)
    }
    
    static func safeFinalTime(id: String) {
        defaults.set(String(totalSeconds(id: id)), forKey: "pendingFinishedSeconds")
        defaults.set(currentSegmentStartTime(id: id), forKey: finishedAtKey)
    }
    
    static func safeBreakDiscarded() {
        defaults.set(true, forKey: discardedKey)
    }

    static func safeSelfAssessment(id: String, moodString: String) {
        defaults.set(moodString, forKey: moodKey)
    }
    
    @available(iOS 16.1, *)
    static func refresh(id: String) async {
        for activity in Activity<LiveActivitiesAppAttributes>.activities
        where activity.attributes.id.uuidString == id {
            await activity.update(
                ActivityContent(state: LiveActivitiesAppAttributes.ContentState(), staleDate: nil)
            )
        }
    }
    
    @available(iOS 16.1, *)
    static func end(id: String) async {
        for activity in Activity<LiveActivitiesAppAttributes>.activities
        where activity.attributes.id.uuidString == id {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
