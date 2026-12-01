import AppKit
import DockGroupsCore

/// Time Limit ▸ Custom… (session-clock.md §3.2): a minutes field with a stepper, from
/// `SessionTimeLimit.customMinutes`. A value outside the range disables the button; it's never
/// clamped.
@MainActor
enum SessionLimitCustomPrompt {
    /// The minutes the user chose, or `nil` for Cancel.
    static func ask(groupName: String, current: Int?) -> Int? {
        let range = SessionTimeLimit.customMinutes
        let alert = NSAlert()
        alert.messageText = L10n.SessionClock.Custom.title(groupName)
        alert.informativeText = L10n.SessionClock.Custom.range
        let ok = alert.addButton(withTitle: L10n.Common.ok)
        alert.addButton(withTitle: L10n.Common.cancel)

        let field = NSTextField(string: "\(current ?? SessionTimeLimit.presetMinutes[0])")
        field.frame = NSRect(x: 0, y: 0, width: 70, height: 22)
        field.alignment = .right
        field.setAccessibilityLabel(L10n.SessionClock.Custom.minutes)
        let stepper = NSStepper(frame: NSRect(x: 74, y: -1, width: 19, height: 24))
        stepper.minValue = Double(range.lowerBound)
        stepper.maxValue = Double(range.upperBound)
        stepper.increment = 5
        stepper.valueWraps = false
        stepper.setAccessibilityLabel(L10n.SessionClock.Custom.minutes)
        let label = NSTextField(labelWithString: L10n.SessionClock.Custom.minutes)
        label.frame = NSRect(x: 100, y: 2, width: 160, height: 18)
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        accessory.addSubview(field)
        accessory.addSubview(stepper)
        accessory.addSubview(label)
        alert.accessoryView = accessory

        let link = Link(field: field, stepper: stepper, button: ok)
        field.delegate = link
        stepper.target = link
        stepper.action = #selector(Link.stepped(_:))
        link.update()

        NSApp.activate()
        alert.window.initialFirstResponder = field
        let response = alert.runModal()
        withExtendedLifetime(link) {}
        guard response == .alertFirstButtonReturn else { return nil }
        return Self.minutes(from: field.stringValue)
    }

    /// The minutes typed, when they're a whole number in range; `nil` otherwise.
    nonisolated static func minutes(from text: String) -> Int? {
        guard let value = Int(text.trimmingCharacters(in: .whitespaces)), SessionTimeLimit.isValid(minutes: value) else { return nil }
        return value
    }

    /// Keeps the field, the stepper and the button in step.
    @MainActor
    private final class Link: NSObject, NSTextFieldDelegate {
        let field: NSTextField
        let stepper: NSStepper
        let button: NSButton

        init(field: NSTextField, stepper: NSStepper, button: NSButton) {
            self.field = field
            self.stepper = stepper
            self.button = button
        }

        func controlTextDidChange(_ notification: Notification) {
            update()
        }

        @objc func stepped(_ sender: NSStepper) {
            field.stringValue = "\(Int(sender.doubleValue))"
            update()
        }

        func update() {
            let minutes = SessionLimitCustomPrompt.minutes(from: field.stringValue)
            button.isEnabled = minutes != nil
            if let minutes {
                stepper.doubleValue = Double(minutes)
            }
        }
    }
}
