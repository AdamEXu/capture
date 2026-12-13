import Carbon.HIToolbox
import os

@MainActor
final class Hotkeys {
    struct Binding {
        let keyCode: Int
        let modifiers: Int
        let action: @MainActor (TimeInterval) -> Void
    }

    private static let signature: OSType = 0x6361_7074
    private var actions: [UInt32: @MainActor (TimeInterval) -> Void] = [:]
    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private(set) var unavailable: [Binding] = []

    init(_ bindings: [Binding]) {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &id
            )
            guard status == noErr else { return status }
            let time = GetEventTime(event)
            let hotkeys = Unmanaged<Hotkeys>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated { hotkeys.actions[id.id]?(time) }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else {
            Logger.capture.error("InstallEventHandler failed: \(status)")
            unavailable = bindings
            return
        }
        for (index, binding) in bindings.enumerated() {
            let id = UInt32(index + 1)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                UInt32(binding.keyCode), UInt32(binding.modifiers),
                EventHotKeyID(signature: Self.signature, id: id), GetApplicationEventTarget(), 0, &ref
            )
            if status == noErr, let ref {
                refs.append(ref)
                actions[id] = binding.action
            } else {
                Logger.capture.error("RegisterEventHotKey failed for key \(binding.keyCode) modifiers \(binding.modifiers): \(status)")
                unavailable.append(binding)
            }
        }
    }
}

extension Logger {
    static let capture = Logger(subsystem: "com.adamxu.capture", category: "capture")
}
