import Foundation

var failures = 0
func check(_ cond: Bool, _ msg: String, file: String = #file, line: Int = #line) {
    if cond { print("  ok  \(msg)") } else { print("  FAIL \(msg) (line \(line))"); failures += 1 }
}

let md = """
# Title

**SPEAKER_00:** Hello, I am Jan. SPEAKER_01 said: **SPEAKER_01:** leave alone.

**SPEAKER_01:** Hi Jan.

**SPEAKER_00:** Goodbye.

"""
let txt = """
[00:00] SPEAKER_00: Hello, I am Jan.

[00:05] SPEAKER_01: Hi Jan.
[123:07] SPEAKER_00: Goodbye.
"""
let srt = """
1
00:00:00,000 --> 00:00:04,500
[SPEAKER_00] Hello, I am
Jan.

2
00:00:05,000 --> 00:00:07,250
[SPEAKER_01] Hi Jan.

"""
let vtt = """
WEBVTT

00:00:00.000 --> 00:00:04.500
<v SPEAKER_00>Hello, I am Jan.

00:00:05.000 --> 00:00:07.250
<v SPEAKER_01>Hi Jan.

"""
let json = """
{
  "segments": [
    {
      "speaker": "SPEAKER_00",
      "text": "Hello",
      "start": 0.0,
      "end": 4.5,
      "words": [
        {"text": "SPEAKER_01", "start": 0.0, "end": 1.0, "speaker": "SPEAKER_00", "confidence": 1.0}
      ]
    },
    {
      "speaker": "SPEAKER_01",
      "text": "Hi",
      "start": 5.0,
      "end": 7.25,
      "words": []
    }
  ],
  "speakers": [
    "SPEAKER_00",
    "SPEAKER_01"
  ],
  "duration": 8.0,
  "language": "nl"
}
"""

print("Parsing")
let pm = TranscriptParser.parseMD(md)
check(pm.count == 3 && pm[0].label == "SPEAKER_00" && pm[1].label == "SPEAKER_01", "md: 3 segments with labels")
let pt = TranscriptParser.parseTXT(txt)
check(pt.count == 3 && pt[1].start == 5 && pt[2].start == 123 * 60 + 7, "txt: times including >99 minutes")
let ps = TranscriptParser.parseSRT(srt)
check(ps.count == 2 && ps[0].text == "Hello, I am Jan." && ps[1].end == 7.25, "srt: multi-line text and times")
let pv = TranscriptParser.parseVTT(vtt)
check(pv.count == 2 && pv[1].label == "SPEAKER_01" && pv[1].start == 5, "vtt")
let pj = TranscriptParser.parseJSON(json)
check(pj.count == 2 && pj[1].end == 7.25, "json")

print("Applying")
let map = ["SPEAKER_00": "Jan de Vries", "SPEAKER_01": "Piet \"PJ\" Jansen"]
let md2 = SpeakerRenamer.apply(map, to: md, format: .md)
check(md2.contains("**Jan de Vries:** Hello, I am Jan. SPEAKER_01 said: **SPEAKER_01:** leave alone."), "md: only the speaker position at line start")
check(md2.contains("**Piet \"PJ\" Jansen:** Hi Jan."), "md: second speaker")
check(TranscriptParser.parseMD(md2).map(\.label) == ["Jan de Vries", "Piet \"PJ\" Jansen", "Jan de Vries"], "md: still parseable")
let txt2 = SpeakerRenamer.apply(map, to: txt, format: .txt)
check(txt2.contains("[123:07] Jan de Vries: Goodbye."), "txt")
let srt2 = SpeakerRenamer.apply(map, to: srt, format: .srt)
check(srt2.contains("[Jan de Vries] Hello, I am\nJan."), "srt")
let vtt2 = SpeakerRenamer.apply(map, to: vtt, format: .vtt)
check(vtt2.contains("<v Piet \"PJ\" Jansen>Hi Jan."), "vtt")
let json2 = SpeakerRenamer.apply(map, to: json, format: .json)
let obj = try! JSONSerialization.jsonObject(with: json2.data(using: .utf8)!) as! [String: Any]
let segs = obj["segments"] as! [[String: Any]]
check(segs[1]["speaker"] as? String == "Piet \"PJ\" Jansen", "json: valid escaping")
let w = (segs[0]["words"] as! [[String: Any]])[0]
check(w["speaker"] as? String == "Jan de Vries" && w["text"] as? String == "SPEAKER_01", "json: word speaker changed, word text not")
check(obj["speakers"] as? [String] == ["Jan de Vries", "Piet \"PJ\" Jansen"], "json: speakers list")

