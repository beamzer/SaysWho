import SwiftUI
import UniformTypeIdentifiers

// MARK: - Main window

struct ContentView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: AudioPlayer

    var body: some View {
        Group {
            if model.project == nil {
                EmptyStateView(model: model, highlighted: model.dropTargeted)
            } else {
                VStack(spacing: 0) {
                    HSplitView {
                        SpeakersPanel(model: model, player: player)
                            .frame(minWidth: 300, idealWidth: 350, maxWidth: 480)
                        VStack(spacing: 0) {
                            Banners(model: model, player: player)
                            HStack(spacing: 0) {
                                SegmentList(model: model, player: player)
                                Divider()
                                TimelineBar(model: model, player: player)
                            }
                        }
                        .frame(minWidth: 480)
                    }
                    Divider()
                    PlayerBar(model: model, player: player, clock: player.clock)
                }
            }
        }
        .navigationTitle(model.project?.stem ?? "SaysWho")
        .navigationSubtitle(model.isDirty ? Text("Unsaved changes") : Text(verbatim: ""))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { model.showOpenPanel() } label: { Label("Open", systemImage: "folder") }
                    .help("Open another transcript (⌘O)")
                if model.project != nil {
                    Button { model.save() } label: {
                        Label("Save", systemImage: model.isDirty ? "square.and.arrow.down.fill" : "square.and.arrow.down")
                    }
                    .help("Write the names into all transcript files (⌘S)")
                    .disabled(!model.isDirty)
                }
            }
        }
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Search text, e.g. \u{201C}my name is\u{201D}")
        .onDrop(of: [.fileURL], isTargeted: $model.dropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url { Task { @MainActor in model.open(url) } }
            }
            return true
        }
        .overlay(alignment: .bottom) {
            if let msg = model.statusMessage {
                Text(msg)
                    .font(.callout)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(radius: 4)
                    .padding(.bottom, 80)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.statusMessage)
        .alert("Something went wrong", isPresented: Binding(get: { model.errorMessage != nil },
                                                         set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.errorMessage ?? "") }
        .sheet(isPresented: $model.showRetranscribe) {
            RetranscribeSheet(model: model)
        }
    }
}

// MARK: - Start screen

struct EmptyStateView: View {
    @ObservedObject var model: AppModel
    var highlighted: Bool

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.2.wave.2")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.tint)
            Text(verbatim: "SaysWho").font(.largeTitle.weight(.semibold))
            Text("Open a VoxScriber transcript. Listen to a fragment of each speaker and replace SPEAKER_00, SPEAKER_01 … with the real names.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 460)
            Button { model.showOpenPanel() } label: {
                Label("Open Transcript or Recording…", systemImage: "folder").padding(.horizontal, 8)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            Text("or drop a .txt, .json, .md or audio file here").font(.callout).foregroundStyle(.tertiary)

            let recent = NSDocumentController.shared.recentDocumentURLs.prefix(5)
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recent").font(.headline).foregroundStyle(.secondary)
                    ForEach(Array(recent), id: \.self) { url in
                        Button { model.open(url) } label: {
                            Label(url.lastPathComponent, systemImage: "doc.text")
                        }
                        .buttonStyle(.link)
                    }
                }
                .padding(.top, 12)
            }

            VStack(alignment: .leading, spacing: 4) {
                Label("Tip: let VoxScriber also write JSON for exact fragments:", systemImage: "lightbulb")
                Text(verbatim: "voxscriber recording.m4a --formats txt,json")
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(.leading, 24)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.top, 16)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(highlighted ? Color.accentColor.opacity(0.08) : Color.clear)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8]))
                .foregroundStyle(highlighted ? Color.accentColor : Color.clear)
                .padding(12)
        )
    }
}

// MARK: - Banners above the list

struct Banners: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: AudioPlayer

    var body: some View {
        VStack(spacing: 0) {
            if let p = model.project {
                if p.audioURL == nil {
                    banner(icon: "speaker.slash", color: .red,
                           text: Text("No audio file found for \u{201C}\(p.stem)\u{201D}. Choose the recording to be able to listen to fragments.")) {
                        Button("Choose Audio File…") { model.chooseAudio() }
                    }
                } else if p.timingsAreEstimated {
                    banner(icon: "clock.badge.questionmark", color: .orange,
                           text: Text("This transcript has no timestamps (.md only). Fragment positions are estimated and can be far off; use ±5 s in the player bar if needed.")) {
                        Button("Create Exact Timestamps…") { model.showRetranscribe = true }
                    }
                } else if p.timingsAreCoarse {
                    banner(icon: "info.circle", color: .blue,
                           text: Text("TXT only has whole seconds. With short turns (\u{201C}Yes.\u{201D}) you sometimes still hear the previous speaker. Let VoxScriber also write JSON for exact times; the app then uses it automatically.")) {
                        Button("Create JSON…") { model.showRetranscribe = true }
                    }
                }
            }
        }
    }

    private func banner<B: View>(icon: String, color: Color, text: Text, @ViewBuilder button: () -> B) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon).foregroundStyle(color).font(.title3)
            text.font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            button()
        }
        .padding(10)
        .background(color.opacity(0.10))
        .overlay(alignment: .bottom) { Divider() }
    }
}

