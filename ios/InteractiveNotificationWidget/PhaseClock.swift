//
//  PhaseClock.swift
//  InteractiveNotificationWidget
//
//  Created by Maximilian Matisan on 28.12.26.
//

import SwiftUI

/// One of the two times shown side by side during a pomodoro: the work phase
/// or the break after it.
struct PhaseClock {
    enum Progress {
        /// Drawn by the system, which waits at the full time until the range
        /// begins and stays at 0:00 after it.
        case running(ClosedRange<Date>)
        case still(elapsed: Int, total: Int)
        /// The user doesn't want to see the time.
        case hidden
    }

    let icon: String
    let label: String
    let progress: Progress

    /// Work and break of the activity [id], or nil if it shows a single time
    /// (stopwatch, flowtime or a pomodoro without a break).
    static func pair(id: String) -> (work: PhaseClock, rest: PhaseClock)? {
        let breakSeconds = SharedTimerState.breakSeconds(id: id)
        guard breakSeconds > 0 else { return nil }

        let store = SharedTimerState.defaults
        let isBreak = store.bool(forKey: SharedTimerState.key(id, "isBreak"))
        let hideTime = store.bool(forKey: SharedTimerState.key(id, "hideTime"))
        let elapsed = SharedTimerState.accumulatedSeconds(id: id)
        let phaseSeconds = SharedTimerState.phaseSeconds(id: id)
        let end = SharedTimerState.phaseEnd(id: id)

        let current: Progress = SharedTimerState.isPaused(id: id)
            ? .still(elapsed: elapsed, total: phaseSeconds)
            : .running(end.addingTimeInterval(-Double(phaseSeconds))...end)

        let work: Progress
        let rest: Progress
        if isBreak {
            work = .still(elapsed: 1, total: 1)
            rest = current
        } else {
            work = hideTime ? .hidden : current
            rest = SharedTimerState.isPaused(id: id)
                ? .still(elapsed: 0, total: breakSeconds)
                : .running(end...end.addingTimeInterval(Double(breakSeconds)))
        }
        return (
            PhaseClock(
                icon: "📚",
                label: store.string(forKey: SharedTimerState.key(id, "workLabel")) ?? "",
                progress: work
            ),
            PhaseClock(
                icon: "☕️",
                label: store.string(forKey: SharedTimerState.key(id, "breakLabel")) ?? "",
                progress: rest
            )
        )
    }

    var time: Text {
        switch progress {
        case .running(let range):
            Text(timerInterval: range, countsDown: true)
        case .still(let elapsed, let total):
            Text(formatTime(seconds: max(0, total - elapsed)))
        case .hidden:
            Text("•••")
        }
    }

    /// Fills up while the phase runs, so the two bars fill one after the other.
    @ViewBuilder
    var bar: some View {
        switch progress {
        case .running(let range):
            ProgressView(timerInterval: range, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
        case .still(let elapsed, let total):
            ProgressView(value: Double(min(elapsed, total)), total: Double(max(total, 1)))
        case .hidden:
            ProgressView(value: 0)
        }
    }
}

func formatTime(seconds: Int) -> String {
    let hs = seconds / 60 / 60
    let mins = (seconds / 60) % 60
    let secs = seconds % 60

    if hs <= 0 {
        return String(format: "%d:%02d", mins, secs)
    } else {
        return String(format: "%d:%02d:%02d", hs, mins, secs)
    }
}
