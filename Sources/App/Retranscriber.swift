import Foundation
import Combine

/// Runs VoxScriber again with JSON output, so every segment gets exact timestamps.
@MainActor
final class Retranscriber: ObservableObject {
    @Published var language = UserDefaults.standard.string(forKey: "vs.language") ?? ""
    @Published var model = UserDefaults.standard.string(forKey: "vs.model") ?? "large-v3-turbo"
    @Published var speakers = ""
    @Published private(set) var log = ""
    @Published private(set) var isRunning = false
    @Published private(set) var finished = false

    static let models = ["parakeet-v3", "large-v3-turbo", "large", "large-4bit", "large-8bit", "medium", "small", "base", "tiny"]

    private var process: Process?
    private var tempDir: URL?
    private var formats: [String] = ["json"]

    func start(project: TranscriptProject, onDone: @escaping @MainActor () -> Void) {
        guard let audio = project.audioURL else { return }
        UserDefaults.standard.set(language, forKey: "vs.language")
        UserDefaults.standard.set(model, forKey: "vs.model")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("sayswho-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        tempDir = tmp

        formats = Array(Set(project.presentFormats.map(\.rawValue) + ["json"])).sorted()
        var args = ["voxscriber", audio.path, "--output", tmp.path, "--formats", formats.joined(separator: ","), "--model", model]
        let lang = language.trimmingCharacters(in: .whitespaces)
        if !lang.isEmpty { args += ["--language", lang] }
        if let n = Int(speakers.trimmingCharacters(in: .whitespaces)), n > 0 { args += ["--speakers", String(n)] }

        // Through a login shell, so PATH (ffmpeg, ~/.local/bin) and HF_TOKEN from your shell profile are available.
        let command = "export PATH=\"$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH\"; exec "
            + args.map(Self.shellQuote).joined(separator: " ")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-l", "-i", "-c", command]
        p.currentDirectoryURL = project.directory
        var env = ProcessInfo.processInfo.environment
        env["PYTHONUNBUFFERED"] = "1"
        env["TERM"] = "dumb"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard !data.isEmpty, let s = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in self?.append(s) }
        }
        p.terminationHandler = { [weak self] proc in
            pipe.fileHandleForReading.readabilityHandler = nil
            let status = proc.terminationStatus
            Task { @MainActor in self?.finish(status: status, project: project, audio: audio, onDone: onDone) }
        }
        log = "$ " + args.joined(separator: " ") + "\n\n"
        finished = false
        isRunning = true
        do { try p.run(); process = p } catch {
            append(String(localized: "Could not start VoxScriber: \(error.localizedDescription)") + "\n")
            isRunning = false
        }
    }

    func cancel() {
        process?.terminate()
    }

    private func append(_ s: String) {
        log += s.replacingOccurrences(of: "\r", with: "\n")
        if log.count > 60_000 { log = String(log.suffix(50_000)) }
    }

    private func finish(status: Int32, project: TranscriptProject, audio: URL, onDone: @escaping @MainActor () -> Void) {
        isRunning = false
        process = nil
        defer { if let t = tempDir { try? FileManager.default.removeItem(at: t) } }
        guard status == 0, let tmp = tempDir else {
            append("\n" + String(localized: "VoxScriber stopped (code \(Int(status))). Nothing was changed.") + "\n")
            return
        }
        let audioStem = audio.deletingPathExtension().lastPathComponent
        let newJSON = tmp.appendingPathComponent(audioStem + ".json")
        let fm = FileManager.default
        guard fm.fileExists(atPath: newJSON.path) else {
            append("\n" + String(localized: "No JSON output found. Nothing was changed.") + "\n")
            return
        }
        do {
            // Move this transcript's existing files out of the way, into a subfolder.
            let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd HH.mm"
            let archive = project.directory.appendingPathComponent(String(localized: "\(project.stem) (old version \(df.string(from: Date())))"))
            let names = Set(TranscriptFormat.allCases.map { "\(project.stem).\($0.rawValue)" } + project.auxiliaryFileNames)
            let old = try fm.contentsOfDirectory(at: project.directory, includingPropertiesForKeys: nil).filter {
                names.contains($0.lastPathComponent)
            }
            if !old.isEmpty {
                try fm.createDirectory(at: archive, withIntermediateDirectories: true)
                for u in old { try fm.moveItem(at: u, to: archive.appendingPathComponent(u.lastPathComponent)) }
                append("\n" + String(localized: "Old files moved to: \(archive.lastPathComponent)") + "\n")
            }
            for ext in formats {
                let src = tmp.appendingPathComponent(audioStem + "." + ext)
                if fm.fileExists(atPath: src.path) {
                    try fm.moveItem(at: src, to: project.directory.appendingPathComponent(project.stem + "." + ext))
                }
            }
            append(String(localized: "Done. The transcript has been reloaded, now with exact timestamps.") + "\n")
            finished = true
            onDone()
        } catch {
            append("\n" + String(localized: "Error while placing the new files: \(error.localizedDescription)") + "\n")
        }
    }

    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
