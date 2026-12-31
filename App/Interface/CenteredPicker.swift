import AppKit
import SwiftUI

/// Keep AppKit's bezel, indicator, focus ring, keyboard navigation and menu.
/// The stock title rect is asymmetric because it reserves space on the arrow side.
final class CenteredPickerCell: NSPopUpButtonCell {
    static let smallestFont: CGFloat = 9
    static let smallInsets: CGFloat = 34

    override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in view: NSView) -> NSRect {
        let text = fittedTitle(title, width: view.bounds.width)
        let size = text.size()
        let rect = CGRect(x: view.bounds.midX - size.width / 2, y: frame.midY - size.height / 2,
                          width: size.width, height: size.height)
        text.draw(at: rect.origin)
        return rect
    }

    func fittedTitle(_ title: NSAttributedString, width: CGFloat) -> NSAttributedString {
        // Reserve the indicator's space on both sides, even for the narrow unit column.
        let available = width - (controlSize == .small ? Self.smallInsets : 42)
        let text = NSMutableAttributedString(attributedString: title)
        let range = NSRange(location: 0, length: text.length)
        var points: CGFloat = controlSize == .small ? 11 : 13
        repeat {
            text.addAttribute(.font, value: NSFont.systemFont(ofSize: points), range: range)
            points -= 0.5
        } while points >= Self.smallestFont && text.size().width > available
        return text
    }
}

/// Options are values, not titles. An optional nil can be a real choice.
struct CenteredPicker<Value: Equatable>: NSViewRepresentable {
    private struct Option: Equatable {
        let value: Value
        let title: String
        let enabled: Bool
    }

    private let label: String
    @Binding private var selection: Value
    private let options: [Option]
    private let divider: Int?
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var size

    init(_ label: String, selection: Binding<Value>, options: [Value],
         dividerBefore: Int? = nil, disabled: (Value) -> Bool = { _ in false },
         title: (Value) -> String) {
        self.label = label
        _selection = selection
        self.options = options.map { Option(value: $0, title: title($0), enabled: !disabled($0)) }
        divider = dividerBefore
    }

    @MainActor final class Coordinator: NSObject {
        var picker: CenteredPicker
        init(_ picker: CenteredPicker) { self.picker = picker }

        @objc func choose(_ sender: NSPopUpButton) {
            guard sender.isEnabled, let item = sender.selectedItem, item.isEnabled,
                  picker.options.indices.contains(item.tag) else { return }
            let option = picker.options[item.tag]
            guard option.enabled, option.value != picker.selection else { return }
            picker.selection = option.value
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.cell = CenteredPickerCell(textCell: "", pullsDown: false)
        button.autoenablesItems = false
        button.target = context.coordinator
        button.action = #selector(Coordinator.choose(_:))
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        let previous = context.coordinator.picker
        context.coordinator.picker = self
        button.setAccessibilityLabel(label)
        button.cell?.setAccessibilityLabel(label)
        button.isEnabled = enabled && !options.isEmpty
        let control: NSControl.ControlSize = size == .small ? .small : .regular
        if button.controlSize != control || button.font == nil {
            button.controlSize = control
            button.font = .systemFont(ofSize: NSFont.systemFontSize(for: control))
        }
        if button.numberOfItems == 0 || previous.options != options || previous.divider != divider {
            button.removeAllItems()
            for (index, option) in options.enumerated() {
                if index == divider { button.menu?.addItem(.separator()) }
                let item = NSMenuItem(title: option.title, action: nil, keyEquivalent: "")
                item.tag = index
                item.isEnabled = option.enabled
                button.menu?.addItem(item)
            }
        }
        let current = options.firstIndex { $0.value == selection }
        button.select(button.itemArray.first { !$0.isSeparatorItem && $0.tag == current })
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSPopUpButton, context: Context) -> CGSize? {
        let intrinsic = nsView.intrinsicContentSize
        return CGSize(width: proposal.width ?? intrinsic.width, height: intrinsic.height)
    }
}
