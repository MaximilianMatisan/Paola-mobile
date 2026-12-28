//
//  InteractiveNotificationWidgetLiveActivity.swift
//  InteractiveNotificationWidget
//
//  Created by Maximilian Matisan on 10.08.26.
//

import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents


// Create shared default with custom group
let sharedDefault = UserDefaults(suiteName: "group.maxi.test.interactivenotification.a")!

let DEFAULT_PADDING = 10.0;
let DEFAULT_CORNER_RADIUS = DEFAULT_PADDING;

struct InteractiveNotificationWidgetLiveActivity: Widget {
    
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveActivitiesAppAttributes.self) { context in
            let timerEnded = sharedDefault.object(forKey: "pendingFinishedSeconds") != nil
            
            if timerEnded {
                createLockscreenSelfAssessment(context: context)
            } else {
                createLockscreenTimerLiveActivity(context: context)
            }

        } dynamicIsland: { context in
            
            let backgroundColor = getBackgroundColor(context: context)
            let shownTime = getShownTime(context: context)
            let icon = getIcon(context: context)
            let textColor = getTextColor(context: context)
            let containerColor = getContainerColor(context: context)
            let clocks = PhaseClock.pair(id: context.attributes.id.uuidString)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if clocks == nil { Text(icon).font(.title) }
                }
                DynamicIslandExpandedRegion(.center) {
                    if clocks == nil {
                        VStack {
                            Text(getTitle(context: context)).font(.title3)
                            shownTime
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let clocks {
                        createPhaseClocks(clocks, textColor: textColor, containerColor: containerColor)
                            // Keeps clear of the island's round corners.
                            .padding([.horizontal, .bottom], 6)
                    }
                }
            } compactLeading: {
                if let clocks {
                    createCompactClock(clocks.work)
                } else {
                    Text(icon)
                }
            } compactTrailing: {
                if let clocks {
                    createCompactClock(clocks.rest)
                } else {
                    shownTime.monospacedDigit()
                }
            } minimal: {
                Text(icon)
            }
            .keylineTint(backgroundColor)
        }
    }
    
    func createLockscreenTimerLiveActivity(context: ActivityViewContext<LiveActivitiesAppAttributes>) -> some View {
        let backgroundColor = getBackgroundColor(context: context)
        let containerColor = getContainerColor(context: context)
        let textColor = getTextColor(context: context)
        let isPaused = sharedDefault.bool(forKey: context.attributes.prefixedKey("isPaused"))
        let isBreak = sharedDefault.bool(forKey: context.attributes.prefixedKey("isBreak"))

        let activityID = context.attributes.id.uuidString

        let buttons = createTimerLiveActivityButtons(
            activityID: activityID,
            isPaused: isPaused,
            isBreak: isBreak,
            textColor: textColor,
            containerColor: containerColor
        )

        return Group {
            if let clocks = PhaseClock.pair(id: activityID) {
                HStack(spacing: DEFAULT_PADDING) {
                    createPhaseClocks(clocks, textColor: textColor, containerColor: containerColor)
                    buttons
                }.padding(DEFAULT_PADDING)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(getIcon(context: context)) \(getTitle(context: context))")
                        .font(.subheadline)
                        .bold()
                        .foregroundStyle(textColor)
                        .padding(EdgeInsets(
                            top: DEFAULT_PADDING,
                            leading: DEFAULT_PADDING * 2,
                            bottom: 0,
                            trailing: DEFAULT_PADDING * 2
                        ))
                    HStack{
                        getShownTime(context: context)
                            .monospacedDigit()
                            .padding(DEFAULT_PADDING)
                            .background(
                                RoundedRectangle(cornerRadius: 2*DEFAULT_CORNER_RADIUS)
                                    .fill(containerColor)
                            )
                        Spacer()
                        buttons
                    }.padding(DEFAULT_PADDING)
                }
            }
        }
        .activityBackgroundTint(backgroundColor)
        .activitySystemActionForegroundColor(Color.black)
    }
    func createTimerLiveActivityButtons(
        activityID: String,
        isPaused: Bool,
        isBreak: Bool,
        textColor: Color,
        containerColor: Color
    ) -> some View {

        let toggleIcon = isPaused ? "play.fill" : "pause.fill"
        return HStack {
            createButton(
                textColor: textColor,
                containerColor: containerColor,
                buttonIcon: .system(toggleIcon),
                intent: ToggleTimerIntent(activityId: activityID)
            )
            if isBreak {
                createButton(
                    textColor: textColor,
                    containerColor: containerColor,
                    buttonIcon: .system("xmark.circle.fill"),
                    intent: DiscardBreakIntent(activityId: activityID)
                )
            } else {
                createButton(
                    textColor: textColor,
                    containerColor: containerColor,
                    buttonIcon: .system("stop.fill"),
                    intent: EndTimerIntent(activityId: activityID)
                )
            }
        }
    }
    func createButton(
        textColor: Color,
        containerColor: Color,
        buttonIcon: ButtonIcon,
        intent: any AppIntent
    ) -> some View  {
        return Button(intent: intent) {
            buttonIcon.view(size: 20)
                .padding(DEFAULT_PADDING)
                .foregroundColor(textColor)
                .background(containerColor,
                        in: RoundedRectangle(cornerRadius: DEFAULT_CORNER_RADIUS)
                )
        }
        .buttonStyle(.plain)
    }

    func getShownTime(context: ActivityViewContext<LiveActivitiesAppAttributes>) -> Text {
        if sharedDefault.bool(forKey: context.attributes.prefixedKey("hideTime")) {
            return Text("Paola Timer")
                .font(.title)
                .bold()
                .foregroundStyle(getTextColor(context: context))
        }

        let currentSegmentStartTime = Int(sharedDefault.string(forKey: context.attributes.prefixedKey("currentSegmentStartTimeMs")) ?? "0") ?? 0
        let accumulatedSeconds = Int(sharedDefault.string(forKey: context.attributes.prefixedKey("accumulatedSeconds")) ?? "0") ?? 0
        let isPaused = sharedDefault.bool(forKey: context.attributes.prefixedKey("isPaused"))
        let countsDown = sharedDefault.bool(forKey: context.attributes.prefixedKey("countsDown"))
        let phaseSeconds = Int(sharedDefault.string(forKey: context.attributes.prefixedKey("phaseSeconds")) ?? "0") ?? 0

        let tempStart = Date(timeIntervalSince1970: Double(currentSegmentStartTime)/1000).addingTimeInterval(-Double(accumulatedSeconds))

        let shownText = if (countsDown && isPaused) {
            Text(formatTime(seconds: max(0, phaseSeconds - accumulatedSeconds)))
        } else if (countsDown) {
            // Stops at 0:00 if the phase ends while the app is in the background.
            Text(timerInterval: tempStart...tempStart.addingTimeInterval(Double(phaseSeconds)), countsDown: true)
        } else if (isPaused) {
            Text(formatTime(seconds: accumulatedSeconds))
        } else {
            Text(timerInterval: tempStart...Date.distantFuture, countsDown: false)
        }
        
        return shownText
            .font(.title)
            .bold()
            .foregroundStyle(getTextColor(context: context))
        
    }

    /// The timer text takes all the width it gets, so the island needs a limit.
    func createCompactClock(_ clock: PhaseClock) -> some View {
        HStack(spacing: 2) {
            Text(clock.icon)
            clock.time.monospacedDigit().frame(maxWidth: 38)
        }
        .font(.caption2)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    /// Work and break next to each other, each with its bar.
    func createPhaseClocks(
        _ clocks: (work: PhaseClock, rest: PhaseClock),
        textColor: Color,
        containerColor: Color
    ) -> some View {
        HStack(spacing: DEFAULT_PADDING) {
            createPhaseClock(clocks.work, textColor: textColor, containerColor: containerColor)
            createPhaseClock(clocks.rest, textColor: textColor, containerColor: containerColor)
        }
    }
    func createPhaseClock(_ clock: PhaseClock, textColor: Color, containerColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(clock.icon) \(clock.label)")
                .font(.caption)
                .bold()
            clock.time
                .font(.title2)
                .bold()
                .monospacedDigit()
            clock.bar
                .progressViewStyle(.linear)
                .tint(textColor)
                // A running bar would otherwise take more height than a still one.
                .frame(height: 6)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(textColor)
        .padding(DEFAULT_PADDING)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(containerColor, in: RoundedRectangle(cornerRadius: 1.5 * DEFAULT_CORNER_RADIUS))
    }

    func createLockscreenSelfAssessment(context: ActivityViewContext<LiveActivitiesAppAttributes>) -> some View {
        let backgroundColor = getBackgroundColor(context: context)
        let containerColor = getContainerColor(context: context)
        let textColor = getTextColor(context: context)
        
        let activityID = context.attributes.id.uuidString

        return VStack {
            Text(sharedDefault.string(forKey: context.attributes.prefixedKey("rateTitle")) ?? "Rate your study session!")
                .bold()
                .foregroundStyle(textColor)
            HStack{
                ForEach(Mood.allCases, id: \.self) { mood in
                    createButton(
                        textColor: textColor,
                        containerColor: containerColor,
                        buttonIcon: .emoji(mood.emoji),
                        intent: SelfAssessmentIntent(activityId: activityID, moodString: mood.rawValue)
                    )
                }
            }
        }.padding(DEFAULT_PADDING)
        .activityBackgroundTint(backgroundColor)
        .activitySystemActionForegroundColor(Color.black)
    }
    
    func getTitle(context: ActivityViewContext<LiveActivitiesAppAttributes>) -> String {
        sharedDefault.string(forKey: context.attributes.prefixedKey("title")) ?? ""
    }
    func getIcon(context: ActivityViewContext<LiveActivitiesAppAttributes>) -> String {
        sharedDefault.bool(forKey: context.attributes.prefixedKey("isBreak")) ? "☕️" : "📚"
    }

    func getBackgroundColor(context: ActivityViewContext<LiveActivitiesAppAttributes>) -> Color {
        let backgroundColor = sharedDefault.integer(forKey: context.attributes.prefixedKey("backgroundColor"))
        return Color.init(argb: backgroundColor)
    }
    func getContainerColor(context: ActivityViewContext<LiveActivitiesAppAttributes>) -> Color {
        let containerColor = sharedDefault.integer(forKey: context.attributes.prefixedKey("containerColor"))
        return Color.init(argb: containerColor)
    }
    func getTextColor(context: ActivityViewContext<LiveActivitiesAppAttributes>) -> Color {
        let textColor = sharedDefault.integer(forKey: context.attributes.prefixedKey("textColor"))
        return Color.init(argb: textColor)
    }
}



extension Color {
    init(argb: Int) {
        let alpha = Double((argb >> 24) & 0xFF) / 255
        let red = Double((argb >> 16) & 0xFF) / 255
        let green = Double((argb >> 8) & 0xFF) / 255
        let blue = Double((argb) & 0xFF) / 255
        
        self.init(red: red, green: green, blue: blue, opacity: alpha)
    }
}
