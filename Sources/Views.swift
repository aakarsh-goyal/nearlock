import Charts
import Combine
import SwiftUI

struct RootView: View {
    @Environment(Model.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(Page.allCases, selection: Binding(get: { model.page }, set: { if let p = $0 { model.page = p } })) { page in
                Label(page.rawValue, systemImage: page.symbol).tag(page)
                    .badge(page == .setup && !model.setupComplete ? "!" : nil)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
        } detail: {
            Group {
                switch model.page {
                case .home: HomePage()
                case .device: DevicePage()
                case .distance: DistancePage()
                case .behaviour: BehaviourPage()
                case .activity: ActivityPage()
                case .setup: SetupPage()
                }
            }
            .navigationTitle(model.page.rawValue)
            .toolbar {
                Button("Lock Now", systemImage: "lock.fill") { model.lockNow() }
                    .help("Lock this Mac now (⇧⌘L)")
            }
        }
        .frame(minWidth: 720, minHeight: 500)
        .onAppear {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
            model.refreshPermissions()
            if let start = UserDefaults.standard.string(forKey: "startPage").flatMap(Page.init) { model.page = start }
            else if !model.setupComplete { model.page = .setup }
        }
        .onDisappear { NSApp.setActivationPolicy(.accessory) }
    }
}

struct StatusOrb: View {
    @Environment(Model.self) private var model
    var size: CGFloat = 130

    private var tint: Color {
        if model.pausedUntil != nil { return .orange }
        return switch model.presence {
        case .near: .green
        case .away: .indigo
        case .unknown: .gray
        }
    }

    var body: some View {
        ZStack {
            Circle().fill(tint.gradient.opacity(0.18))
            Circle().trim(from: 0, to: model.signal.map(Distance.strength) ?? 0)
                .stroke(tint.gradient, style: StrokeStyle(lineWidth: size * 0.05, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: model.statusSymbol)
                .font(.system(size: size * 0.36, weight: .medium))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: size, height: size)
        .animation(.smooth, value: model.signal)
        .animation(.smooth, value: model.presence)
        .accessibilityElement()
        .accessibilityLabel(model.headline)
    }
}

struct Card<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.fill.quaternary, in: .rect(cornerRadius: 16))
    }
}

struct PauseMenu: View {
    @Environment(Model.self) private var model
    var body: some View {
        if model.pausedUntil != nil {
            Button("Resume", systemImage: "play.fill") { model.pause(hours: nil) }
        } else {
            Menu("Pause", systemImage: "pause.fill") {
                Button("For 15 minutes") { model.pause(hours: 0.25) }
                Button("For 1 hour") { model.pause(hours: 1) }
                Button("For 4 hours") { model.pause(hours: 4) }
            }
        }
    }
}