// MARK: - Speakers

struct SpeakersPanel: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: AudioPlayer
    @FocusState private var focused: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Speakers").font(.title3.weight(.semibold))
                Spacer()
                let named = model.labels.filter { model.isNamed($0) }.count
                Text("\(named) of \(model.labels.count) named")
                    .font(.callout)
                    .foregroundStyle(named == model.labels.count ? .green : .secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(model.labels, id: \.self) { label in
                        SpeakerCard(model: model, player: player, label: label, focused: $focused)
                    }
                }
                .padding(12)
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Label("Two labels with the same name are merged into one person.", systemImage: "info.circle")
                Label("Saving updates all VoxScriber files of this recording; the original is kept as .original.", systemImage: "doc.on.doc")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(12)
            HStack {
                Button("Clear All Names") { for l in model.labels { model.names[l] = "" } }
                    .disabled(model.labels.allSatisfy { !model.isNamed($0) })
                Spacer()
                Button { model.save() } label: { Label("Save", systemImage: "square.and.arrow.down") }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.isDirty)
            }
            .padding([.horizontal, .bottom], 12)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .onChange(of: model.focusRequest) { req in
            if let req { focused = req; model.focusRequest = nil }
        }
    }
}

struct SpeakerCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: AudioPlayer
    let label: String
    var focused: FocusState<String?>.Binding

    private var isThisPlaying: Bool {
        guard let id = player.playingSegmentID else { return false }
        return model.segments.first { $0.id == id }?.label == label
    }

    var body: some View {
        let color = model.color(for: label)
        let filtered = model.filterLabel == label
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 12, height: 12)
                Text(label).font(.system(.callout, design: .monospaced).weight(.medium))
                if model.isNamed(label) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.callout)
                }
                Spacer()
                Text("\(model.segmentCount(label))× · \(model.speakingTime(label).clock)")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    .help("Number of turns and total speaking time")
            }
            HStack(spacing: 6) {
                TextField("Name of this person", text: model.binding(for: label))
                    .textFieldStyle(.roundedBorder)
                    .focused(focused, equals: label)
                    .onSubmit { focused.wrappedValue = nextUnnamed() }
                NameMenu(model: model, label: label) {
                    Image(systemName: "person.crop.circle.badge.plus")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Choose a previously used name")
            }
            HStack(spacing: 8) {
                Button {
                    if isThisPlaying { player.togglePause() }
                    else { model.playSample(for: label) }
                } label: {
                    Label(isThisPlaying && player.isPlaying ? LocalizedStringKey("Pause") : "Listen",
                          systemImage: isThisPlaying && player.isPlaying ? "pause.fill" : "play.fill")
                        .frame(minWidth: 78)
                }
                .disabled(!player.isLoaded)
                Button { model.playSample(for: label) } label: {
                    Label("Another Fragment", systemImage: "forward.fill")
                }
                .disabled(!player.isLoaded || model.segmentCount(label) < 2)
                .help("Play another (shorter) fragment of this speaker")
                Spacer()
                Toggle(isOn: Binding(get: { filtered }, set: { model.filterLabel = $0 ? label : nil })) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
                .toggleStyle(.button)
                .help("Show only this speaker’s turns")
            }
            .controlSize(.small)
            let shared = model.sharesName(label)
            if !shared.isEmpty {
                Label("Same person as \(shared.joined(separator: ", "))", systemImage: "link")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(isThisPlaying ? 0.16 : 0.07)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color.opacity(filtered || isThisPlaying ? 0.9 : 0.25),
                                                                 lineWidth: filtered || isThisPlaying ? 2 : 1))
    }

    private func nextUnnamed() -> String? {
        guard let i = model.labels.firstIndex(of: label) else { return nil }
        return model.labels[(i + 1)...].first { !model.isNamed($0) }
    }
}

/// Menu to pick a name: names from this transcript (merging) and previously used names.
struct NameMenu<L: View>: View {
    @ObservedObject var model: AppModel
    let label: String
    @ViewBuilder var content: () -> L

