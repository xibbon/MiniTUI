import Foundation

public struct SettingsSubmenuOptions: Sendable {
    public var navigateTo: String?
    public init(navigateTo: String? = nil) { self.navigateTo = navigateTo }
}

public struct SettingsSubmenuDone {
    private let callback: (String?, SettingsSubmenuOptions?) -> Void
    public init(_ callback: @escaping (String?, SettingsSubmenuOptions?) -> Void) { self.callback = callback }
    public func callAsFunction(_ selectedValue: String? = nil, options: SettingsSubmenuOptions? = nil) {
        callback(selectedValue, options)
    }
}

/// A single settings entry displayed in a settings list.
public struct SettingItem {
    /// Stable identifier for the setting.
    public let id: String
    /// Label shown in the list.
    public let label: String
    /// Optional description shown below the list.
    public let description: String?
    /// Current value displayed in the list.
    public var currentValue: String
    /// Optional list of fixed values.
    public let values: [String]?
    /// Optional submenu component factory.
    public let submenu: ((String, @escaping (String?) -> Void) -> Component)?

    public let submenuWithNavigation: ((String, SettingsSubmenuDone) -> Component)?

    /// Create a settings item.
    public init(
        id: String,
        label: String,
        description: String? = nil,
        currentValue: String,
        values: [String]? = nil,
        submenu: ((String, @escaping (String?) -> Void) -> Component)? = nil,
        submenuWithNavigation: ((String, SettingsSubmenuDone) -> Component)? = nil
    ) {
        self.id = id
        self.label = label
        self.description = description
        self.currentValue = currentValue
        self.values = values
        self.submenu = submenu
        self.submenuWithNavigation = submenuWithNavigation
    }
}

/// Theme configuration for settings lists.
public struct SettingsListTheme: Sendable {
    /// Style for labels.
    public let label: @Sendable (String, Bool) -> String
    /// Style for values.
    public let value: @Sendable (String, Bool) -> String
    /// Style for descriptions.
    public let description: @Sendable (String) -> String
    /// Prefix used to indicate the selected item.
    public let cursor: String
    /// Style for hints and footer text.
    public let hint: @Sendable (String) -> String

    /// Create a settings list theme.
    public init(
        label: @escaping @Sendable (String, Bool) -> String,
        value: @escaping @Sendable (String, Bool) -> String,
        description: @escaping @Sendable (String) -> String,
        cursor: String,
        hint: @escaping @Sendable (String) -> String
    ) {
        self.label = label
        self.value = value
        self.description = description
        self.cursor = cursor
        self.hint = hint
    }
}

/// Options to configure SettingsList behavior.
public struct SettingsListOptions: Sendable {
    public var enableSearch: Bool

    public init(enableSearch: Bool = false) {
        self.enableSearch = enableSearch
    }
}

/// List UI for editing and selecting setting values.
public final class SettingsList: SystemCursorAware, MouseFocusOwner {
    public var capturesViewportInput: Bool { true }
    private var items: [SettingItem]
    private var filteredItems: [SettingItem]
    private let theme: SettingsListTheme
    private var selectedIndex = 0
    private var mousePressedIndex: Int?
    private var navigateAfterClose: String?
    private let maxVisible: Int
    private let onChange: (String, String) -> Void
    private let onCancel: () -> Void
    private let keybindings: TUIKeybindingsManager?
    public var usesSystemCursor = false

    private var submenuComponent: Component?
    private var submenuItemIndex: Int?
    private var searchInput: Input?
    private var searchEnabled: Bool

    /// Create a settings list.
    public init(
        items: [SettingItem],
        maxVisible: Int,
        theme: SettingsListTheme,
        onChange: @escaping (String, String) -> Void,
        onCancel: @escaping () -> Void,
        options: SettingsListOptions = SettingsListOptions(),
        keybindings: TUIKeybindingsManager? = nil
    ) {
        self.items = items
        self.filteredItems = items
        self.maxVisible = maxVisible
        self.theme = theme
        self.onChange = onChange
        self.onCancel = onCancel
        self.keybindings = keybindings
        self.searchEnabled = options.enableSearch
        if self.searchEnabled {
            self.searchInput = Input()
        }
    }

