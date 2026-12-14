import CoreAudio
import IOKit.ps
import SwiftUI

struct SystemStatusView: View {
    @StateObject private var audio = AudioOutputController()
    @State private var batteryStatus: BatteryStatus?

    var body: some View {
        Form {
            Section("Output volume") {
                if audio.isVolumeAvailable {
                    HStack(spacing: 14) {
                        Image(systemName: audio.volume == 0 ? "speaker.slash" : "speaker.wave.2")
                            .foregroundStyle(.tint)
                        Slider(
                            value: Binding(
                                get: { audio.volume },
                                set: { audio.setVolume($0) }
                            ),
                            in: 0...1
                        )
                        .accessibilityLabel("Output volume")
                        Text("\(Int(audio.volume * 100))%")
                            .monospacedDigit()
                            .frame(width: 42, alignment: .trailing)
                    }

                    if let isMuted = audio.isMuted {
                        Button(isMuted ? "Unmute output" : "Mute output", systemImage: isMuted ? "speaker.wave.2" : "speaker.slash") {
                            audio.setMuted(!isMuted)
                        }
                    }
                } else {
                    Label("The current output device does not expose a writable volume control.", systemImage: "speaker.slash")
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text(audio.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        audio.refresh()
                    }
                    .buttonStyle(.borderless)
                }
            }

            Section("Battery") {
                if let batteryStatus {
                    HStack(spacing: 12) {
                        Image(systemName: batteryStatus.isCharging ? "battery.100percent.bolt" : "battery.100percent")
                            .font(.title2)
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(batteryStatus.percentage)%")
                                .font(.title2.weight(.semibold).monospacedDigit())
                            Text(batteryStatus.isCharging ? "Charging" : batteryStatus.powerSource)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("Updated just now")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                } else {
                    Label("No battery information is available on this Mac.", systemImage: "battery.0")
                        .foregroundStyle(.secondary)
                }
                Button("Refresh battery status", systemImage: "arrow.clockwise") {
                    batteryStatus = BatteryStatus.read()
                }
                .buttonStyle(.borderless)
            }

            Section {
                Label("These controls act only on macOS's current default output device. XNotch does not replace or suppress the native volume HUD.", systemImage: "hand.raised")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("System")
        .padding(.horizontal, 18)
        .onAppear {
            audio.refresh()
            batteryStatus = BatteryStatus.read()
        }
    }
}

@MainActor
final class AudioOutputController: ObservableObject {
    @Published private(set) var volume = 0.5
    @Published private(set) var isMuted: Bool?
    @Published private(set) var isVolumeAvailable = false
    @Published private(set) var status = "Not checked"

    func refresh() {
        guard let device = defaultOutputDevice() else {
            isVolumeAvailable = false
            isMuted = nil
            status = "No default output device"
            return
        }

        var volumeAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &volumeAddress) else {
            isVolumeAvailable = false
            isMuted = readMute(device: device)
            status = "Volume control unavailable on this output device"
            return
        }

        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        let result = AudioObjectGetPropertyData(device, &volumeAddress, 0, nil, &size, &value)
        guard result == noErr else {
            isVolumeAvailable = false
            isMuted = readMute(device: device)
            status = "Could not read output volume (Core Audio \(result))"
            return
        }

        volume = Double(min(max(value, 0), 1))
        isVolumeAvailable = true
        isMuted = readMute(device: device)
        status = "Current default output device"
    }

    func setVolume(_ value: Double) {
        guard let device = defaultOutputDevice() else {
            refresh()
            return
        }

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var volumeValue = Float32(min(max(value, 0), 1))
        let result = AudioObjectSetPropertyData(
            device,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<Float32>.size),
            &volumeValue
        )
        if result == noErr {
            volume = Double(volumeValue)
            status = "Volume updated"
        } else {
            status = "Could not set output volume (Core Audio \(result))"
            refresh()
        }
    }

    func setMuted(_ muted: Bool) {
        guard let device = defaultOutputDevice() else {
            refresh()
            return
        }

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &address) else {
            isMuted = nil
            status = "Mute control unavailable on this output device"
            return
        }
        var value: UInt32 = muted ? 1 : 0
        let result = AudioObjectSetPropertyData(
            device,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &value
        )
        if result == noErr {
            isMuted = muted
            status = muted ? "Output muted" : "Output unmuted"
        } else {
            status = "Could not change mute state (Core Audio \(result))"
            refresh()
        }
    }

    private func defaultOutputDevice() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let result = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &device
        )
        return result == noErr && device != AudioObjectID(kAudioObjectUnknown) ? device : nil
    }

    private func readMute(device: AudioObjectID) -> Bool? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else {
            return nil
        }
        return value != 0
    }
}

struct BatteryStatus {
    let percentage: Int
    let isCharging: Bool
    let powerSource: String

    static func read() -> BatteryStatus? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]

        for source in sources {
            guard let sourceDescription = IOPSGetPowerSourceDescription(info, source) else {
                continue
            }
            let description = sourceDescription.takeUnretainedValue() as NSDictionary
            guard
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int,
                  maximum > 0 else {
                continue
            }
            let charging = description[kIOPSIsChargingKey] as? Bool ?? false
            let sourceName = description[kIOPSPowerSourceStateKey] as? String ?? "Battery"
            let percentage = min(max(Int((Double(current) / Double(maximum) * 100).rounded()), 0), 100)
            return BatteryStatus(
                percentage: percentage,
                isCharging: charging,
                powerSource: sourceName
            )
        }
        return nil
    }
}