    var body: some View {
        Menu {
            let inThis = Array(Set(model.labels.filter { $0 != label && model.isNamed($0) }.map { model.displayName($0) }))
                .sorted()
            if !inThis.isEmpty {
                Section("Same Person As …") {
                    ForEach(inThis, id: \.self) { n in Button(n) { model.names[label] = n } }
                }
            }
            let known = model.knownNames.filter { !inThis.contains($0) }
            if !known.isEmpty {
                Section("Previously Used") {
                    ForEach(known, id: \.self) { n in Button(n) { model.names[label] = n } }
                }
            }
            Divider()
            Button("Type a Name…") { model.focusRequest = label }
            if model.isNamed(label) {
                Button("Clear Name (Back to \(label))") { model.names[label] = "" }
            }
            if !model.knownNames.isEmpty {
                Menu("Forget a Previously Used Name") {
                    ForEach(model.knownNames, id: \.self) { n in Button(n) { model.forgetKnownName(n) } }
                }
            }
        } label: { content() }
    }
}

// MARK: - Turns

struct SegmentList: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: AudioPlayer

    var body: some View {
        let visible = model.visibleSegments
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Turns").font(.headline)
                if let f = model.filterLabel {
                    Button { model.filterLabel = nil } label: {
                        Label("Only \(model.displayName(f))", systemImage: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
                Toggle(isOn: $model.expandAll) {
                    Label("Expand All", systemImage: model.expandAll ? "checkmark" : "arrow.up.and.down.text.horizontal")
                }
                .toggleStyle(.button)
                .controlSize(.small)
                .fixedSize()
                .help("Show the full text of all turns")
                Spacer()
                Text("\(visible.count) of \(model.segments.count)").font(.callout).foregroundStyle(.secondary)
                Text("Space = play/pause · double-click = play turn")
                    .font(.caption).foregroundStyle(.tertiary).lineLimit(1)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            Divider()
            ScrollViewReader { proxy in
                List(visible, selection: $model.selectedSegmentID) { seg in
                    SegmentRow(model: model, player: player, segment: seg,
                               isSelected: model.selectedSegmentID == seg.id)
                        .tag(seg.id)
                        .id(seg.id)
                }
                .listStyle(.inset)
                .contextMenu(forSelectionType: Int.self) { ids in
                    if let id = ids.first, let seg = model.segments.first(where: { $0.id == id }) {
                        Button("Play") { model.play(seg) }
                        Button("Show Only Turns of \(model.displayName(seg.label))") { model.filterLabel = seg.label }
                    }
                } primaryAction: { ids in
                    if let id = ids.first, let seg = model.segments.first(where: { $0.id == id }) { model.play(seg) }
                }
                .onChange(of: model.scrollRequest) { request in
                    guard let request else { return }
                    let id = request.id
                    // Following: near the top, so you can read ahead. Otherwise in the middle.
                    let anchor = request.following ? UnitPoint(x: 0.5, y: 0.15) : .center
                    // A long List with rows of varying height misjudges the position at first; correct twice
                    // more once the rows around the target have been laid out.
                    if request.following {
                        withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(id, anchor: anchor) }
                    } else {
                        proxy.scrollTo(id, anchor: anchor)
                    }
                    for delay in request.following ? [0.4] : [0.08, 0.25] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                            guard model.scrollRequest == request else { return }     // there is a newer target
                            proxy.scrollTo(id, anchor: anchor)
                        }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        if model.scrollRequest == request { model.scrollRequest = nil }
                    }
                }
            }
        }
    }
}

