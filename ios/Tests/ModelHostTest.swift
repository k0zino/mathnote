// Host-side sanity test for the Foundation-only model layer (no simulator required):
//
//   cd ios && mkdir -p /Volumes/data/toolchains/ios/tmp && \
//     cp Tests/ModelHostTest.swift /Volumes/data/toolchains/ios/tmp/main.swift && \
//     DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -swift-version 5 \
//     MathNote/Model/InkModels.swift MathNote/Model/InkColor.swift MathNote/Model/NotebookStore.swift \
//     MathNote/Model/NotebookController.swift /Volumes/data/toolchains/ios/tmp/main.swift \
//     -o /Volumes/data/toolchains/ios/bin/model_host_test && /Volumes/data/toolchains/ios/bin/model_host_test
import Foundation

var failures = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    if !condition() {
        failures += 1
        print("FAIL [\(line)]: \(message)")
    }
}
func section(_ name: String) { print("• \(name)") }

func makeStroke(tool: InkBrush, color: String, size: Double, seed: Double) -> InkStroke {
    InkStroke(tool: tool, color: color, size: size, points: [
        InkPoint(x: 10 + seed, y: 20 + seed, pressure: 0.25, timestamp: 0),
        InkPoint(x: 60 + seed, y: 80 + seed, pressure: 0.6, timestamp: 0.01),
        InkPoint(x: 120 + seed, y: 40 + seed, pressure: 0.95, timestamp: 0.02),
    ])
}

let base = URL(fileURLWithPath: CommandLine.arguments.count > 1
               ? CommandLine.arguments[1]
               : "/Volumes/data/toolchains/ios/tmp/model_host_test")
try? FileManager.default.removeItem(at: base)

// 1. First launch creates one blank notebook on disk, but stays on the library screen.
section("first launch")
let store = NotebookStore(baseURL: base)
let controller = NotebookController(store: store)
check(controller.currentNotebook == nil, "launches into library")
check(controller.summaries.count == 1, "one default notebook")
check(controller.summaries.first?.name == "未命名笔记", "default notebook name")
check(controller.summaries.first?.pageCount == 1, "default notebook has 1 page")
check(FileManager.default.fileExists(atPath: store.indexURL.path), "workspace.json written")
let defaultID = controller.summaries[0].id
check(FileManager.default.fileExists(atPath: store.notebooksURL.appendingPathComponent("\(defaultID).json").path),
      "notebook json written")

// 2. Creating a notebook names it uniquely and opens it.
section("create / rename / open")
let createdID = controller.createNotebook()
check(controller.currentNotebook?.id == createdID, "new notebook is opened")
check(controller.currentNotebook?.name == "未命名笔记 2", "second notebook named 未命名笔记 2")
check(controller.summaries.count == 2, "two notebooks in library")
check(controller.lastOpenedId == createdID, "last opened tracked")
controller.renameCurrentNotebook(to: "  数学分析  ")
check(controller.currentNotebook?.name == "数学分析", "rename trims whitespace")
check(controller.summaries.first(where: { $0.id == createdID })?.name == "数学分析", "summary updated after rename")
let page1ID = controller.currentNotebook!.pages[0].id

// 3. Commit does not bump canvasRevision; undo/redo/clear do.
section("commit / undo / redo / clear")
let revisionAfterOpen = controller.canvasRevision
let s1 = makeStroke(tool: .pen, color: "#23262b", size: 1.0, seed: 1)
controller.commitPageStrokes([s1])
check(controller.currentNotebook?.currentPage.strokes.count == 1, "stroke committed")
check(controller.canvasRevision == revisionAfterOpen, "commit does not bump canvasRevision")
check(controller.canUndo && !controller.canRedo, "undo available after commit")
check(controller.summaries.first(where: { $0.id == createdID })?.strokeCount == 1, "summary stroke count updated")
controller.undo()
check(controller.currentNotebook?.currentPage.strokes.isEmpty == true, "undo removes stroke")
check(controller.canvasRevision == revisionAfterOpen + 1, "undo bumps canvasRevision")
check(!controller.canUndo && controller.canRedo, "redo available after undo")
controller.redo()
check(controller.currentNotebook?.currentPage.strokes == [s1], "redo restores stroke")
check(controller.currentNotebook?.currentPage.strokes.first?.points == s1.points, "points survive undo/redo")
controller.clearCurrentPage()
check(controller.currentNotebook?.currentPage.strokes.isEmpty == true, "clear empties page")
controller.undo()
check(controller.currentNotebook?.currentPage.strokes == [s1], "undo restores cleared page")

