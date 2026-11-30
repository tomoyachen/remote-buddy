import SwiftUI

extension SettingsView {
    var mappingHIDEntryShortcutsSection: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(localization.text("button_mapping.hid_entry.title"))
                        .font(.system(size: 13, weight: .semibold))
                    Text(localization.text("button_mapping.hid_entry.hint"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HIDEntryFlowLayout(spacing: 8) {
                    hidEntryVoiceChip
                    ForEach(settings.hidEntryShortcuts, id: \.self) { shortcut in
                        hidEntryUserChip(shortcut)
                    }
                    hidEntryAddButton
                }

                if let feedback = hidEntryShortcutFeedback {
                    Text(localization.text(feedback))
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                }
            }
        }
        .sheet(isPresented: $isPresentingHIDEntryShortcutEditor) {
            // Clicking keys avoids the input method intercepting a physically pressed hotkey.
            KeyboardShortcutEditor(shortcut: nil, purpose: .mapping, onSelect: { shortcut in
                isPresentingHIDEntryShortcutEditor = false
                switch settings.addHIDEntryShortcut(shortcut) {
                case .added:
                    AppLogger.shared.write("SHORTCUT EDITOR completed target=hid_entry_list")
                case .duplicate:
                    hidEntryShortcutFeedback = "button_mapping.hid_entry.rejected.duplicate"
                case .alreadyHIDEntry:
                    hidEntryShortcutFeedback = "button_mapping.hid_entry.rejected.single_key"
                }
            }, onCancel: { isPresentingHIDEntryShortcutEditor = false })
        }
    }

    // MARK: Shared pieces

    private var voiceEntryTitle: String {
        settings.voiceHIDEntryShortcut?.displayName(using: localization)
            ?? settings.voiceKeyMode.displayName(using: localization)
    }

    private func boundDescription(for shortcut: CustomKeyboardShortcut) -> String {
        let bound = settings.boundButtonTriggers(for: shortcut)
        guard !bound.isEmpty else { return localization.text("button_mapping.hid_entry.unbound") }
        return bound.map { binding in
            let key = "\(binding.button.displayName(using: localization)) \(binding.trigger.displayName(using: localization))"
            guard let application = binding.applicationName else { return key }
            return LocalizedMessage("button_mapping.hid_entry.app_binding", arguments: [application, key])
                .text(using: localization)
        }.joined(separator: localization.text("button_mapping.hid_entry.binding_separator"))
    }

    private var hidEntryAddButton: some View {
        Button {
            hidEntryShortcutFeedback = nil
            isPresentingHIDEntryShortcutEditor = true
        } label: {
            Label(localization.text("button_mapping.hid_entry.add"), systemImage: "plus")
        }
        .compatibilityButtonStyle(.standard)
    }

    private var hidEntryVoiceChip: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(voiceEntryTitle)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
            Text(localization.text("button_mapping.hid_entry.voice"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Color.primary.opacity(0.06), in: Capsule())
        .help(localization.text("button_mapping.hid_entry.read_only"))
    }

    private func hidEntryUserChip(_ shortcut: CustomKeyboardShortcut) -> some View {
        HStack(spacing: 6) {
            Text(shortcut.displayName(using: localization))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
            Text(boundDescription(for: shortcut))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Button {
                settings.removeHIDEntryShortcut(shortcut)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(localization.text("button_mapping.hid_entry.remove"))
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: 30)
        .background(Color.accentColor.opacity(0.10), in: Capsule())
    }

}

/// Left-aligned wrapping row layout for the horizontal chip list.
private struct HIDEntryFlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