struct SegmentRow: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: AudioPlayer
    let segment: Segment
    let isSelected: Bool

    var body: some View {
        let playing = player.playingSegmentID == segment.id
        let estimated = model.project?.timingsAreEstimated ?? false
        HStack(alignment: .top, spacing: 10) {
            Button { model.play(segment) } label: {
                Image(systemName: playing && player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(model.color(for: segment.label))
            }
            .buttonStyle(.borderless)
            .disabled(!player.isLoaded)
            .help(playing && player.isPlaying ? LocalizedStringKey("Pause") : "Play this turn")
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text((estimated ? "≈ " : "") + segment.start.clock)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                    SpeakerChip(model: model, label: segment.label)
                    if !estimated {
                        Text(String(format: "%.0f s", max(0, segment.end - segment.start)))
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                Text(segment.text)
                    .lineLimit(model.expandAll || isSelected || playing ? nil : 3)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(playing ? model.color(for: segment.label).opacity(0.15) : nil)
    }
}

/// Coloured label with the current name; clicking opens the name menu.
struct SpeakerChip: View {
    @ObservedObject var model: AppModel
    let label: String

    var body: some View {
        let color = model.color(for: label)
        NameMenu(model: model, label: label) {
            HStack(spacing: 4) {
                Text(model.displayName(label)).fontWeight(.semibold)
                if model.isNamed(label) {
                    Text(label).font(.caption2.monospaced()).opacity(0.7)
                }
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .font(.caption)
        .padding(.horizontal, 8).padding(.vertical, 2)
        .background(Capsule().fill(color.opacity(0.18)))
        .overlay(Capsule().strokeBorder(color.opacity(0.6)))
        .help("Click to assign a name to \(label)")
    }
}

// MARK: - Player bar

struct PlayerBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: AudioPlayer
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                Button { model.skip(-5) } label: { Image(systemName: "gobackward.5") }
                    .help("Back 5 seconds (⌘←)")
                Button { model.togglePlayback() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").frame(width: 18)
                }
                .help("Play on from here, the list follows (Space)")
                Button { model.skip(5) } label: { Image(systemName: "goforward.5") }
                    .help("Forward 5 seconds (⌘→)")
                Text("\(clock.currentTime.clock) / \(player.duration.clock)")
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 120)
                Slider(value: Binding(get: { min(clock.currentTime, max(player.duration, 0.01)) },
                                      set: { model.seek(to: $0) }),
                       in: 0...max(player.duration, 0.01))
                Picker("", selection: $player.rate) {
                    Text("0.75×").tag(Float(0.75))
                    Text("1×").tag(Float(1.0))
                    Text("1.25×").tag(Float(1.25))
                    Text("1.5×").tag(Float(1.5))
                    Text("2×").tag(Float(2.0))
                }
                .labelsHidden()
                .frame(width: 80)
                .help("Playback speed")
            }
            .buttonStyle(.borderless)
            .disabled(!player.isLoaded)
            HStack(spacing: 8) {
                if let seg = model.currentSegment {
                    Circle().fill(model.color(for: seg.label)).frame(width: 8, height: 8)
                    Text(model.displayName(seg.label)).font(.caption.weight(.semibold))
                    Text(seg.text).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                } else if let audio = model.project?.audioURL {
                    Image(systemName: "waveform").font(.caption).foregroundStyle(.secondary)
                    Text(audio.lastPathComponent).font(.caption).foregroundStyle(.secondary)
                    Button("Other Audio File…") { model.chooseAudio() }.buttonStyle(.link).font(.caption)
                }
                Spacer()
            }
            .frame(height: 16)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.bar)
    }
}

// MARK: - Transcribe again

struct RetranscribeSheet: View {
    @ObservedObject var model: AppModel
    @StateObject private var runner = Retranscriber()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Create Exact Timestamps").font(.title2.weight(.semibold))
            Text("VoxScriber processes the recording again and now also writes a JSON file with the start and end time of every turn. Speaker detection may come out slightly differently; you assign the names again afterwards.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("The same kinds of files as now are created (\(model.project?.presentFormats.map(\.rawValue).joined(separator: ", ") ?? "")), plus JSON. The current files of \u{201C}\(model.project?.stem ?? "")\u{201D} are first moved to a subfolder \u{201C}(old version …)\u{201D}; nothing is lost.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)

            Form {
                TextField("Language", text: $runner.language, prompt: Text("automatic, or e.g. en, nl"))
                Picker("Model", selection: $runner.model) {
                    ForEach(Retranscriber.models, id: \.self) { Text($0).tag($0) }
                }
                TextField("Number of speakers (optional)", text: $runner.speakers, prompt: Text("automatic"))
            }
            .disabled(runner.isRunning)
            .frame(maxWidth: 420)

            ScrollViewReader { proxy in
                ScrollView {
                    (runner.log.isEmpty ? Text("VoxScriber output appears here.") : Text(verbatim: runner.log))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(runner.log.isEmpty ? .tertiary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(8)
                    Color.clear.frame(height: 1).id("end")
                }
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                .onChange(of: runner.log) { _ in proxy.scrollTo("end", anchor: .bottom) }
            }
            .frame(minHeight: 180)

            HStack {
                if runner.isRunning {
                    ProgressView().controlSize(.small)
                    Text("Working… this can take several minutes.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if runner.isRunning {
                    Button("Stop") { runner.cancel() }
                } else {
                    Button(runner.finished ? LocalizedStringKey("Close") : "Cancel") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    if !runner.finished {
                        Button("Start") {
                            guard let p = model.project, model.confirmDiscardChanges() else { return }
                            runner.start(project: p) {
                                model.open(p.directory.appendingPathComponent(p.stem + ".json"), askToDiscard: false)
                            }
                        }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.project?.audioURL == nil)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 620, height: 600)
        .interactiveDismissDisabled(runner.isRunning)
    }
}