// 4. Pages: add, switch, delete, never below one page.
section("pages")
controller.addPage()
check(controller.currentNotebook?.pages.count == 2, "page added")
let page2ID = controller.currentNotebook!.pages[1].id
check(controller.currentNotebook?.currentPageId == page2ID, "new page selected")
let s2 = makeStroke(tool: .ballpoint, color: "#3b64dc", size: 0.9, seed: 2)
controller.commitPageStrokes([s2])
controller.selectPage(page1ID)
check(controller.currentNotebook?.currentPageId == page1ID, "select page 1")
let s3 = makeStroke(tool: .highlighter, color: "#f5c542", size: 1.4, seed: 3)
controller.commitPageStrokes([s1, s3])
check(controller.currentNotebook?.pages[0].strokes == [s1, s3], "page 1 has two strokes")
controller.selectPage(page2ID)
check(controller.currentNotebook?.currentPage.strokes == [s2], "page 2 keeps its own strokes")
controller.deleteCurrentPage()
check(controller.currentNotebook?.pages.count == 1, "page deleted")
check(controller.currentNotebook?.currentPageId == page1ID, "neighbor page selected after delete")
controller.deleteCurrentPage()
check(controller.currentNotebook?.pages.count == 1, "last page is never deleted")
controller.undo()
check(controller.currentNotebook?.pages.count == 2, "undo restores deleted page")
check(controller.currentNotebook?.pages[1].strokes == [s2], "restored page keeps strokes")
controller.redo()
check(controller.currentNotebook?.pages.count == 1, "redo deletes page again")
check(controller.currentNotebook?.pages[0].strokes == [s1, s3], "page 1 intact")

// 5. Autosave JSON schema + reload from disk.
section("persistence round-trip")
let notebookFile = store.notebooksURL.appendingPathComponent("\(createdID).json")
let rawData = try Data(contentsOf: notebookFile)
let raw = try JSONSerialization.jsonObject(with: rawData) as! [String: Any]
check(raw["createdAt"] is Double && raw["updatedAt"] is Double, "notebook has createdAt/updatedAt")
check(raw["currentPageId"] as? String == page1ID, "currentPageId persisted")
let rawPages = raw["pages"] as! [[String: Any]]
check(rawPages.count == 1, "one page persisted")
let rawStrokes = rawPages[0]["strokes"] as! [[String: Any]]
check(rawStrokes.count == 2, "two strokes persisted")
check(Set(rawStrokes[0].keys) == Set(["id", "tool", "color", "size", "points"]), "stroke keys exactly id/tool/color/size/points")
check(rawStrokes[1]["tool"] as? String == "highlighter", "tool encoded as string key")
let rawPoints = rawStrokes[1]["points"] as! [[String: Any]]
check(rawPoints.count == 3, "points persisted")
check(Set(rawPoints[0].keys) == Set(["x", "y", "pressure", "timestamp"]), "point keys x/y/pressure/timestamp")

let rawIndex = try JSONSerialization.jsonObject(with: Data(contentsOf: store.indexURL)) as! [String: Any]
check(rawIndex["lastOpenedId"] as? String == createdID, "index stores lastOpenedId")
check((rawIndex["notebookOrder"] as? [String])?.contains(createdID) == true, "index stores notebook order")

let reloaded = NotebookController(store: NotebookStore(baseURL: base))
check(reloaded.summaries.count == 2, "notebooks restored on relaunch")
check(reloaded.currentNotebook == nil, "relaunch shows library")
check(reloaded.lastOpenedId == createdID, "last opened restored")
reloaded.openNotebook(createdID)
check(reloaded.currentNotebook?.name == "数学分析", "name restored")
check(reloaded.currentNotebook?.pages.count == 1, "page count restored")
check(reloaded.currentNotebook?.pages[0].strokes == [s1, s3], "exact strokes/points/pressure restored")
check(reloaded.currentNotebook?.currentPageId == page1ID, "current page restored")
check(reloaded.canUndo == false, "undo stack starts fresh after relaunch")

// 6. Tolerant decoding (Android-style integer brush / legacy key).
section("tolerant decoding")
let legacy = """
{"tool": 2, "color": "#FF0000", "size": 1.5, "points": [{"x": 1, "y": 2, "pressure": 0.7, "timestamp": 3}]}
""".data(using: .utf8)!
let legacyStroke = try JSONDecoder().decode(InkStroke.self, from: legacy)
check(legacyStroke.tool == .fountain, "integer tool decoded")
check(legacyStroke.color == "#ff0000", "color normalized to lowercase")
let androidStyle = """
{"brush": 3, "color": "#f5c542", "size": 1, "points": [{"x": 0, "y": 0, "pressure": 0.5, "timestamp": 0}]}
""".data(using: .utf8)!
check((try? JSONDecoder().decode(InkStroke.self, from: androidStyle))?.tool == .highlighter, "legacy brush key accepted")
let bad = "{\"tool\": \"crayon\", \"color\": \"#000000\", \"size\": 1, \"points\": []}".data(using: .utf8)!
check((try? JSONDecoder().decode(InkStroke.self, from: bad)) == nil, "unknown tool rejected")
let corruptNotebook = """
{"id": "nb-corrupt", "name": "损坏", "pages": [{"id": "p1", "strokes": [{"tool": "nope"}]}], "currentPageId": "missing"}
""".data(using: .utf8)!
do {
    let nb = try JSONDecoder().decode(Notebook.self, from: corruptNotebook)
    check(nb.id == "nb-corrupt" && nb.pages.count == 1, "partially corrupt notebook still loads")
    check(nb.currentPageId == nb.pages[0].id, "invalid currentPageId falls back to first page")
    check(nb.pages[0].strokes.isEmpty, "invalid stroke dropped")
} catch {
    check(false, "partially corrupt notebook should decode: \(error)")
}

