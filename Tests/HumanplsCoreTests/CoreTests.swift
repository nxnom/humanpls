import XCTest
import ImageIO
import CoreGraphics
@testable import HumanplsCore

enum NSBitmapImageRepCompat {
    static func png(_ image: CGImage) -> Data {
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
        return data as Data
    }
}

final class CoreTests: XCTestCase {
    var tmp: String!

    override func setUp() {
        tmp = NSTemporaryDirectory() + "humanpls-test-\(UUID().uuidString)"
        try? FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)
        for n in ["a.png", "b.wav", "c.mp4", "notes.md", "x.swift", "z.bin"] {
            FileManager.default.createFile(atPath: tmp + "/" + n, contents: Data([0]))
        }
    }
    override func tearDown() { try? FileManager.default.removeItem(atPath: tmp) }

    func builder() -> JobBuilder { JobBuilder(cwd: tmp) }

    // MARK: options

    func testKeys() {
        XCTAssertEqual(JobBuilder.keys(3), ["A", "B", "C"])
        XCTAssertEqual(JobBuilder.keys(28).suffix(2), ["AA", "AB"])
    }

    func testPositionalOptionsAndLabels() throws {
        var a = JobBuilder.PickArgs(); a.id = "narrator"; a.title = "Test"
        a.positional = ["a.png::Living room", "*b.wav::raspy", "text:Aung::short note", "notes.md", "x.swift"]
        let job = try builder().pick(a)
        let items = job.sections[0].items
        XCTAssertEqual(items.map { $0.kind }, [.image, .audio, .chip, .markdown, .code])
        XCTAssertEqual(items[0].label, "Living room")
        XCTAssertEqual(items[1].recommended, true)
        XCTAssertTrue(items[1].selected, "recommended options start picked")
        XCTAssertEqual(items[2].note, "short note")
        XCTAssertEqual(items[4].language, "swift")
        XCTAssertEqual(items[0].path, tmp + "/a.png")
    }

    func testLongTextBecomesText() throws {
        var a = JobBuilder.PickArgs(); a.id = "t"; a.title = "Test"
        a.positional = ["text:" + String(repeating: "x", count: 100), "text:line1\nline2"]
        let job = try builder().pick(a)
        XCTAssertEqual(job.sections[0].items.map { $0.kind }, [.text, .text])
    }

    func testSinglePickKeepsOnlyFirstSelected() throws {
        var a = JobBuilder.PickArgs(); a.id = "t"; a.title = "Test"
        a.positional = ["*a.png", "*b.wav"]
        let job = try builder().pick(a)
        XCTAssertEqual(job.sections[0].items.map { $0.selected }, [true, false])
        a.multi = true
        XCTAssertEqual(try builder().pick(a).sections[0].items.map { $0.selected }, [true, true])
    }

    func testNoPreselectAndDefault() throws {
        var a = JobBuilder.PickArgs(); a.id = "t"; a.title = "Test"
        a.positional = ["*a.png", "b.wav"]
        a.noPreselect = true
        XCTAssertEqual(try builder().pick(a).sections[0].items.map { $0.selected }, [false, false])
        a.noPreselect = false; a.defaults = ["B"]
        XCTAssertEqual(try builder().pick(a).sections[0].items.map { $0.selected }, [false, true])
    }

    func testSections() throws {
        var a = JobBuilder.PickArgs(); a.id = "ep02"; a.title = "Test"
        a.sections = [["Name", "text:Aung", "text:Maung"], ["Voice", "b.wav", "c.mp4"]]
        let job = try builder().pick(a)
        XCTAssertEqual(job.sections.map { $0.id }, ["name", "voice"])
        XCTAssertEqual(job.sections[1].items.map { $0.kind }, [.audio, .video])
    }

    func testRemoteAssetKinds() {
        XCTAssertEqual(Kinds.remoteKind(of: "https://example.com/rocket.jpg"), .image)
        XCTAssertEqual(Kinds.remoteKind(of: "https://example.com/clip.mp4?download=1"), .video)
        XCTAssertEqual(Kinds.remoteKind(of: "https://example.com/sound.mp3"), .audio)
        XCTAssertNil(Kinds.remoteKind(of: "https://example.com/page"))
        XCTAssertNil(Kinds.remoteKind(of: "/tmp/rocket.jpg"))
    }

    func testShowAcceptsRemoteURLs() throws {
        let job = try builder().show(id: "remote", title: "Look", paths: ["https://example.com/rocket.jpg", "a.png"])
        XCTAssertEqual(job.sections[0].items.map { $0.kind }, [.url, .image])
        XCTAssertEqual(job.sections[0].items[0].url, "https://example.com/rocket.jpg")
    }

    func testErrors() {
        var a = JobBuilder.PickArgs()
        XCTAssertThrowsError(try builder().pick(a), "id is required")
        a.id = "t"
        XCTAssertThrowsError(try builder().pick(a), "title is required")
        a.title = "Test"
        XCTAssertThrowsError(try builder().pick(a), "no options")
        a.positional = ["missing.png"]
        XCTAssertThrowsError(try builder().pick(a), "missing file")
        a.positional = ["a.png"]; a.recommend = ["Q"]
        XCTAssertThrowsError(try builder().pick(a), "recommend a key that does not exist")
        a.recommend = []; a.id = "bad id!"
        XCTAssertThrowsError(try builder().pick(a), "bad id")
    }

    func testItemsJSONSections() throws {
        let json = """
        {"sections": [
          {"id": "name", "title": "Name", "question": "What name?", "items": [{"text": "Aung"}, {"text": "Maung", "recommended": true}]},
          {"id": "plates", "title": "Plates", "multi": true, "items": [{"file": "a.png", "label": "Wide"}, {"markdown": "# Hi"}, {"code": "let x = 1", "language": "swift"}]}
        ]}
        """
        try json.write(toFile: tmp + "/q.json", atomically: true, encoding: .utf8)
        var a = JobBuilder.PickArgs(); a.id = "ep"; a.title = "Test"; a.itemsFile = "q.json"
        let job = try builder().pick(a)
        XCTAssertEqual(job.sections.count, 2)
        XCTAssertEqual(job.sections[0].question, "What name?")
        XCTAssertTrue(job.sections[0].items[1].selected)
        XCTAssertTrue(job.sections[1].multi)
        XCTAssertEqual(job.sections[1].items.map { $0.kind }, [.image, .markdown, .code])
        XCTAssertEqual(job.sections[1].items[2].language, "swift")
    }

    func testItemsJSONList() throws {
        try #"[{"text":"A1"},{"file":"b.wav"}]"#.write(toFile: tmp + "/l.json", atomically: true, encoding: .utf8)
        var a = JobBuilder.PickArgs(); a.id = "t"; a.title = "Test"; a.itemsFile = "l.json"
        XCTAssertEqual(try builder().pick(a).sections[0].items.count, 2)
        try "nope".write(toFile: tmp + "/bad.json", atomically: true, encoding: .utf8)
        a.itemsFile = "bad.json"
        XCTAssertThrowsError(try builder().pick(a))
    }

    func testPickNeedsATitle() throws {
        var a = JobBuilder.PickArgs(); a.id = "t"; a.positional = ["text:Yes", "text:No"]
        XCTAssertThrowsError(try builder().pick(a))
        a.title = " "
        XCTAssertThrowsError(try builder().pick(a))
        a.title = " Narrator voice "
        XCTAssertEqual(try builder().pick(a).menuLabel, "Narrator voice")
    }

    func testShowNeedsATitle() throws {
        XCTAssertThrowsError(try builder().show(id: nil, title: nil, paths: ["a.png"]))
        XCTAssertThrowsError(try builder().show(id: nil, title: "  ", paths: ["a.png"]))
        let job = try builder().show(id: nil, title: " Login page ", paths: ["a.png"])
        XCTAssertEqual(job.title, "Login page")
        XCTAssertEqual(job.menuLabel, "Login page")
    }

    func testMenuLabelOfOldJobsWithoutATitle() throws {
        var job = try builder().show(id: "show-1796029801", title: "x", paths: ["a.png", "c.mp4"])
        job.title = nil
        XCTAssertEqual(job.menuLabel, "a.png +1", "an old show is named after its files, not its id")
        job.sections[0].items.removeLast()
        XCTAssertEqual(job.menuLabel, "a.png")
        job.title = String(repeating: "a", count: 100)
        XCTAssertEqual(job.menuLabel.count, 60)
    }

    func testShowExpandsFolders() throws {
        let job = try builder().show(id: nil, title: "Look", paths: ["."])
        let names = job.sections[0].items.compactMap { $0.fileName }
        XCTAssertEqual(names.sorted(), ["a.png", "b.wav", "c.mp4", "notes.md", "x.swift", "z.bin"], "every file is shown")
        XCTAssertEqual(job.mode, .show)
        XCTAssertThrowsError(try builder().show(id: nil, title: "Look", paths: ["nope"]))
    }

    func testUnknownFilesGetAKind() throws {
        try "KEY=1\nOTHER=2\n".write(toFile: tmp + "/.env.sample", atomically: true, encoding: .utf8)
        try Data([0x50, 0x4B, 0x03, 0x04, 0x00, 0x00, 0xFF]).write(to: URL(fileURLWithPath: tmp + "/archive.zip"))
        XCTAssertEqual(Kinds.detect(path: tmp + "/.env.sample").0, .text, "unknown extension but UTF-8 text")
        XCTAssertEqual(Kinds.detect(path: tmp + "/archive.zip").0, .file, "binary becomes a generic file")
        XCTAssertEqual(Kinds.detect(path: tmp + "/z.bin").0, .file)
        var a = JobBuilder.PickArgs(); a.id = "t"; a.title = "Test"; a.positional = ["archive.zip::Backup"]
        let item = try builder().pick(a).sections[0].items[0]
        XCTAssertEqual(item.kind, .file)
        XCTAssertEqual(item.label, "Backup")
    }

    // MARK: image metadata

    func chunk(_ type: String, _ body: Data) -> Data {
        var d = Data()
        let n = UInt32(body.count)
        d += [UInt8(n >> 24), UInt8((n >> 16) & 255), UInt8((n >> 8) & 255), UInt8(n & 255)]
        d += Data(type.utf8) + body + Data([0, 0, 0, 0])      // crc is not checked by the reader
        return d
    }

    func testPNGTextChunks() throws {
        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        png += chunk("IHDR", Data(count: 13))
        png += chunk("tEXt", Data("parameters".utf8) + [0] + Data("a calm house, seed 42".utf8))
        let packed = try (Data("zipped prompt text".utf8) as NSData).compressed(using: .zlib) as Data
        png += chunk("zTXt", Data("workflow".utf8) + [0, 0] + Data([0x78, 0x9C]) + packed)
        png += chunk("iTXt", Data("Title".utf8) + [0, 0, 0] + Data("en".utf8) + [0] + Data("Titre".utf8) + [0] + Data("Maison calme".utf8))
        png += chunk("IDAT", Data(count: 20))
        png += chunk("tEXt", Data("afterdata".utf8) + [0] + Data("ignored? no, read before IEND".utf8))
        png += chunk("IEND", Data())
        let path = tmp + "/meta.png"
        try png.write(to: URL(fileURLWithPath: path))
        let chunks = ImageMeta.pngTextChunks(path: path)
        XCTAssertEqual(chunks.map { $0.0 }, ["parameters", "workflow", "Title", "afterdata"])
        XCTAssertEqual(chunks[0].1, "a calm house, seed 42")
        XCTAssertEqual(chunks[1].1, "zipped prompt text")
        XCTAssertEqual(chunks[2].1, "Maison calme")
        XCTAssertTrue(ImageMeta.pngTextChunks(path: tmp + "/a.png").isEmpty, "not a PNG: no chunks, no crash")
        XCTAssertTrue(ImageMeta.pngTextChunks(path: tmp + "/missing.png").isEmpty)
        XCTAssertTrue(ImageMeta.read(path: path).contains { $0.section == "Text in file" && $0.key == "parameters" })
    }

    // MARK: marks and annotations

    func showJob() throws -> Job { try builder().show(id: "look", title: "Look", paths: ["c.mp4", "a.png"]) }

    func testMarkTimeText() {
        XCTAssertEqual(Mark.format(0), "0:00.0")
        XCTAssertEqual(Mark.format(2.44), "0:02.4")
        XCTAssertEqual(Mark.format(65.96), "1:06.0")
        XCTAssertEqual(Mark.format(-3), "0:00.0")
    }

    func testMarksStaySortedAndEditable() {
        var st = ShowState()
        let late = st.addMark("A", time: 9)
        _ = st.addMark("A", time: 2)
        XCTAssertEqual(st.marks["A"]?.map { $0.time }, [2, 9])
        st.setNote("A", id: late.id, note: "cut here")
        XCTAssertEqual(st.marks["A"]?.last?.note, "cut here")
        st.removeMark("A", id: late.id)
        XCTAssertEqual(st.marks["A"]?.count, 1)
    }

    func testPin3DAnswer() throws {
        var st = ShowState()
        let job2 = Job(id: "look", mode: .show, title: "t", sections: [Question(id: "q", items: [
            Item(key: "A", kind: .model, path: "/tmp/hero.glb")])])
        st.pins["A"] = [Pin3D(id: "1", action: "Walk", frame: 10, bone: "mixamorig:LeftArm", point: [0.12, 1.05, 0.02], rest: [0.15, 1.3, 0.02], note: " torn here "),
                        Pin3D(id: "2", action: "Idle", frame: 30, note: "head tilts"),
                        Pin3D(id: "3", bone: "Hips"),
                        Pin3D(id: "4", action: "Idle", frame: 2, bone: "Head", point: [0, 1.26, 0.24], rest: [0, 1.33, 0.23], size: [0.08, 0.03, 0.012], note: "mouth")]
        XCTAssertEqual(ShowAnswer.make(job: job2, state: st),
                       "[look]\nhero.glb: Walk f10 at mixamorig:LeftArm (0.120, 1.050, 0.020) rest (0.150, 1.300, 0.020) \"torn here\"; Idle f30 \"head tilts\"; rest pose at Hips; Idle f2 area at Head (0.000, 1.260, 0.240) rest (0.000, 1.330, 0.230) size (0.080, 0.030, 0.012) \"mouth\"")
    }

    func testLandmarkNames() {
        XCTAssertEqual(Landmarks.name(for: " Left eye "), "left_eye")
        XCTAssertEqual(Landmarks.name(for: "mouth"), "mouth")
        XCTAssertEqual(Landmarks.name(for: "#Belt buckle"), "belt_buckle")
        XCTAssertEqual(Landmarks.name(for: "Belt buckle!"), "belt_buckle")
        XCTAssertNil(Landmarks.name(for: "#"))
        XCTAssertNil(Landmarks.name(for: "  "))
        XCTAssertEqual(Landmarks.name(for: "eye"), "eye")                    // nothing is guessed
        XCTAssertEqual(Landmarks.name(for: "Right Hand"), "right_hand")
    }

    func testLandmarksSaveMergeAndModelCheck() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lm-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let model = dir + "/hero.glb", file = dir + "/hero.landmarks.json"
        try Data("model v1".utf8).write(to: URL(fileURLWithPath: model))
        let mouth = Pin3D(id: "1", action: "Idle", frame: 3, bone: "Head", point: [0, 1, 0.2], rest: [0, 1.1, 0.2], size: [0.1, 0.03, 0.01],
                          verts: ["Body": [7, 5]], note: "mouth")
        let eye = Pin3D(id: "2", action: "Idle", frame: 3, bone: "Head", point: [0.1, 1.2, 0.2], rest: [0.1, 1.3, 0.2], size: [0.04, 0.04, 0.02], note: "left eye")
        let other = Pin3D(id: "3", action: "Idle", frame: 3, bone: "Head", point: [0, 1, 0], rest: [0, 1, 0], size: [0.1, 0.1, 0.1], note: "torn here")
        let point = Pin3D(id: "4", action: "Idle", frame: 3, bone: "Head", point: [0, 1, 0], rest: [0, 1, 0], note: "nose")
        XCTAssertEqual(try Landmarks.save(to: file, model: model, pins: [mouth, point]), ["mouth", "nose"])     // a named point is a landmark too
        XCTAssertEqual(try Landmarks.save(to: file, model: model, pins: [eye]), ["left_eye"])     // merged
        var j = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: file))) as! [String: Any]
        var lm = j["landmarks"] as! [String: Any]
        XCTAssertEqual(Set(lm.keys), ["mouth", "nose", "left_eye"])
        XCTAssertEqual((lm["nose"] as? [String: Any])?["kind"] as? String, "point")
        XCTAssertNil((lm["nose"] as? [String: Any])?["rest_size"])
        let m = lm["mouth"] as! [String: Any]
        XCTAssertEqual(m["bone"] as? String, "Head"); XCTAssertEqual(m["noted_at"] as? String, "Idle f3")
        XCTAssertEqual((m["vertices"] as? [String: [Int]])?["Body"], [5, 7])
        XCTAssertEqual(try Landmarks.save(to: file, model: model, pins: [other], removing: ["mouth", "nose"]), ["torn_here"])   // any name; mouth removed
        lm = (try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: file))) as! [String: Any])["landmarks"] as! [String: Any]
        XCTAssertEqual(Set(lm.keys), ["left_eye", "torn_here"])
        XCTAssertEqual(j["model_sha256"] as? String, Landmarks.sha256(model))
        // the model changed: old landmarks (vertex numbers) are not kept
        try Data("model v2".utf8).write(to: URL(fileURLWithPath: model))
        XCTAssertEqual(try Landmarks.save(to: file, model: model, pins: [eye]), ["left_eye"])
        j = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: file))) as! [String: Any]
        lm = j["landmarks"] as! [String: Any]
        XCTAssertEqual(Set(lm.keys), ["left_eye"])
        // the answer mentions it
        var st = ShowState(); st.landmarksSaved = "saved left_eye to /x.json"
        let job = Job(id: "look", mode: .show, sections: [Question(id: "q", items: [])])
        XCTAssertEqual(ShowAnswer.make(job: job, state: st), "[look]\nlandmarks: saved left_eye to /x.json")
    }

    func testLandmarkDuplicatesAndRenameById() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lm3-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let model = dir + "/hand.glb", file = dir + "/hand.landmarks.json"
        try Data("hand".utf8).write(to: URL(fileURLWithPath: model))
        let base = Pin3D(id: "1", uid: "U1", bone: "RightHand", point: [0, 1, 0], rest: [0, 1, 0], note: "p")
        let tip = Pin3D(id: "2", uid: "U2", bone: "RightHand", point: [0, 0.9, 0], rest: [0, 0.9, 0], note: "p")
        let third = Pin3D(id: "3", uid: "U3", bone: "RightHand", point: [0, 0.8, 0], rest: [0, 0.8, 0], note: "P!")
        XCTAssertEqual(Landmarks.named([base, tip, third]).map(\.0), ["p", "p_2", "p_3"])      // nothing overwritten
        XCTAssertEqual(try Landmarks.save(to: file, model: model, pins: [base, tip]), ["p", "p_2"])
        var lm = (try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: file))) as! [String: Any])["landmarks"] as! [String: Any]
        XCTAssertEqual(Set(lm.keys), ["p", "p_2"]); XCTAssertEqual((lm["p_2"] as? [String: Any])?["id"] as? String, "U2")
        var renamed = tip; renamed.note = "thumb tip"                          // the same note (same uid) under a new name
        XCTAssertEqual(try Landmarks.save(to: file, model: model, pins: [base, renamed]), ["p", "thumb_tip"])
        lm = (try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: file))) as! [String: Any])["landmarks"] as! [String: Any]
        XCTAssertEqual(Set(lm.keys), ["p", "thumb_tip"])                       // p_2 went away by its id
        XCTAssertEqual(Landmarks.names([Pin3D(id: "9", action: "Walk", frame: 3, note: "frame only")]), [])   // no spot: not a landmark
    }

    func testNoteOnAProp() {
        var p = Pin3D(id: "1", action: "Walk", frame: 9, point: [0.1, 0.4, 0.1], rest: [0.1, 0.4, 0.1], note: "strap joins here")
        p.object = "bag_body"
        XCTAssertEqual(p.text, "Walk f9 on bag_body (0.100, 0.400, 0.100) rest (0.100, 0.400, 0.100) \"strap joins here\"")
    }

    func testSkeletonAndPropEditsInTheAnswer() {
        var st = ShowState()
        st.edits = ["A": ModelEdits(joints: [JointEdit(name: "RightHand", parent: "RightForeArm", from: [-0.32, 0.74, -0.017], to: [-0.39, 0.74, -0.017]),
                                             JointEdit(name: "index_tip", parent: "RightIndex2", added: true, to: [-0.353, 0.659, -0.006])],
                                    props: [PropEdit(object: "bag_body", move: [0, 0, 0.5], moveMeters: [0, 0, 0.018], rotate: [0, 0, 15])])]
        let job = Job(id: "look", mode: .show, title: "t", sections: [Question(id: "q", items: [Item(key: "A", kind: .model, path: "/tmp/lady.glb")])])
        XCTAssertEqual(ShowAnswer.make(job: job, state: st),
                       "[look]\nlady.glb: joint RightHand moved (-7.0, 0.0, 0.0) cm to (-0.390, 0.740, -0.017); added joint index_tip under RightIndex2 at (-0.353, 0.659, -0.006); bag_body: move (0.000, 0.000, 0.018) m, rotate (0.0, 0.0, 15.0)° in its own axes")
    }

    func testPoseEditText() {
        let f = PoseEdit(action: "Wave", bone: "mixamorigRightArm", frame: 8, scope: "frame", falloff: 6, axis: [-0.65, -0.45, -0.61], angle: 55.34, q: [0, 0, 0.46, 0.89])
        XCTAssertEqual(f.text, "Wave f8±6: mixamorigRightArm turned 55.3° around (-0.65, -0.45, -0.61)")
        let c = PoseEdit(action: "Wave", bone: "mixamorigRightArm", frame: 8, scope: "clip", falloff: 6, axis: [1, 0, 0], angle: 20, q: [0.17, 0, 0, 0.98])
        XCTAssertEqual(c.text, "Wave all frames (measured f8): mixamorigRightArm turned 20.0° around (1.00, 0.00, 0.00)")
        let m = PoseEdit(action: "Wave", bone: "mixamorigRightArm", frame: 9, scope: "frame", falloff: 6, axis: [0, 0, 0], angle: 0, q: [0, 0, 0, 1], mode: "move", target: [-0.27, 0.42, 0.08])
        XCTAssertEqual(m.text, "Wave f9±6: joint mixamorigRightArm moved to (-0.270, 0.420, 0.080) (other joints stay, bones stretch)")
    }

    func testPoseFileMergeSaveSummary() throws {
        func turn(_ bone: String, _ f: Int, _ deg: Double) -> PoseEdit {
            PoseEdit(action: "Walk", bone: bone, frame: f, scope: "frame", falloff: 6, axis: [0, 1, 0], angle: deg, q: PoseFile.axisAngle([0, 1, 0], deg))
        }
        var a = turn("mixamorigLeftHand", 6, 10); a.before = ["mixamorigLeftHand": [0, 0, 0]]
        var b = turn("mixamorigLeftHand", 6, 20); b.after = ["mixamorigLeftHand": [1, 0, 0]]
        let c = turn("mixamorigLeftArm", 6, 5), d = turn("mixamorigLeftHand", 6, 7), e = turn("mixamorigLeftHand", 12, 3)
        let m = PoseFile.merge([a, b, c, d, e])
        XCTAssertEqual(m.count, 4)                                  // a+b merged; d not merged into a+b (c came between)
        XCTAssertEqual(m[0].1, 2); XCTAssertEqual(m[0].0.angle, 30, accuracy: 1e-6)
        XCTAssertEqual(m[0].0.before?["mixamorigLeftHand"], [0, 0, 0]); XCTAssertEqual(m[0].0.after?["mixamorigLeftHand"], [1, 0, 0])
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pose-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let model = dir + "/lady.blend"; try Data("x".utf8).write(to: URL(fileURLWithPath: model))
        let r = try PoseFile.save(model: model, edits: [a, b, c, d, e])
        XCTAssertEqual(r.raw, 5); XCTAssertEqual(r.merged, 4); XCTAssertEqual(r.file, model + ".pose.json")
        let j = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: r.file))) as! [String: Any]
        XCTAssertEqual(((j["actions"] as! [String: Any])["Walk"] as! [Any]).count, 4)
        XCTAssertEqual(PoseFile.summary([a, b, c, d, e]), ["  Walk: LeftHand ×4 (f6–f12, up to 20°), LeftArm ×1 (f6, up to 5°)"])
        if let sample = ProcessInfo.processInfo.environment["HP_POSE_SAMPLE"] {      // a real history file: write its merged pose file
            let h = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: sample))) as! [String: Any]
            let raw = (((h["show"] as! [String: Any])["edits"] as! [String: Any])["A"] as! [String: Any])["poses"]!
            let ps = try JSONDecoder().decode([PoseEdit].self, from: JSONSerialization.data(withJSONObject: raw))
            let out = try PoseFile.save(model: ProcessInfo.processInfo.environment["HP_POSE_MODEL"]!, edits: ps)
            print("SAMPLE raw \(out.raw) merged \(out.merged) -> \(out.file)"); PoseFile.summary(ps).forEach { print("SAMPLE", $0) }
        }
    }

    func testRangeNoteText() {
        XCTAssertEqual(Pin3D(id: "1", action: "Walk", frame: 10, frameEnd: 25, note: "bag goes into the leg").text, "Walk f10–f25 \"bag goes into the leg\"")
        XCTAssertEqual(Pin3D(id: "2", action: "Walk", frame: 4, note: "x").text, "Walk f4 \"x\"")
    }

    func testShowLandmarksNeedsOneModel() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lm2-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for f in ["a.glb", "b.glb", "c.png"] { try Data("x".utf8).write(to: URL(fileURLWithPath: dir + "/" + f)) }
        XCTAssertThrowsError(try JobBuilder().show(id: nil, title: "t", paths: [dir + "/a.glb", dir + "/b.glb"], landmarks: dir + "/l.json"))
        XCTAssertThrowsError(try JobBuilder().show(id: nil, title: "t", paths: [dir + "/a.glb"], landmarks: dir + "/l.txt"))
        let job = try JobBuilder().show(id: nil, title: "t", paths: [dir + "/a.glb", dir + "/c.png"], landmarks: dir + "/l.json")
        XCTAssertEqual(job.landmarks, dir + "/l.json")
    }

    func testShowAnswer() throws {
        let job = try showJob()
        var st = ShowState()
        XCTAssertEqual(ShowAnswer.make(job: job, state: st), "[look]")
        let m = st.addMark("A", time: 2.4); st.setNote("A", id: m.id, note: "hand glitch")
        _ = st.addMark("A", time: 3.14)
        st.annotated["B"] = "/x/a-annotated.png"
        st.message = "  fix these  "
        XCTAssertEqual(ShowAnswer.make(job: job, state: st),
                       "[look]\nc.mp4: @0:02.4 \"hand glitch\"; @0:03.1\na.png: annotated /x/a-annotated.png\nfix these")
    }

    func testAnnotationUndoRedo() {
        var set = AnnotationSet()
        set.add(Drawing(kind: .rect, points: [Pt(0, 0), Pt(50, 40)]))
        set.add(Drawing(kind: .arrow, points: [Pt(5, 5), Pt(90, 60)]))
        XCTAssertEqual(set.shapes.count, 2)
        set.undo()
        XCTAssertEqual(set.shapes.map { $0.kind }, [.rect])
        XCTAssertTrue(set.canRedo)
        set.redo()
        XCTAssertEqual(set.shapes.count, 2)
        set.undo()
        set.add(Drawing(kind: .pen, points: [Pt(0, 0), Pt(3, 3), Pt(8, 2)]))
        XCTAssertFalse(set.canRedo, "a new shape clears redo")
        set.clear()
        XCTAssertTrue(set.isEmpty)
    }

    func testAnnotationIgnoresStrayClicks() {
        var set = AnnotationSet()
        set.add(Drawing(kind: .rect, points: [Pt(10, 10), Pt(11, 11)]))
        set.add(Drawing(kind: .pen, points: [Pt(1, 1)]))
        set.add(Drawing(kind: .text, points: [Pt(1, 1)], text: "   "))
        set.add(Drawing(kind: .text, points: [Pt(1, 1)], text: "too dark"))
        XCTAssertEqual(set.shapes.count, 1)
        XCTAssertEqual(set.shapes[0].text, "too dark")
    }

    func testAnnotationRoundTripsAsJSON() throws {
        var set = AnnotationSet()
        set.add(Drawing(kind: .arrow, points: [Pt(1, 2), Pt(30, 40)], color: "#0A84FF"))
        let data = try Coding.encoder().encode(set)
        let back = try Coding.decoder().decode(AnnotationSet.self, from: data)
        XCTAssertEqual(back.shapes.first?.points.last, Pt(30, 40))
        XCTAssertEqual(back.shapes.first?.color, "#0A84FF")
    }

    func testModelKinds() throws {
        for n in ["m.glb", "m.gltf", "m.fbx", "m.blend"] { FileManager.default.createFile(atPath: tmp + "/" + n, contents: Data([0])) }
        let job = try builder().show(id: "m", title: "Rig", paths: ["m.glb", "m.gltf", "m.fbx", "m.blend"])
        XCTAssertEqual(job.sections[0].items.map { $0.kind }, [.model, .model, .model, .model])
        XCTAssertEqual(Kinds.needsBlender, ["fbx", "blend"], "glTF is shown as it is, the others go through Blender")
    }

    func testModelCompareGroupPutsImagesFirst() throws {
        for n in ["m1.glb", "m2.fbx"] { FileManager.default.createFile(atPath: tmp + "/" + n, contents: Data([0])) }
        let job = try builder().show(id: "m", title: "Rig", paths: ["m1.glb", "c.mp4", "notes.md", "a.png", "m2.fbx"], compare: true)
        XCTAssertEqual(job.compare, true)
        let group = JobBuilder.compareGroup(job.sections[0].items)
        XCTAssertEqual(group.map { $0.fileName }, ["a.png", "m1.glb", "c.mp4", "m2.fbx"], "the input image first, no markdown")
        XCTAssertTrue(JobBuilder.compareGroup(try builder().show(id: "x", title: "x", paths: ["a.png", "c.mp4"]).sections[0].items).isEmpty,
                      "no model, no 3D grid")
        // one model alone cannot be compared; a model with its input image can
        XCTAssertThrowsError(try builder().show(id: "m", title: "Rig", paths: ["m1.glb", "notes.md"], compare: true))
        XCTAssertNoThrow(try builder().show(id: "m", title: "Rig", paths: ["a.png", "m1.glb"], compare: true))
    }

    func testShowCompareNeedsTwoImages() throws {
        try Data([0]).write(to: URL(fileURLWithPath: tmp + "/b.png"))
        let ok = try builder().show(id: "c", title: "Look", paths: ["a.png", "b.png"], compare: true)
        XCTAssertEqual(ok.compare, true)
        XCTAssertThrowsError(try builder().show(id: "c", title: "Look", paths: ["a.png", "b.wav"], compare: true))
        XCTAssertNil(try builder().show(id: "c", title: "Look", paths: ["a.png"]).compare)
    }

    // MARK: image sheets (slice)

    /// A synthetic sheet: `cols` x `rows` colored squares on a plain background, with a small cell number in each corner.
    func makeSheet(cols: Int, rows: Int, cell: Int = 200, gap: Bool = true, name: String = "sheet.png") throws -> String {
        let w = cols * cell, h = rows * cell
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        for r in 0..<rows { for c in 0..<cols {
            let inset = gap ? 40 : 0
            ctx.setFillColor(CGColor(red: Double(c) / Double(cols), green: 0.2, blue: Double(r) / Double(max(1, rows)), alpha: 1))
            ctx.fill(CGRect(x: c * cell + inset, y: r * cell + inset, width: cell - 2 * inset, height: cell - 2 * inset))
            if gap {   // a tiny "number" in the corner of the cell
                ctx.setFillColor(CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1))
                ctx.fill(CGRect(x: c * cell + 8, y: r * cell + cell - 22, width: 8, height: 12))
            }
        } }
        let rep = NSBitmapImageRepCompat.png(ctx.makeImage()!)
        let path = tmp + "/" + name
        try rep.write(to: URL(fileURLWithPath: path))
        return path
    }

    func testSliceParse() {
        XCTAssertEqual(GridSlicer.parse("4x3")?.cols, 4)
        XCTAssertEqual(GridSlicer.parse("4X3")?.rows, 3)
        XCTAssertNil(GridSlicer.parse("1x1")); XCTAssertNil(GridSlicer.parse("0x3")); XCTAssertNil(GridSlicer.parse("auto")); XCTAssertNil(GridSlicer.parse("20x20"))
    }

    func testEvenCellsCoverTheImage() {
        let cells = GridSlicer.even(rows: 3, cols: 4)
        XCTAssertEqual(cells.count, 12)
        XCTAssertEqual(cells[0], CropRect(x: 0, y: 0, w: 0.25, h: 1.0 / 3))
        XCTAssertEqual(cells[5].x, 0.25, accuracy: 1e-9)        // row 2, col 2
        XCTAssertEqual(cells[5].y, 1.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(cells.reduce(0) { $0 + $1.w * $1.h }, 1, accuracy: 1e-9)
        let px = CropRect(x: 0.5, y: 0.5, w: 0.25, h: 0.25).pixels(width: 400, height: 200)
        XCTAssertEqual(px, CGRect(x: 200, y: 100, width: 100, height: 50))
    }

    func testDetectFindsTheGridAndIgnoresCellNumbers() throws {
        let path = try makeSheet(cols: 4, rows: 3)
        let found = try XCTUnwrap(GridSlicer.detect(path: path))
        XCTAssertEqual(found.cols, 4); XCTAssertEqual(found.rows, 3); XCTAssertEqual(found.cells.count, 12)
        // each cell is about a quarter wide and a third high
        for c in found.cells { XCTAssertEqual(c.w, 0.25, accuracy: 0.04); XCTAssertEqual(c.h, 1.0 / 3, accuracy: 0.04) }
        XCTAssertEqual(found.cells[0].x, 0, accuracy: 1e-9)
        XCTAssertEqual(found.cells.last.map { $0.x + $0.w }, 1)
    }

    func testDetectOtherShapes() throws {
        let a = try XCTUnwrap(GridSlicer.detect(path: try makeSheet(cols: 2, rows: 2, name: "two.png")))
        XCTAssertEqual([a.cols, a.rows], [2, 2])
        let b = try XCTUnwrap(GridSlicer.detect(path: try makeSheet(cols: 5, rows: 1, name: "row.png")))
        XCTAssertEqual([b.cols, b.rows], [5, 1])
    }

    func testDetectGivesUpWithoutGutters() throws {
        XCTAssertNil(GridSlicer.detect(path: try makeSheet(cols: 4, rows: 3, gap: false, name: "solid.png")), "cells touch: no grid")
        XCTAssertNil(GridSlicer.detect(path: tmp + "/missing.png"))
    }

    /// A white image with one colored square on it.
    func squareOnWhite(w: Int, h: Int, x: Int, y: Int, side: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(red: 0.9, green: 0.2, blue: 0.1, alpha: 1)); ctx.fill(CGRect(x: x, y: h - y - side, width: side, height: side))   // y from the top
        return ctx.makeImage()!
    }

    func testTrimFindsTheContent() throws {
        let img = squareOnWhite(w: 400, h: 600, x: 150, y: 300, side: 100)
        let r = try XCTUnwrap(GridSlicer.contentRect(of: img, margin: 0.1))
        // the square plus a 10 percent margin (10 px), within a few pixels of rounding
        XCTAssertEqual(r.minX, 140, accuracy: 6); XCTAssertEqual(r.minY, 290, accuracy: 6)
        XCTAssertEqual(r.width, 120, accuracy: 10); XCTAssertEqual(r.height, 120, accuracy: 10)
        XCTAssertNil(GridSlicer.contentRect(of: squareOnWhite(w: 100, h: 100, x: 0, y: 0, side: 0)), "only background: nothing to keep")
        let edge = try XCTUnwrap(GridSlicer.contentRect(of: squareOnWhite(w: 200, h: 200, x: 0, y: 0, side: 60)))
        XCTAssertGreaterThanOrEqual(edge.minX, 0); XCTAssertGreaterThanOrEqual(edge.minY, 0)
    }

    func testCellFromSheetIsTrimmedUnlessAskedNot() throws {
        let sheet = squareOnWhite(w: 800, h: 600, x: 500, y: 100, side: 80)       // content in the top right quarter
        let crop = CropRect(x: 0.5, y: 0, w: 0.5, h: 0.5)                          // 400 x 300 px
        let raw = try XCTUnwrap(GridSlicer.cell(from: sheet, crop: crop, trim: false))
        XCTAssertEqual([raw.width, raw.height], [400, 300])
        let tight = try XCTUnwrap(GridSlicer.cell(from: sheet, crop: crop))
        XCTAssertLessThan(tight.width, 130); XCTAssertLessThan(tight.height, 130)
        XCTAssertGreaterThan(tight.width, 80)
        // a cell with no background at all (solid color) is kept whole
        let solid = squareOnWhite(w: 100, h: 100, x: 0, y: 0, side: 100)
        XCTAssertEqual(GridSlicer.cell(from: solid, crop: CropRect(x: 0, y: 0, w: 1, h: 1))?.width, 100)
    }

    func testSliceBuildsCellOptions() throws {
        let path = try makeSheet(cols: 4, rows: 3)
        var a = JobBuilder.PickArgs(); a.id = "logo"; a.title = "Test"; a.slice = "auto"; a.positional = [path]; a.recommend = ["G"]
        let q = try builder().pick(a).sections[0]
        XCTAssertEqual(q.items.count, 12)
        XCTAssertEqual(q.items.map { $0.kind }, Array(repeating: .image, count: 12))
        XCTAssertEqual(q.items[6].key, "G")
        XCTAssertEqual([q.items[6].cellRow, q.items[6].cellCol], [2, 3])
        XCTAssertTrue(q.items[6].recommended && q.items[6].selected)
        XCTAssertEqual(q.slice, SliceSpec(path: path, rows: 3, cols: 4, auto: true))
        XCTAssertTrue(q.items.allSatisfy { $0.path == path && $0.crop != nil }, "cells point into the one sheet, no copies")

        a.slice = "2x2"; a.recommend = []
        let m = try builder().pick(a).sections[0]
        XCTAssertEqual(m.items.count, 4)
        XCTAssertEqual(m.slice?.auto, false)
    }

    func testSliceErrors() throws {
        let path = try makeSheet(cols: 4, rows: 3)
        var a = JobBuilder.PickArgs(); a.id = "l"; a.title = "Test"; a.slice = "auto"
        a.positional = [path, path]
        XCTAssertThrowsError(try builder().pick(a), "needs exactly one image")
        a.positional = ["notes.md"]
        XCTAssertThrowsError(try builder().pick(a), "not an image")
        a.positional = [try makeSheet(cols: 4, rows: 3, gap: false, name: "touch.png")]
        XCTAssertThrowsError(try builder().pick(a)) { XCTAssertTrue("\($0)".contains("--slice 4x3")) }
        a.slice = "banana"; a.positional = [path]
        XCTAssertThrowsError(try builder().pick(a))
    }

    func testSliceInJSONSection() throws {
        let path = try makeSheet(cols: 3, rows: 2)
        try #"{"sections": [{"id": "logo", "slice": "3x2", "recommend": "B", "items": [{"file": "sheet.png"}]}]}"#
            .write(toFile: tmp + "/s.json", atomically: true, encoding: .utf8)
        var a = JobBuilder.PickArgs(); a.id = "x"; a.title = "Test"; a.itemsFile = "s.json"
        let q = try builder().pick(a).sections[0]
        XCTAssertEqual(q.items.count, 6)
        XCTAssertEqual(q.items[1].recommended, true)
        XCTAssertEqual(q.slice?.path, path)
    }

    func testPathsWithSpacesAreQuoted() throws {
        XCTAssertEqual(AnswerText.quoted("/a/b.png"), "/a/b.png")
        XCTAssertEqual(AnswerText.quoted("/Users/me/Library/Application Support/x.png"), "\"/Users/me/Library/Application Support/x.png\"")
        let path = try makeSheet(cols: 2, rows: 1)
        var a = JobBuilder.PickArgs(); a.id = "l"; a.title = "Test"; a.slice = "2x1"; a.positional = [path]
        let job = try builder().pick(a)
        var p = Picks(job: job); p.chosen["l"] = ["B"]; p.crops["l"] = ["B": "/App Support/c.png"]
        XCTAssertTrue(AnswerText.make(job: job, picks: p).hasSuffix("| crops: B \"/App Support/c.png\""))
    }

    func testAnswerForCellsWithCrops() throws {
        let path = try makeSheet(cols: 4, rows: 3)
        var a = JobBuilder.PickArgs(); a.id = "logo"; a.title = "Test"; a.slice = "4x3"; a.positional = [path]
        let job = try builder().pick(a)
        var p = Picks(job: job)
        p.chosen["logo"] = ["G"]
        XCTAssertEqual(AnswerText.make(job: job, picks: p), "[logo] picked: G (sheet.png row 2 col 3)")
        p.crops["logo"] = ["G": "/c/sheet-r2c3.png"]
        XCTAssertEqual(AnswerText.make(job: job, picks: p), "[logo] picked: G (sheet.png row 2 col 3) | crops: G /c/sheet-r2c3.png")
    }

    // MARK: answer text

    func job2() throws -> Job {
        var a = JobBuilder.PickArgs(); a.id = "ep02"; a.title = "Test"
        a.sections = [["Name", "text:Aung", "text:Maung"], ["Voice", "b.wav::calm", "c.mp4"]]
        return try builder().pick(a)
    }

    func testAnswerSingleQuestion() throws {
        var a = JobBuilder.PickArgs(); a.id = "narrator-voice"; a.title = "Test"
        a.positional = ["b.wav::older, raspy", "a.png"]
        let job = try builder().pick(a)
        var p = Picks(job: job); p.chosen["narrator-voice"] = ["A"]; p.feedback = "a bit slower"
        XCTAssertEqual(AnswerText.make(job: job, picks: p), "[narrator-voice] picked: A \"older, raspy\" (b.wav)\nfeedback: a bit slower")
    }

    func testAnswerSeveralQuestions() throws {
        let job = try job2()
        var p = Picks(job: job)
        p.chosen["name"] = ["B"]
        p.retry = ["voice"]
        p.sectionNotes["voice"] = "all too young"
        XCTAssertEqual(AnswerText.make(job: job, picks: p),
                       "[ep02]\nName: B \"Maung\"\nVoice: none of these: try again | note: all too young")
    }

    func testAnswerWithAttachedFiles() throws {
        let job = try job2()
        var p = Picks(job: job)
        p.chosen["name"] = ["B"]
        p.retry = ["voice"]
        p.sectionNotes["voice"] = "like this one"
        p.sectionFiles["voice"] = ["/tmp/ref.wav"]
        p.sectionFiles["name"] = ["/tmp/my style.png"]
        p.feedback = "same mood"
        p.feedbackFiles = ["/tmp/a.png", "/tmp/b c.png"]
        XCTAssertEqual(AnswerText.make(job: job, picks: p),
                       "[ep02]\nName: B \"Maung\" | attached: \"/tmp/my style.png\"\n"
                       + "Voice: none of these: try again | note: like this one | attached: /tmp/ref.wav\n"
                       + "feedback: same mood\nattached: /tmp/a.png; \"/tmp/b c.png\"")
        p.feedback = ""
        XCTAssertTrue(AnswerText.make(job: job, picks: p).hasSuffix("\nfeedback: attached: /tmp/a.png; \"/tmp/b c.png\""))

        var s = ShowState(); s.message = "like this"; s.files = ["/tmp/ref.png"]
        let show = Job(id: "look", mode: .show, sections: [Question(id: "files", items: [])])
        XCTAssertEqual(ShowAnswer.make(job: show, state: s), "[look]\nlike this\nattached: /tmp/ref.png")
    }

    func testOldHistoryPicksStillOpen() throws {
        // a history file written before attachments existed has no sectionFiles / feedbackFiles
        let old = #"{"chosen":{"q":["A"]},"retry":[],"sectionNotes":{},"annotated":{},"crops":{},"feedback":"hi"}"#
        let p = try Coding.decoder().decode(Picks.self, from: Data(old.utf8))
        XCTAssertEqual(p.chosen["q"], ["A"]); XCTAssertEqual(p.feedback, "hi"); XCTAssertEqual(p.feedbackFiles, [])
    }

    func testWarnsAboutOptionsThatRepeatTheBuiltInNone() throws {
        var a = JobBuilder.PickArgs(); a.id = "n"; a.title = "Test"
        a.positional = ["text:Aung", "text:None of the above", "text:Try again", "text:Nonee", "text:No"]
        let w = JobBuilder.warnings(try builder().pick(a))
        XCTAssertEqual(w.count, 2)
        XCTAssertTrue(w[0].hasPrefix("option B \"None of the above\" repeats a built-in choice"))
        XCTAssertTrue(w[1].hasPrefix("option C \"Try again\""))
    }

    func testQuestionsAreRequiredUnlessOptional() throws {
        let job = try job2()
        var p = Picks()
        XCTAssertEqual(p.missing(in: job).map { $0.id }, job.sections.map { $0.id })      // nothing picked: all are missing
        p.chosen[job.sections[0].id] = ["A"]
        p.retry = [job.sections[1].id]                                                    // "none of these" is an answer
        XCTAssertEqual(p.missing(in: job).map { $0.id }, Array(job.sections.map { $0.id }.dropFirst(2)))
        var n = Picks(); n.sectionNotes[job.sections[0].id] = "a note is not an answer"
        XCTAssertFalse(n.answered(job.sections[0]))

        var a = JobBuilder.PickArgs(); a.id = "o"; a.title = "Test"; a.optional = true; a.positional = ["text:Yes", "text:No"]
        let opt = try builder().pick(a)
        XCTAssertEqual(opt.sections[0].optional, true)
        XCTAssertTrue(Picks().missing(in: opt).isEmpty)

        // a job from before this field existed (history, other clients) decodes, and its questions are required
        let old = #"{"id":"q","multi":false,"items":[]}"#
        XCTAssertTrue(try Coding.decoder().decode(Question.self, from: Data(old.utf8)).required)
    }

    func testAnswerNoPickAndMulti() throws {
        var a = JobBuilder.PickArgs(); a.id = "pl"; a.title = "Test"; a.multi = true
        a.positional = ["a.png::Wide", "b.wav", "c.mp4::Clip"]
        let job = try builder().pick(a)
        var p = Picks(job: job)
        XCTAssertEqual(AnswerText.make(job: job, picks: p), "[pl] no pick")
        p.chosen["pl"] = ["A", "C"]
        XCTAssertEqual(AnswerText.make(job: job, picks: p), "[pl] picked: A \"Wide\" (a.png); C \"Clip\" (c.mp4)")
    }

    func testAnswerWithAnnotatedImage() throws {
        var a = JobBuilder.PickArgs(); a.id = "pl"; a.title = "Test"
        a.positional = ["a.png::Wide", "c.mp4"]
        let job = try builder().pick(a)
        var p = Picks(job: job)
        p.chosen["pl"] = ["A"]
        p.annotated["pl"] = ["A": "/s/a-annotated.png"]
        XCTAssertEqual(AnswerText.make(job: job, picks: p), "[pl] picked: A \"Wide\" (a.png) | annotated: A \"Wide\" /s/a-annotated.png")
        p.chosen["pl"] = []
        XCTAssertEqual(AnswerText.make(job: job, picks: p), "[pl] no pick | annotated: A \"Wide\" /s/a-annotated.png", "annotation counts even without a pick")
    }

    // MARK: history

    func testHistory() throws {
        let h = HistoryStore(dir: tmp + "/hist")
        var j1 = try job2(); j1.createdAt = Date(timeIntervalSinceNow: -100)
        var j2 = try job2(); j2.id = "other"; j2.createdAt = Date()
        h.save(HistoryEntry(job: j1))
        h.save(HistoryEntry(job: j2, picks: Picks(job: j2), answer: "x", status: "sent"))
        XCTAssertEqual(h.all().map { $0.job.id }, ["other", "ep02"], "newest first")
        XCTAssertEqual(h.find(nil)?.job.id, "other")
        XCTAssertEqual(h.find("ep02")?.job.id, "ep02")
        XCTAssertNil(h.find("nope"))
        XCTAssertEqual(h.find("other")?.status, "sent")
        XCTAssertEqual(h.summaries().first?.count, 4)
        h.clear()
        XCTAssertTrue(h.all().isEmpty)
    }

    func testHistoryKeepsShowNotes() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hist-\(UUID().uuidString)").path
        let store = HistoryStore(dir: dir)
        var st = ShowState()
        st.pins["A"] = [Pin3D(id: "1", action: "Idle", frame: 3, bone: "Head", point: [0, 1, 0.2], rest: [0, 1.1, 0.2],
                              size: [0.1, 0.03, 0.01], verts: ["Body": [5, 7]], note: "mouth")]
        st.marks["B"] = [Mark(time: 2.4, note: "glitch")]
        let job = Job(id: "notes-1", mode: .show, title: "t", sections: [Question(id: "q", items: [])])
        store.save(HistoryEntry(job: job, status: "cancelled", show: st))
        let back = try XCTUnwrap(store.find("notes-1"))
        XCTAssertEqual(back.show?.pins["A"]?.first?.note, "mouth")
        XCTAssertEqual(back.show?.pins["A"]?.first?.verts?["Body"], [5, 7])
        XCTAssertEqual(back.show?.marks["B"]?.first?.note, "glitch")
    }

    func testHistoryPrunesOldEntries() throws {
        var h = HistoryStore(dir: tmp + "/hist2")
        h.maxEntries = 2
        for i in 0..<4 {
            var j = try job2(); j.id = "j\(i)"; j.createdAt = Date(timeIntervalSinceNow: Double(-i))
            h.save(HistoryEntry(job: j))
        }
        XCTAssertEqual(h.all().count, 2)
    }

    // MARK: socket protocol

    func testSocketRoundTrip() throws {
        let path = tmp + "/s.sock"
        let server = try UnixSocket.listen(path: path)
        let job = try job2()
        let done = expectation(description: "server got the request")
        DispatchQueue.global().async {
            guard let c = UnixSocket.accept(server) else { return }
            let line = LineReader(fd: c).readLine()
            let req = try? Coding.decoder().decode(Request.self, from: line ?? Data())
            XCTAssertEqual(req?.cmd, "pick")
            XCTAssertEqual(req?.job?.id, "ep02")
            XCTAssertEqual(req?.env?.tmuxPane, "%5")
            _ = send(c, Response(type: "accepted"))
            _ = send(c, Response(type: "answer", answer: "[ep02]\nName: A", status: "sent"))
            close(c)
            done.fulfill()
        }
        let fd = try XCTUnwrap(UnixSocket.connect(path: path))
        XCTAssertTrue(send(fd, Request(cmd: "pick", job: job, env: ClientEnv(tmuxPane: "%5"), wait: true)))
        let r = LineReader(fd: fd)
        let first = try Coding.decoder().decode(Response.self, from: try XCTUnwrap(r.readLine()))
        XCTAssertEqual(first.type, "accepted")
        let second = try Coding.decoder().decode(Response.self, from: try XCTUnwrap(r.readLine()))
        XCTAssertEqual(second.answer, "[ep02]\nName: A")
        XCTAssertNil(r.readLine(), "closed after the answer")
        wait(for: [done], timeout: 5)
        close(fd); close(server)
    }

    func testConnectFailsWhenNobodyListens() {
        XCTAssertNil(UnixSocket.connect(path: tmp + "/none.sock"))
    }
}
