import SwiftUI
import WidgetKit

@main
struct DarkroomLogWidgets: WidgetBundle {
    var body: some Widget {
        MeterWidget()
        TimerWidget()
        RollsWidget()
        MeterControl()
        TimerControl()
        RollsControl()
    }
}

// MARK: - Lock Screen widgets (round, under the clock)

struct MeterWidget: Widget {
    var body: some WidgetConfiguration {
        launchWidget(.meter, name: LocalizedStringResource("Meter", table: "QuickActions"), symbol: "camera.metering.spot")
    }
}

struct TimerWidget: Widget {
    var body: some WidgetConfiguration {
        launchWidget(.timer, name: LocalizedStringResource("Print Timer", table: "QuickActions"), symbol: "timer")
    }
}

struct RollsWidget: Widget {
    var body: some WidgetConfiguration {
        launchWidget(.rolls, name: LocalizedStringResource("Film Rolls", table: "QuickActions"), symbol: "film")
    }
}

private func launchWidget(_ action: QuickAction, name: LocalizedStringResource, symbol: String) -> some WidgetConfiguration {
    StaticConfiguration(kind: "ua.webitel.DarkroomLog.widget.\(action.rawValue)", provider: StaticProvider()) { _ in
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: symbol)
                .font(.title2)
                .widgetAccentable()
        }
        .accessibilityElement()
        .accessibilityLabel(Text(name))
        .widgetURL(action.url)
        .containerBackground(for: .widget) {}
    }
    .configurationDisplayName(Text(name))
    .description(Text(LocalizedStringResource("Opens this screen in DarkroomLog.", table: "QuickActions")))
    .supportedFamilies([.accessoryCircular])
}

/// The widgets show no data, so one entry is enough.
private struct StaticProvider: TimelineProvider {
    struct Entry: TimelineEntry { let date: Date }

    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now)], policy: .never))
    }
}

// MARK: - Controls (bottom Lock Screen buttons, Control Center, Action button)

struct MeterControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        launchControl(.meter, name: LocalizedStringResource("Meter", table: "QuickActions"), symbol: "camera.metering.spot")
    }
}

struct TimerControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        launchControl(.timer, name: LocalizedStringResource("Print Timer", table: "QuickActions"), symbol: "timer")
    }
}

struct RollsControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        launchControl(.rolls, name: LocalizedStringResource("Film Rolls", table: "QuickActions"), symbol: "film")
    }
}

private func launchControl(_ action: QuickAction, name: LocalizedStringResource, symbol: String) -> some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "ua.webitel.DarkroomLog.control.\(action.rawValue)") {
        ControlWidgetButton(action: OpenScreenIntent(action)) {
            Label { Text(name) } icon: { Image(systemName: symbol) }
        }
    }
    .displayName(name)
}
