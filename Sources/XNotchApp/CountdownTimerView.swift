import Combine
import SwiftUI
import XNotchCore

struct CountdownTimerView: View {
    @EnvironmentObject private var timer: CountdownTimerStore
    @State private var customHours = 0
    @State private var customMinutes = 15
    @State private var customSeconds = 0

    private let presets = [1, 5, 10, 25, 45, 60]
    private var customDuration: Int {
        customHours * 3_600 + customMinutes * 60 + customSeconds
    }

    var body: some View {
        Form {
            Section("Countdown") {
                HStack(alignment: .center, spacing: 18) {
                    Image(systemName: timer.isRunning ? "timer" : "timer.circle")
                        .font(.system(size: 36))
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(timer.formattedRemaining)
                            .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                            .accessibilityLabel("Time remaining \(timer.formattedRemaining)")
                        Text(timer.hasFinished ? "Timer finished" : timer.isRunning ? "Running · saved on this Mac" : "Ready when you are")
                            .font(.callout)
                            .foregroundStyle(timer.hasFinished ? Color.accentColor : Color.secondary)
                    }
                    Spacer()
                    if timer.isRunning {
                        Button("Stop", systemImage: "stop.fill", role: .destructive) {
                            timer.cancel()
                        }
                    }
                }
                .padding(.vertical, 8)
            }

            Section("Quick start") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                    ForEach(presets, id: \.self) { minutes in
                        Button {
                            timer.start(minutes: minutes)
                        } label: {
                            Text(minutes < 60 ? "\(minutes) min" : "1 hour")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(timer.isRunning)
                    }
                }

                HStack(alignment: .center, spacing: 10) {
                    DurationWheelPicker("hr", selection: $customHours, range: 0...24)
                    Text(":")
                        .font(.title2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    DurationWheelPicker("min", selection: $customMinutes, range: 0...59)
                    Text(":")
                        .font(.title2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    DurationWheelPicker("sec", selection: $customSeconds, range: 0...59)
                    Spacer(minLength: 4)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(format: "%02d:%02d:%02d", customHours, customMinutes, customSeconds))
                            .font(.title3.monospacedDigit().weight(.semibold))
                        Button("Start custom") {
                            timer.start(hours: customHours, minutes: customMinutes, seconds: customSeconds)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(timer.isRunning || customDuration == 0 || customDuration > 24 * 3_600)
                    }
                }
                Text("Choose hours, minutes, and seconds. Maximum duration: 24:00:00.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Label("Timer state is stored locally as an end time. A short on-device alarm plays at completion; no notification or calendar permission is needed.", systemImage: "lock.shield")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Timers")
        .padding(.horizontal, 18)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            timer.refresh()
        }
    }

}

struct DurationWheelPicker: View {
    let title: String
    @Binding var selection: Int
    let range: ClosedRange<Int>
    let width: CGFloat
    @State private var centeredValue: Int?

    init(
        _ title: String,
        selection: Binding<Int>,
        range: ClosedRange<Int>,
        width: CGFloat = 76
    ) {
        self.title = title
        self._selection = selection
        self.range = range
        self.width = width
        self._centeredValue = State(initialValue: selection.wrappedValue)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(range, id: \.self) { value in
                        Text(String(format: "%02d", value))
                            .font(value == selection ? .title2.monospacedDigit().weight(.semibold) : .callout.monospacedDigit())
                            .foregroundStyle(value == selection ? Color.primary : Color.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                withAnimation(.snappy(duration: 0.18)) {
                                    centeredValue = value
                                }
                            }
                    }
                }
                .padding(.vertical, 45)
                .scrollTargetLayout()
            }
            .scrollPosition(id: $centeredValue, anchor: .center)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .frame(width: width, height: 126)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(Color.accentColor.opacity(0.35), lineWidth: 1)
                    .padding(.horizontal, 4)
                    .frame(height: 34)
                    .allowsHitTesting(false)
            }
            .accessibilityLabel(title)

            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: width)
        }
        .frame(width: width)
        .onChange(of: centeredValue) { _, value in
            if let value { selection = value }
        }
        .onChange(of: selection) { _, value in
            if centeredValue != value { centeredValue = value }
        }
    }
}