print("Merging (two labels, one person)")
let merged = SpeakerRenamer.apply(["SPEAKER_00": "Jan", "SPEAKER_01": "Jan"], to: json, format: .json)
let mobj = try! JSONSerialization.jsonObject(with: merged.data(using: .utf8)!) as! [String: Any]
check(mobj["speakers"] as? [String] == ["Jan"], "json: duplicate name listed once")
check(SpeakerRenamer.apply(["SPEAKER_00": "  "], to: md, format: .md) == md, "empty name keeps the label")

print("Project: save, backup, reassign")
let dir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory())
    .appendingPathComponent("projecttest-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
try! md.write(to: dir.appendingPathComponent("meeting-2026.md"), atomically: true, encoding: .utf8)
try! json.write(to: dir.appendingPathComponent("meeting-2026.json"), atomically: true, encoding: .utf8)
try! "x".write(to: dir.appendingPathComponent("meeting-2026.txt"), atomically: true, encoding: .utf8) // not VoxScriber output
FileManager.default.createFile(atPath: dir.appendingPathComponent("2026.m4a").path, contents: Data())

let p = try! TranscriptProject(opening: dir.appendingPathComponent("meeting-2026.md"))
check(p.timingFormat == .json && p.labels == ["SPEAKER_00", "SPEAKER_01"], "json chosen as timing source")
check(p.audioURL?.lastPathComponent == "2026.m4a", "audio found by part of the name")
p.names = ["SPEAKER_00": "Jan", "SPEAKER_01": "Jan"]
let written = try! p.save()
check(written.count == 2, "md and json updated, foreign txt skipped")
check(FileManager.default.fileExists(atPath: dir.appendingPathComponent("meeting-2026.md.original").path), "backup created")
check(try! String(contentsOf: dir.appendingPathComponent("meeting-2026.txt"), encoding: .utf8) == "x", "foreign txt untouched")

// Reopen via the audio file, then undo the merge.
let p2 = try! TranscriptProject(opening: dir.appendingPathComponent("2026.m4a"))
check(p2.stem == "meeting-2026" && p2.labels == ["SPEAKER_00", "SPEAKER_01"], "reopening shows the original labels")
check(p2.names == ["SPEAKER_00": "Jan", "SPEAKER_01": "Jan"], "names from sidecar file")
p2.names["SPEAKER_01"] = "Piet"
try! p2.save()
let md3 = try! String(contentsOf: dir.appendingPathComponent("meeting-2026.md"), encoding: .utf8)
check(md3.contains("**Jan:** Hello") && md3.contains("**Piet:** Hi Jan."), "merge undone from the original")

// Without a sidecar: derive names from original vs current.
try! FileManager.default.removeItem(at: p2.sidecarURL)
let p3 = try! TranscriptProject(opening: dir.appendingPathComponent("meeting-2026.json"))
check(p3.names == ["SPEAKER_00": "Jan", "SPEAKER_01": "Piet"], "names derived without sidecar")

// MD only: estimated times.
let dir2 = dir.appendingPathComponent("mdonly")
try! FileManager.default.createDirectory(at: dir2, withIntermediateDirectories: true)
try! md.write(to: dir2.appendingPathComponent("x.md"), atomically: true, encoding: .utf8)
let p4 = try! TranscriptProject(opening: dir2.appendingPathComponent("x.md"))
p4.estimateTimings(duration: 100)
check(p4.timingsAreEstimated && p4.segments.last!.end > 99.9 && p4.segments[1].start > 0, "md: estimated times span the whole duration")

// TXT with an audio file that has a completely different name (like transcript.txt + audio.m4a).
let dir3 = dir.appendingPathComponent("txtfolder")
try! FileManager.default.createDirectory(at: dir3, withIntermediateDirectories: true)
try! txt.write(to: dir3.appendingPathComponent("transcript.txt"), atomically: true, encoding: .utf8)
FileManager.default.createFile(atPath: dir3.appendingPathComponent("audio.m4a").path, contents: Data())
let p5 = try! TranscriptProject(opening: dir3.appendingPathComponent("transcript.txt"))
check(p5.audioURL?.lastPathComponent == "audio.m4a" && p5.timingFormat == .txt && p5.timingsAreCoarse, "txt: the only audio in the folder is found")
let p6 = try! TranscriptProject(opening: dir3.appendingPathComponent("audio.m4a"))
check(p6.stem == "transcript" && p6.segments.count == 3, "opening the audio finds the only transcript in the folder")
check(p6.segments[0].end == 5 && p6.segments[1].start == 5, "txt: end time = start of next turn")

// Files from earlier Dutch-only versions (.origineel backup, .sprekers.json sidecar) keep working.
let dir4 = dir.appendingPathComponent("legacy")
try! FileManager.default.createDirectory(at: dir4, withIntermediateDirectories: true)
try! md.write(to: dir4.appendingPathComponent("old.md.origineel"), atomically: true, encoding: .utf8)
try! SpeakerRenamer.apply(["SPEAKER_00": "Jan"], to: md, format: .md)
    .write(to: dir4.appendingPathComponent("old.md"), atomically: true, encoding: .utf8)
try! #"{"names": {"SPEAKER_00": "Jan"}}"#.write(to: dir4.appendingPathComponent("old.sprekers.json"), atomically: true, encoding: .utf8)
let p7 = try! TranscriptProject(opening: dir4.appendingPathComponent("old.md"))
check(p7.labels == ["SPEAKER_00", "SPEAKER_01"] && p7.names == ["SPEAKER_00": "Jan"], "legacy: labels from .origineel, names from .sprekers.json")
p7.names["SPEAKER_01"] = "Piet"
try! p7.save()
let fm = FileManager.default
check(!fm.fileExists(atPath: dir4.appendingPathComponent("old.md.original").path), "legacy: no second backup next to .origineel")
check(fm.fileExists(atPath: dir4.appendingPathComponent("old.speakers.json").path)
      && !fm.fileExists(atPath: dir4.appendingPathComponent("old.sprekers.json").path), "legacy: sidecar renamed to .speakers.json")
check(try! String(contentsOf: dir4.appendingPathComponent("old.md"), encoding: .utf8).contains("**Piet:** Hi Jan."), "legacy: names applied")

print("Following playback")
let turns = [Segment(id: 0, label: "A", text: "", start: 1, end: 4), Segment(id: 1, label: "B", text: "", start: 6, end: 9),
             Segment(id: 2, label: "A", text: "", start: 9, end: 12)]
check(turns.turn(at: 0.5) == nil && [Segment]().turn(at: 3) == nil, "no turn before the first one or in an empty list")
check(turns.turn(at: 1)?.id == 0 && turns.turn(at: 9)?.id == 2, "a turn begins exactly at its start time")
check(turns.turn(at: 5)?.id == 0, "a pause still belongs to the previous turn")
check(turns.turn(at: 99)?.id == 2, "after the end: the last turn")

try? FileManager.default.removeItem(at: dir)
print(failures == 0 ? "\nAll tests passed" : "\n\(failures) test(s) failed")
exit(failures == 0 ? 0 : 1)