struct SignalChart: View {
    @Environment(Model.self) private var model
    var body: some View {
        Chart {
            ForEach(model.points) { point in
                AreaMark(x: .value("Time", point.id), yStart: .value("Floor", -100), yEnd: .value("Signal", max(point.value, -100)))
                    .foregroundStyle(.linearGradient(colors: [.accentColor.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", point.id), y: .value("Signal", max(point.value, -100)))
                    .interpolationMethod(.monotone)
            }
            if model.autoUnlock {
                RuleMark(y: .value("Unlock", model.unlockRSSI)).foregroundStyle(.green)
                    .lineStyle(StrokeStyle(dash: [4])).annotation(position: .top, alignment: .leading) { Text("Unlocks above").font(.caption2) }
            }
            if model.autoLock {
                RuleMark(y: .value("Lock", model.lockRSSI)).foregroundStyle(.orange)
                    .lineStyle(StrokeStyle(dash: [4])).annotation(position: .bottom, alignment: .leading) { Text("Locks below").font(.caption2) }
            }
        }
        .chartYScale(domain: -100 ... -20)
        .chartXAxis(.hidden)
        .chartYAxis { AxisMarks(values: [-90, -60, -30]) { value in
            AxisGridLine()
            AxisValueLabel { Text(value.as(Int.self) == -30 ? "Close" : value.as(Int.self) == -60 ? "Mid" : "Far") }
        } }
        .frame(height: 170)
    }
}

struct HomePage: View {
    @Environment(Model.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                StatusOrb()
                VStack(spacing: 4) {
                    Text(model.headline).font(.largeTitle.bold())
                    Text(model.detail).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        if !model.setupComplete {
                            Button("Finish Setup", systemImage: "checklist") { model.page = .setup }.buttonStyle(.glassProminent)
                        } else {
                            Button("Lock Now", systemImage: "lock.fill") { model.lockNow() }.buttonStyle(.glassProminent)
                        }
                        PauseMenu().buttonStyle(.glass).fixedSize()
                    }
                }
                .controlSize(.large)
                if model.practice {
                    Label("Practice mode is on", systemImage: "graduationcap").foregroundStyle(.orange)
                    Button("Turn Off and Protect My Mac") { model.practice = false }
                }
                Card(title: "Live distance") {
                    if model.points.isEmpty {
                        Text("The graph appears once your device is found.").foregroundStyle(.secondary).frame(height: 60)
                    } else {
                        Text(model.signal.map { "\(Distance.words($0))  ·  \($0) dBm" } ?? "Out of range").foregroundStyle(.secondary)
                        SignalChart()
                    }
                }
                if let last = model.activity.first {
                    Card(title: "Last thing that happened") {
                        Label(last.text, systemImage: last.symbol)
                        Text(last.date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }
}

struct DevicePage: View {
    @Environment(Model.self) private var model
    @State private var showAll = false
    @State private var search = ""

    private var list: [FoundDevice] {
        model.devices
            .filter { (showAll || $0.named || $0.id == model.deviceID) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
            // Coarse signal bands keep rows from jumping around while you try to click one.
            .sorted { ($0.named ? 0 : 1, -$0.rssi / 12, $0.name) < ($1.named ? 0 : 1, -$1.rssi / 12, $1.name) }
    }

    var body: some View {
        Form {
            Section {
                if model.deviceID != nil {
                    LabeledContent(model.label) { Text(model.signal.map(Distance.words) ?? "Not in range") }
                    TextField("Name", text: Bindable(model).deviceName, prompt: Text("For example: My iPhone"))
                    Button("Stop Using This Device", role: .destructive) { model.deviceID = nil; model.deviceName = "" }
                } else {
                    Text("No device chosen yet.")
                }
            } header: { Text("Your device") }
            Section {
                if list.isEmpty {
                    HStack { ProgressView().controlSize(.small); Text("Searching nearby…") }
                }
                ForEach(list) { device in
                    Button { model.choose(device) } label: {
                        HStack {
                            Image(systemName: "wifi", variableValue: Distance.strength(device.rssi))
                            VStack(alignment: .leading) {
                                Text(device.name)
                                Text(Distance.words(device.rssi)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if device.id == model.deviceID { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                Toggle("Show unnamed devices", isOn: $showAll)
            } header: {
                Text("Nearby")
            } footer: {
                Text("Tip: hold the device you want close to the Mac. It moves towards the top. An iPhone or Apple Watch signed in to your Apple Account works best.")
            }
        }
        .formStyle(.grouped)
        .searchable(text: $search, prompt: "Find a device")
        .onAppear { model.radio.browse(true) }
        .onDisappear { model.radio.browse(false); model.devices = [] }
    }
}

struct Calibration: View {
    @Environment(Model.self) private var model
    @State private var near: Int?
    @State private var far: Int?
    @State private var running: String?
    @State private var progress = 0.0

    private func measure(_ name: String, done: @escaping (Int?) -> Void) {
        running = name; progress = 0
        Task {
            var values: [Int] = []
            for step in 1...20 {
                try? await Task.sleep(for: .milliseconds(500))
                if let s = model.signal { values.append(s) }
                progress = Double(step) / 20
            }
            running = nil
            done(values.isEmpty ? nil : values.sorted()[values.count / 2])
        }
    }

    var body: some View {
        Section {
            LabeledContent("1. Sit where you work") {
                Button(near.map { "Measured: \(Distance.words($0))" } ?? "Measure") { measure("near") { near = $0 } }
            }
            LabeledContent("2. Stand where it should lock") {
                Button(far.map { "Measured: \(Distance.words($0))" } ?? "Measure") { measure("far") { far = $0 } }
            }
            if running != nil { ProgressView(value: progress) { Text("Stay still for 10 seconds…") } }
            if let near, let far {
                if near - far >= 8 {
                    Button("Use These Distances") {
                        let lock = max(min((near + far) / 2 - 2, -40), -95)
                        model.lockRSSI = lock
                        model.unlockRSSI = max(min(near - 6, -35), lock + 5)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Text("The two spots look too similar. Walk a bit further and measure step 2 again.").foregroundStyle(.orange)
                }
            }
        } header: {
            Text("Set it up by walking")
        } footer: {
            Text("Easiest way. Keep your device with you for both steps. Turn on Practice mode (under Behaviour) first if you do not want the Mac to lock while you measure.")
        }
        .disabled(model.deviceID == nil || running != nil)
    }
}

struct DistancePage: View {
    @Environment(Model.self) private var model

    private func slider(_ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading) {
            Slider(value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
                   in: Double(range.lowerBound)...Double(range.upperBound)) { EmptyView() }
            minimumValueLabel: { Text("Farther") } maximumValueLabel: { Text("Closer") }
            .labelsHidden()
            Text("\(Distance.words(value.wrappedValue))  ·  \(value.wrappedValue) dBm").font(.caption).foregroundStyle(.secondary)
        }
    }

    var body: some View {
        @Bindable var model = model
        Form {
            Calibration()
            Section("Unlocking") {
                Toggle("Unlock when I come back", isOn: $model.autoUnlock)
                if model.autoUnlock {
                    slider(Binding(get: { model.unlockRSSI }, set: { model.unlockRSSI = max($0, model.lockRSSI + 5) }), -90 ... -35)
                }
            }
            Section("Locking") {
                Toggle("Lock when I walk away", isOn: $model.autoLock)
                if model.autoLock {
                    slider(Binding(get: { model.lockRSSI }, set: { model.lockRSSI = min($0, model.unlockRSSI - 5) }), -95 ... -40)
                    Picker("Wait before locking", selection: $model.lockDelay) {
                        ForEach([2, 5, 15, 30, 60, 120, 300], id: \.self) { Text(duration($0)).tag($0) }
                    }
                    Picker("Lock if the signal disappears for", selection: $model.signalTimeout) {
                        ForEach([30, 60, 120, 300, 600], id: \.self) { Text(duration($0)).tag($0) }
                    }
                }
            }
            Section("Right now") { SignalChart() }
        }
        .formStyle(.grouped)
    }

    private func duration(_ s: Int) -> String {
        Duration.seconds(s).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
    }
}

struct Explained: View {
    var title: String
    var help: String
    var symbol: String
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            Label { Text(title); Text(help) } icon: { Image(systemName: symbol) }
        }
    }
}

struct BehaviourPage: View {
    @Environment(Model.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Try it safely") {
                Explained(title: "Practice mode", help: "Shows what would happen without locking or unlocking.", symbol: "graduationcap", isOn: $model.practice)
            }
            Section("When you walk away") {
                Explained(title: "Pause music and video", help: "Plays again after you unlock.", symbol: "pause.circle", isOn: $model.pauseMedia)
                Explained(title: "Stay unlocked during calls", help: "Does not lock while a microphone is in use. Less secure.", symbol: "mic", isOn: $model.stayOpenOnCalls)
                Explained(title: "Show the screen saver instead", help: "Set macOS to ask for a password after the screen saver.", symbol: "sparkles.tv", isOn: $model.useScreensaver)
                Explained(title: "Turn the screen off", help: "Saves battery after locking.", symbol: "moon", isOn: $model.displayOff)
                    .disabled(model.useScreensaver)
                Explained(title: "Tell me when it locks", help: "Shows a notification with the reason.", symbol: "bell", isOn: $model.notify)
            }
            Section("When you come back") {
                Explained(title: "Wake the screen", help: "Lights up as you approach.", symbol: "sun.max", isOn: $model.wakeOnApproach)
            }
            Section("General") {
                Explained(title: "Open at login", help: "Nearlock starts quietly in the menu bar.", symbol: "power", isOn: $model.opensAtLogin)
                Explained(title: "Listen only", help: "Never connects to your device. Turn on if headphones or a mouse start stuttering.", symbol: "ear", isOn: $model.passiveMode)
            }
        }
        .formStyle(.grouped)
    }
}

struct ActivityPage: View {
    @Environment(Model.self) private var model
    var body: some View {
        if model.activity.isEmpty {
            ContentUnavailableView("Nothing yet", systemImage: "clock", description: Text("Locks and unlocks will be listed here."))
        } else {
            List {
                ForEach(model.activity) { item in
                    HStack {
                        Label(item.text, systemImage: item.symbol)
                        Spacer()
                        Text(item.date, format: .dateTime.day().month().hour().minute()).foregroundStyle(.secondary)
                    }
                }
                Button("Clear History", role: .destructive) { model.clearActivity() }
            }
        }
    }
}

struct Step<Action: View>: View {
    var done: Bool
    var title: String
    var help: String
    @ViewBuilder var action: Action
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? Color.green : .secondary).font(.title3)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(help).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                action
            }
        }
        .padding(.vertical, 4)
    }
}

struct SetupPage: View {
    @Environment(Model.self) private var model
    @State private var password = ""
    @State private var problem = ""
    private let refresh = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    private func savePassword() {
        if !Password.isCorrect(password) { problem = "That is not your Mac login password. Try again." }
        else if !Password.save(password) { problem = "macOS could not save it in your Keychain." }
        else { problem = ""; password = "" }
        model.refreshPermissions()
    }

    var body: some View {
        Form {
            Section("Four steps and you're done") {
                Step(done: model.bluetooth == .poweredOn, title: "Allow Bluetooth", help: "Used to sense how close your device is.") {
                    if model.bluetooth != .poweredOn { Button("Open Settings") { Mac.openSettings("Privacy_Bluetooth") } }
                }
                Step(done: model.deviceID != nil, title: "Choose your device", help: "The iPhone, Apple Watch or tag you carry.") {
                    Button(model.deviceID == nil ? "Choose Device" : "Change") { model.page = .device }
                }
                Step(done: model.hasPassword, title: "Save your Mac password",
                     help: "Needed only to unlock for you. It is checked, then stored in your Mac's Keychain and never sent anywhere.") {
                    if model.hasPassword {
                        Button("Forget Password") { Password.delete(); model.refreshPermissions() }
                    } else {
                        HStack {
                            SecureField("Mac login password", text: $password).labelsHidden().textFieldStyle(.roundedBorder).frame(maxWidth: 240).onSubmit(savePassword)
                            Button("Save", action: savePassword).disabled(password.isEmpty)
                        }
                        if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
                    }
                }
                Step(done: model.canType, title: "Allow Accessibility",
                     help: "Lets Nearlock type your password at the lock screen. In the list that opens (newer Macs call it System & App Protection Override), switch Nearlock on. If it is missing, click + and choose Nearlock in Applications.") {
                    if !model.canType { Button("Open Settings") { Mac.requestAccessibility() } }
                }
            }
            Section("Common questions") {
                DisclosureGroup("Does my iPhone need an app?") { Text("No. Keep Bluetooth on. Nothing is installed on it.") }
                DisclosureGroup("It locks while I'm still sitting here") { Text("Measure again under Distance & Timing, or choose a longer wait before locking.") }
                DisclosureGroup("It does not unlock") { Text("Check the four steps above. After a restart you must type your password once yourself. Nearlock only tries once per lock.") }
                DisclosureGroup("Is this as safe as typing a password?") { Text("No. Anyone near your Mac while your device is also near can use it. Use it where you trust the people around you.") }
            }
            Section {
                Text("Nearlock is built on the ideas and Bluetooth approach of BLEUnlock, © Takeshi Sone, MIT License.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onReceive(refresh) { _ in model.refreshPermissions() }
    }
}

struct MenuPanel: View {
    @Environment(Model.self) private var model
    @Environment(\.openWindow) private var openWindow

    private func open(_ page: Page) {
        model.page = page
        openWindow(id: "main")
        NSApp.activate()
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                StatusOrb(size: 52)
                VStack(alignment: .leading) {
                    Text(model.headline).font(.headline)
                    Text(model.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button { model.lockNow() } label: { Label("Lock Now", systemImage: "lock.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent)
                    PauseMenu().buttonStyle(.glass).fixedSize()
                }
            }
            .controlSize(.large)
            Divider()
            HStack {
                Button("Open Nearlock", systemImage: "macwindow") { open(model.setupComplete ? .home : .setup) }
                Spacer()
                Button("Quit", systemImage: "power") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 300)
    }
}
