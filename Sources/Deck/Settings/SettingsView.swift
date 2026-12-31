import SwiftUI

struct SettingsView: View {
    enum Tab: String, CaseIterable { case apps = "Apps", look = "Look", behaviour = "Behaviour" }

    @Bindable var model: DockModel
    @Bindable var state: SettingsWindowState
    let pauseHotKey: (Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $state.tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding([.horizontal, .bottom])
            .padding(.top, 8)
            switch state.tab {
            case .apps: AppsTab(model: model)
            case .look: LookTab(model: model)
            case .behaviour: BehaviourTab(model: model, state: state, pauseHotKey: pauseHotKey)
            }
        }
        .tint(model.settings.theme.accentColor)
    }
}

// MARK: - Apps

private struct AppsTab: View {
    @Bindable var model: DockModel

    var body: some View {
        List {
            Section {
                ForEach(model.settings.items) { item in
                    row(item) { model.settings.unpin(item.id) }.moveDisabled(item == .trash)
                }
                .onMove { model.settings.items.move(fromOffsets: $0, toOffset: $1) }
                HStack {
                    AddAppMenu(model: model, exclude: pinnedIDs) { app in model.settings.pin(.app(app)) }
                    if !model.settings.isPinned(DockItem.trash.id) {
                        Button("Add Trash") { model.settings.items.append(.trash) }.fixedSize()
                    }
                }
            } header: { Text("Always show") } footer: {
                Text("Drag to reorder. You can also drop apps on the dock, or drag them off it.").foregroundStyle(.secondary)
            }
            Section {
                ForEach(model.settings.neverShow, id: \.self) { id in
                    row(.app(id)) { model.settings.neverShow.removeAll { $0 == id } }
                }
                AddAppMenu(model: model, exclude: Set(model.settings.neverShow)) { model.settings.neverShow($0.bundleID) }
            } header: { Text("Never show") } footer: {
                Text("These stay out of the dock, even while open.").foregroundStyle(.secondary)
            }
            Section {
                Toggle("Show while open", isOn: $model.settings.showOpenApps)
                ForEach(others, id: \.bundleID) { app in
                    HStack(spacing: 9) {
                        appLabel(app)
                        Spacer()
                        Button("Always") { model.settings.pin(.app(app)) }
                        Button("Never") { model.settings.neverShow(app.bundleID) }
                    }
                    .controlSize(.small)
                }
            } header: { Text("Everything else") } footer: {
                Text("Apps in neither list. The ones open right now are listed here.").foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var pinnedIDs: Set<String> { Set(model.settings.items.compactMap(\.bundleID)) }

    private var others: [DockItem.AppItem] {
        model.apps.apps
            .filter { $0.isRegular && !pinnedIDs.contains($0.bundleID) && !model.settings.neverShow.contains($0.bundleID)
                && $0.bundleID != Bundle.main.bundleIdentifier }
            .map { .init(bundleID: $0.bundleID, path: $0.url.path) }
    }

    @ViewBuilder private func appLabel(_ app: DockItem.AppItem) -> some View {
        let info = model.info(for: app)
        Image(nsImage: info?.icon ?? NSWorkspace.shared.icon(for: .application)).resizable().frame(width: 22, height: 22)
        Text(info?.name ?? app.bundleID)
        if info == nil { Text("Not installed").font(.caption).foregroundStyle(.secondary) }
    }

    @ViewBuilder private func row(_ item: DockItem, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 9) {
            switch item {
            case .app(let app):
                appLabel(app)
            case .trash:
                Image(nsImage: Trash.icon).resizable().frame(width: 22, height: 22)
                Text("Trash")
            case .unknown:
                Image(systemName: "questionmark.square.dashed").frame(width: 22, height: 22)
                Text("From a newer version of Deck").foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: remove) { Image(systemName: "minus.circle.fill") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Remove")
                .accessibilityLabel("Remove")
        }
    }
}

/// Running apps one click away, everything else through the file picker.
private struct AddAppMenu: View {
    let model: DockModel
    let exclude: Set<String>
    let add: (DockItem.AppItem) -> Void

    var body: some View {
        Menu("Add App…") {
            Button("Choose from Applications…") {
                AppPicker.pick { urls in
                    for case .app(let app)? in urls.map({ model.entry(forAppAt: $0)?.item }) { add(app) }
                }
            }
            Section("Running") {
                ForEach(running, id: \.app.bundleID) { app, name in Button(name) { add(app) } }
            }
        }
        .fixedSize()
    }

    private var running: [(app: DockItem.AppItem, name: String)] {
        model.apps.apps
            .filter { $0.isRegular && !exclude.contains($0.bundleID) && $0.bundleID != Bundle.main.bundleIdentifier }
            .map { (.init(bundleID: $0.bundleID, path: $0.url.path), DockModel.name(of: $0.url)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

// MARK: - Look

private struct LookTab: View {
    @Bindable var model: DockModel

    var body: some View {
        Form {
            Section("Size") {
                Slider(value: $model.settings.iconSize.rounded, in: DeckSettings.iconSizes) {
                    Text("Icons  \(Int(model.settings.iconSize))").monospacedDigit()
                }
                Slider(value: $model.settings.spacing.rounded, in: DeckSettings.spacings) {
                    Text("Spacing  \(Int(model.settings.spacing))").monospacedDigit()
                }
            }
            Section("Glass") {
                Picker("Style", selection: $model.settings.theme.glass) {
                    Text("Clear").tag(ThemeSettings.Glass.clear)
                    Text("Frosted").tag(ThemeSettings.Glass.frosted)
                }
                .pickerStyle(.segmented)
                Picker("Base", selection: $model.settings.theme.base) {
                    Text("Adaptive").tag(ThemeSettings.Base.adaptive)
                    Text("White").tag(ThemeSettings.Base.white)
                    Text("Gray").tag(ThemeSettings.Base.gray)
                    Text("Black").tag(ThemeSettings.Base.black)
                }
                .pickerStyle(.segmented)
                Slider(value: $model.settings.theme.clarity, in: 0...1) { Text("See-through") }
            }
            Section("Colour") {
                Slider(value: $model.settings.theme.tint, in: 0...1) { Text("Amount") }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 10)], spacing: 10) {
                    ForEach(ThemePreset.all) { preset in
                        let selected = model.settings.theme.tint > 0 && model.settings.theme.presetID == preset.id
                        Button {
                            model.settings.theme.presetID = preset.id
                            model.settings.theme.accentHex = nil
                            showColour()
                        } label: {
                            VStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(LinearGradient(colors: preset.colors.map(\.color), startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(height: 34)
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? preset.accent.color : .clear, lineWidth: 2.5))
                                Text(preset.name).font(.caption)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
                HStack(spacing: 8) {
                    Text("Accent")
                    Spacer()
                    ForEach(AccentSwatches.all, id: \.self) { hex in
                        Button { model.settings.theme.accentHex = hex; showColour() } label: {
                            Circle().fill(RGB(hex: hex).color).frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(.primary, lineWidth: model.settings.theme.accent.hex == hex ? 2 : 0))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(hex)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    /// Picking a colour should do something, even with the amount at zero.
    private func showColour() { if model.settings.theme.tint == 0 { model.settings.theme.tint = 0.3 } }
}

private extension Double {
    /// Whole numbers only, without the tick marks a stepped slider draws.
    var rounded: Double { get { self } set { self = newValue.rounded() } }
}

// MARK: - Behaviour

private struct BehaviourTab: View {
    @Bindable var model: DockModel
    let state: SettingsWindowState
    let pauseHotKey: (Bool) -> Void
    @State private var startsAtLogin = LoginItem.isOn
    @State private var loginProblem: String?
    @State private var isAllowed = Accessibility.isAllowed
    @State private var isDockHiddenByUser = AppleDock.standard.isHiddenByUser

    var body: some View {
        Form {
            Section("Show the dock") {
                Picker("", selection: $model.settings.visibility) {
                    Text("When the mouse touches the bottom edge").tag(DeckSettings.Visibility.edge)
                    Text("Unless a window covers it").tag(DeckSettings.Visibility.uncovered)
                    Text("Always").tag(DeckSettings.Visibility.always)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            }
            Section {
                Toggle("Hide Apple's Dock", isOn: isDockHiddenByUser ? .constant(true) : $model.settings.hidesAppleDock)
                    .disabled(isDockHiddenByUser)
            } footer: {
                Text(isDockHiddenByUser ? "You've already hidden it yourself, so Deck leaves it alone."
                     : "Otherwise both appear in the same place. Quitting Deck brings it back. Each change restarts the Dock, which reopens minimised windows and clears badges until apps update them.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                LabeledContent("Hide or bring back Deck") {
                    ShortcutRecorder(combo: model.settings.hideShortcut.combo, pauseHotKey: pauseHotKey) {
                        model.settings.hideShortcut.combo = $0
                    }
                }
                if state.shortcutRefused {
                    Label("macOS refused this shortcut. Another app probably uses it.", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
                Toggle("Hidden right now", isOn: $model.settings.isStowed)
            } header: { Text("Focus") } footer: {
                Text("Deck stays away completely, even at the screen edge, until you press the shortcut again.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                if isAllowed {
                    Toggle("Show unread badges", isOn: $model.settings.showBadges)
                } else {
                    LabeledContent("Windows and unread badges") { Button("Allow…") { Accessibility.request() } }
                }
            } header: { Text("Accessibility") } footer: {
                Text(isAllowed ? "Right-click an app to see its windows and open minimised ones."
                     : "With Accessibility access, right-clicking an app lists its windows, minimised ones too, and icons show unread counts. Deck uses it for nothing else, and works without it.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            .task {
                while !Task.isCancelled { // only while this tab is open
                    isAllowed = Accessibility.isAllowed
                    isDockHiddenByUser = AppleDock.standard.isHiddenByUser
                    try? await Task.sleep(for: .seconds(1))
                }
            }
            Section {
                Toggle("Start at login", isOn: Binding(get: { startsAtLogin }, set: setLogin))
                if let loginProblem { Text(loginProblem).font(.caption).foregroundStyle(.orange) }
            }
            Section { Button("Quit Deck") { NSApp.terminate(nil) } }
        }
        .formStyle(.grouped)
    }

    private func setLogin(_ on: Bool) {
        loginProblem = LoginItem.set(on)
        startsAtLogin = LoginItem.isOn
    }
}

/// A button that shows a shortcut and records a new one when clicked.
private struct ShortcutRecorder: View {
    let combo: KeyCombo?
    let pauseHotKey: (Bool) -> Void
    let onChange: (KeyCombo?) -> Void
    @State private var monitor: Any?

    var body: some View {
        Button(monitor != nil ? "Type keys…" : combo?.displayString ?? "None") { monitor == nil ? start() : stop() }
            .help("Click, then type a shortcut. Delete removes it, Esc cancels.")
            .onDisappear { if monitor != nil { stop() } }
    }

    private func start() {
        pauseHotKey(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch event.keyCode {
            case 53: stop() // Esc
            case 51, 117: stop(); onChange(nil) // Delete
            default:
                // A bare letter would be taken from every app.
                guard let new = KeyCombo(event: event), new.hasModifiers || new.isFunctionKey else { NSSound.beep(); return nil }
                stop(); onChange(new)
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        pauseHotKey(false)
    }
}

extension KeyCombo {
    var isFunctionKey: Bool { key.count > 1 && key.first == "f" && Int(key.dropFirst()) != nil }
}