let duplicateIDs = """
{"id": "nb-dup", "name": "重复 ID", "currentPageId": "page-a", "pages": [
  {"id": "page-a", "strokes": [
     {"id": "s1", "tool": "pen", "color": "#000000", "size": 1, "points": [{"x": 1, "y": 1, "pressure": 0.5, "timestamp": 0}]},
     {"id": "s1", "tool": "pen", "color": "#000000", "size": 1, "points": [{"x": 2, "y": 2, "pressure": 0.5, "timestamp": 0}]}
  ]},
  {"id": "page-a", "strokes": []}
]}
""".data(using: .utf8)!
do {
    let dup = try JSONDecoder().decode(Notebook.self, from: duplicateIDs)
    check(dup.pages.count == 2, "duplicate page ids both kept")
    check(dup.pages[0].id != dup.pages[1].id, "duplicate page id re-issued")
    check(dup.currentPageId == "page-a", "currentPageId still points at first page")
    check(dup.pages[0].strokes.count == 2, "duplicate stroke ids both kept")
    check(dup.pages[0].strokes[0].id != dup.pages[0].strokes[1].id, "duplicate stroke id re-issued")
} catch {
    check(false, "duplicate-id notebook should decode: \(error)")
}

// 7. Rename / delete notebooks and library invariants.
section("library management")
let second = reloaded.createNotebook()
check(reloaded.currentNotebook?.name != "数学分析", "new notebook gets a distinct name")
reloaded.renameCurrentNotebook(to: "错题本")
check(reloaded.summaries.contains(where: { $0.name == "错题本" }), "renamed notebook in library")
reloaded.closeNotebook()
check(reloaded.currentNotebook == nil, "close returns to library")
reloaded.deleteNotebook(createdID)
check(!reloaded.summaries.contains(where: { $0.id == createdID }), "deleted notebook gone from summaries")
check(!FileManager.default.fileExists(atPath: notebookFile.path), "deleted notebook file removed")
check(reloaded.lastOpenedId != createdID, "lastOpened cleared")
reloaded.deleteNotebook(second)
check(reloaded.summaries.count == 1, "library never empty after deleting everything")
check(reloaded.summaries[0].id != second && reloaded.summaries[0].id != createdID, "fresh replacement notebook created")
let third = NotebookController(store: NotebookStore(baseURL: base))
check(third.summaries.count == 1, "replacement notebook persisted")
check(third.summaries[0].strokeCount == 0, "replacement notebook is blank")

// 8. Undo depth cap (60) and per-notebook history isolation.
section("undo depth & per-notebook history")
third.openNotebook(third.summaries[0].id)
let nbA = third.currentNotebook!.id
for i in 0..<65 {
    third.commitPageStrokes((third.currentNotebook?.currentPage.strokes ?? []) + [makeStroke(tool: .pen, color: "#23262b", size: 1, seed: Double(i))])
}
check(third.currentNotebook?.currentPage.strokes.count == 65, "65 strokes committed")
var undone = 0
while third.canUndo && undone < 200 {
    third.undo()
    undone += 1
}
check(undone == 60, "undo capped at 60 steps (undid \(undone))")
check(third.currentNotebook?.currentPage.strokes.count == 5, "5 strokes remain after capped undo")
// A second notebook has its own history.
let nbB = third.createNotebook()
check(third.canUndo == false, "new notebook starts with empty history")
third.addPage()
check(third.canUndo == true, "second notebook records its own history")
third.closeNotebook()
third.openNotebook(nbA)
check(third.currentNotebook?.currentPage.strokes.count == 5, "notebook A state preserved")
check(third.canRedo == true || third.canUndo == true, "notebook A history preserved per notebook")
third.deleteNotebook(nbB)
check(third.summaries.count == 1, "delete second notebook keeps the rest")
check(third.currentNotebook?.id == nbA, "deleting another notebook does not close the active one")

print(failures == 0 ? "Model host test passed (all checks)" : "\(failures) model check(s) FAILED")
exit(failures == 0 ? 0 : 1)