    /// Update a setting value by id.
    public func updateValue(id: String, newValue: String) {
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index].currentValue = newValue
        }
        if let index = filteredItems.firstIndex(where: { $0.id == id }) {
            filteredItems[index].currentValue = newValue
        }
    }

    /// Invalidate the active submenu, if present.
    public func invalidate() {
        submenuComponent?.invalidate()
        searchInput?.invalidate()
    }

    /// Render the list or the active submenu.
    public func render(width: Int) -> [String] {
        if let submenuComponent {
            if let submenuAware = submenuComponent as? SystemCursorAware {
                submenuAware.usesSystemCursor = usesSystemCursor
            }
            return submenuComponent.render(width: width)
        }
        return renderMainList(width: width)
    }

    /// Handle navigation, selection, and submenu input.
    public func handleInput(_ data: String) {
        if let submenuComponent {
            submenuComponent.handleInput(data)
            return
        }

        let kb = keybindings ?? getKeybindings()
        let displayItems = getDisplayItems()
        if kb.matches(data, TUIKeybinding.selectUp) {
            guard !displayItems.isEmpty else { return }
            selectedIndex = selectedIndex == 0 ? max(displayItems.count - 1, 0) : selectedIndex - 1
        } else if kb.matches(data, TUIKeybinding.selectDown) {
            guard !displayItems.isEmpty else { return }
            selectedIndex = selectedIndex == max(displayItems.count - 1, 0) ? 0 : selectedIndex + 1
        } else if let pageIndex = getSelectPageIndex(keybindings: kb, data: data,
            selectedIndex: selectedIndex, itemCount: displayItems.count, pageSize: maxVisible) {
            guard !displayItems.isEmpty else { return }
            selectedIndex = pageIndex
        } else if kb.matches(data, TUIKeybinding.selectConfirm) || data == " " {
            activateItem()
        } else if kb.matches(data, TUIKeybinding.selectCancel) {
            onCancel()
        } else if searchEnabled, let searchInput {
            // Decode CSI-u and modifyOtherKeys first, so Shift+Space is removed like a plain space.
            let sanitized = (decodePrintableKey(data) ?? data).replacingOccurrences(of: " ", with: "")
            guard !sanitized.isEmpty else { return }
            let previousQuery = searchInput.getValue()
            searchInput.handleInput(sanitized)
            let query = searchInput.getValue()
            if query != previousQuery { applyFilter(query: query) }
        }
    }

    private func renderMainList(width: Int) -> [String] {
        var lines: [String] = []

        if searchEnabled, let searchInput {
            searchInput.usesSystemCursor = usesSystemCursor
            lines.append(contentsOf: searchInput.render(width: width))
            lines.append("")
        }

        guard !items.isEmpty else {
            lines.append(theme.hint("  No settings available"))
            if searchEnabled {
                addHintLine(into: &lines)
            }
            return lines
        }

        let displayItems = getDisplayItems()
        if displayItems.isEmpty {
            lines.append(theme.hint("  No matching settings"))
            addHintLine(into: &lines)
            return lines
        }

        let (startIndex, endIndex) = getVisibleRange(displayItems)
        let maxLabelWidth = min(36, items.map { visibleWidth($0.label) }.max() ?? 0)

        for i in startIndex..<endIndex {
            let item = displayItems[i]
            let isSelected = i == selectedIndex
            let basePrefix = isSelected ? theme.cursor : "  "
            let prefix = isSelected && usesSystemCursor ? basePrefix + systemCursorMarker : basePrefix
            let prefixWidth = visibleWidth(basePrefix)

            let labelPadded = item.label + String(repeating: " ", count: max(0, maxLabelWidth - visibleWidth(item.label)))
            let labelText = theme.label(labelPadded, isSelected)

            let separator = "  "
            let usedWidth = prefixWidth + maxLabelWidth + visibleWidth(separator)
            let valueMaxWidth = width - usedWidth - 2
            let valueText = theme.value(truncateToWidth(item.currentValue, maxWidth: valueMaxWidth, ellipsis: ""), isSelected)

            lines.append(prefix + labelText + separator + valueText)
        }

        if startIndex > 0 || endIndex < displayItems.count {
            let scrollText = "  (\(selectedIndex + 1)/\(displayItems.count))"
            let scrollMaxWidth = max(1, width < 40 ? width : width - 2)
            lines.append(theme.hint(truncateToWidth(scrollText, maxWidth: scrollMaxWidth, ellipsis: "")))
        }

        if let description = displayItems[safe: selectedIndex]?.description {
            lines.append("")
            let wrappedDesc = wrapTextWithAnsi(description, width: width - 4)
            for line in wrappedDesc {
                lines.append(theme.description("  \(line)"))
            }
        }

        addHintLine(into: &lines)

        return lines
    }

    public func selectItem(id: String) {
        if let index = getDisplayItems().firstIndex(where: { $0.id == id }) { selectedIndex = index }
    }

    private func getDisplayItems() -> [SettingItem] { searchEnabled ? filteredItems : items }
    private func getVisibleRange(_ items: [SettingItem]) -> (Int, Int) {
        let start = max(0, min(selectedIndex - maxVisible / 2, items.count - maxVisible))
        return (start, min(start + maxVisible, items.count))
    }

    public func handleMouse(_ event: TuiMouseEvent) -> TuiMouseEventResult? {
        if let submenuComponent {
            let result = submenuComponent.handleMouse(event)
            return result?.requestingFocus()
        }
        if searchEnabled, let searchInput {
            if event.y == 0 {
                let result = searchInput.handleMouse(event)
                return result?.requestingFocus()
            }
            if event.y == 1 { return nil }
        }
        let items = getDisplayItems()
        guard !items.isEmpty else { return nil }
        if event.type == .wheel, let delta = event.wheelDelta, delta != 0 {
            let previous = selectedIndex
            selectedIndex = max(0, min(items.count - 1, selectedIndex + (delta < 0 ? -1 : 1)))
            return TuiMouseEventResult(handled: true, render: selectedIndex != previous)
        }
        // Hover must not change selection because the visible range is centered on it.
        guard event.button == .left, event.type == .press || event.type == .click else { return nil }
        let (start, end) = getVisibleRange(items)
        let index = start + event.y - (searchEnabled ? 2 : 0)
        guard index >= start, index < end else { return nil }
        if event.type == .press {
            mousePressedIndex = index
            selectedIndex = index
            return TuiMouseEventResult(handled: true, focus: true)
        }
        if event.type == .click {
            selectedIndex = mousePressedIndex ?? index
            mousePressedIndex = nil
            activateItem()
            return TuiMouseEventResult(handled: true)
        }
        return nil
    }

    private func activateItem() {
        let displayItems = getDisplayItems()
        guard let item = displayItems[safe: selectedIndex] else { return }

        if item.submenu != nil || item.submenuWithNavigation != nil {
            submenuItemIndex = selectedIndex
            let done = SettingsSubmenuDone { [weak self] selectedValue, options in
                guard let self else { return }
                if let selectedValue {
                    if let index = self.items.firstIndex(where: { $0.id == item.id }) {
                        self.items[index].currentValue = selectedValue
                    }
                    if let index = self.filteredItems.firstIndex(where: { $0.id == item.id }) {
                        self.filteredItems[index].currentValue = selectedValue
                    }
                    self.onChange(item.id, selectedValue)
                }
                self.navigateAfterClose = options?.navigateTo
                self.closeSubmenu()
            }
            if let factory = item.submenuWithNavigation {
                submenuComponent = factory(item.currentValue, done)
            } else if let factory = item.submenu {
                submenuComponent = factory(item.currentValue) { value in done(value) }
            }
            if let submenuAware = submenuComponent as? SystemCursorAware {
                submenuAware.usesSystemCursor = usesSystemCursor
            }
        } else if let values = item.values, !values.isEmpty {
            let currentIndex = values.firstIndex(of: item.currentValue) ?? 0
            let nextIndex = (currentIndex + 1) % values.count
            let newValue = values[nextIndex]
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index].currentValue = newValue
            }
            if let index = filteredItems.firstIndex(where: { $0.id == item.id }) {
                filteredItems[index].currentValue = newValue
            }
            onChange(item.id, newValue)
        }
    }

    private func closeSubmenu() {
        submenuComponent = nil
        if let id = navigateAfterClose {
            navigateAfterClose = nil; submenuItemIndex = nil
            selectItem(id: id)
            activateItem()
        } else if let submenuItemIndex {
            selectedIndex = submenuItemIndex
            self.submenuItemIndex = nil
        }
    }

    private func applyFilter(query: String) {
        filteredItems = fuzzyFilter(items, query: query) { $0.label }
        selectedIndex = 0
    }

    private func addHintLine(into lines: inout [String]) {
        lines.append("")
        let bindings = keybindings ?? getKeybindings()
        let confirm = (bindings.getKeys(TUIKeybinding.selectConfirm) + ["space"]).joined(separator: "/")
        let cancel = bindings.getKeys(TUIKeybinding.selectCancel).joined(separator: "/")
        let keysHint = "\(confirm) to change · \(cancel) to cancel"
        let hint = searchEnabled
            ? "  Type to search · \(keysHint)"
            : "  \(keysHint)"
        lines.append(theme.hint(hint))
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        guard index >= 0 && index < count else { return nil }
        return self[index]
    }
}
