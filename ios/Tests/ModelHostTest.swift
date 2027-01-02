// Host-side sanity test for the Foundation-only model layer (no simulator required):
//
//   bash ios/Tests/run.sh
import Foundation

var failures = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    if !condition() {
        failures += 1
        print("FAIL [\(line)]: \(message)")
    }
}
func section(_ name: String) { print("• \(name)") }

section("panorama and full-width reading")
for width: CGFloat in [392, 740, 820, 920, 1138, 1280, 1600] {
    var state = Panorama()
    state.show(.notes)
    let start = PaneLayout(width: width, state: state)
    state.resize(start, first: true, delta: width)
    let full = PaneLayout(width: width, state: state)
    check(abs(full.note - full.width) < 0.001, "notes can expand to full inner width")
    check(full.main >= 279.99 && abs(full.side - start.side) < 0.001, "both chats remain readable")
    check(full.offset == 0, "dragging doesn't move the camera")
    state.resize(full, first: true, delta: start.note - full.width)
    let restored = PaneLayout(width: width, state: state)
    check(abs(restored.main - start.main) < 0.001, "pull the chat back into view")
    state.fit = true
    let fit = PaneLayout(width: width, state: state)
    check(fit.fitted == (width >= 920), "three-pane fit is conditional")
    for value: CGFloat in [0, 0.25, 0.5, 0.704, 1] {
        state.slide(width: width, fraction: value)
        let frame = PaneLayout(width: width, state: state)
        check(!frame.fitted && frame.range > 0, "sliding restores scrolling widths")
        check(abs(frame.offset - value * frame.range) < 0.001, "continuous viewport position")
        check(abs(frame.width + 2 * frame.inset - width) < 0.001, "equal outer gutter and pane gap")
    }

    // Release-only edge snapping with exclusive zones.
    var freeState = Panorama()
    freeState.show(.notes)
    for point in Panorama.snapPoints(alignedProbe(width: width, state: freeState)) {
        freeState = Panorama()
        freeState.show(.notes)
        let probe = PaneLayout(width: width, state: freeState)
        let nudge = min(6, probe.range * 0.01)
        freeState.progress = max(0, point.1 - nudge) / probe.range
        freeState.settleSlider(width: width)
        check(freeState.progress == nil, "slider release settles near edge \(Int(point.1)) at width \(Int(width))")
        let after = PaneLayout(width: width, state: freeState)
        check(abs(after.offset - min(probe.range, max(0, point.1))) < 1.5, "settled offset matches snapped anchor")
    }
}

func alignedProbe(width: CGFloat, state: Panorama) -> PaneLayout { PaneLayout(width: width, state: state) }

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

// A PDF owns one local original. Neither paper changes nor undo may detach it.
section("PDF references, mixed pages and per-notebook paper")
let sourceID = UUID()
let source = PDFSource(document: sourceID, index: 1)
let importedPage = NotePage(height: 580, strokes: [s1], pdf: source)
let imported = Notebook(id: sourceID.uuidString, name: "微积分",
                        pages: [importedPage, NotePage(pdf: PDFSource(document: sourceID, index: 2))])
let original = store.pdfURL(for: imported.id)!
check(store.pdfURL(for: "../workspace") == nil, "PDF paths require UUIDs")
try Data("local copy".utf8).write(to: original)
try third.addImportedNotebook(imported)
check(third.currentNotebook?.id == imported.id && !third.canUndo, "import opens with a fresh history")
let revision = third.canvasRevision
let jump = third.pageJump
let secondID = imported.pages[1].id
third.followPage(secondID, settled: false)
check(third.currentNotebook?.currentPage.pdf?.index == 2, "scroll follows the active page")
check(third.canvasRevision == revision && third.pageJump == jump, "scrolling never requests a jump or ink reload")
let duringFling = try JSONDecoder().decode(Notebook.self, from: Data(contentsOf:
    store.notebooksURL.appendingPathComponent("\(imported.id).json")))
check(duringFling.currentPageId == importedPage.id, "no disk write while coasting")
third.followPage(secondID, settled: true)
third.selectPage(secondID)
check(third.pageJump == jump + 1, "tapping the current thumbnail is an explicit jump")
third.commitPageStrokes([s1, s3], on: importedPage.id)
check(third.currentNotebook?.currentPageId == importedPage.id, "writing follows the touched sheet")
check(third.currentNotebook?.pages[1].strokes.isEmpty == true, "adjacent page unaffected by stroke")
third.followPage(secondID, settled: true)
third.undo()
check(third.currentNotebook?.currentPage == importedPage, "undo targets the touched sheet")
third.followPage(secondID, settled: true)
third.redo()
check(third.currentNotebook?.currentPageId == importedPage.id, "redo follows the original stroke, not the scroll position")
check(third.currentNotebook?.currentPage.strokes == [s1, s3], "redo restores just the edited sheet")
third.undo()
check(third.currentNotebook?.currentPage == importedPage, "undo stays on the restored stroke")
third.commitPageStrokes([s1], on: "removed")
check(third.currentNotebook?.pages == imported.pages, "discard stale pen commit")
third.followPage(secondID, settled: true)
third.addPage()
check(third.currentNotebook?.pages.count == 3 && third.currentNotebook?.currentPage.pdf == nil,
      "new paper after the last PDF page is blank")
third.setPaper(.creamGrid)
third.undo()
check(third.currentNotebook?.pages.count == 2 && third.currentNotebook?.paper == .creamGrid,
      "paper changes do not enter the ink history")
third.redo()
third.selectPage(importedPage.id)
third.deleteCurrentPage()
check(third.currentNotebook?.pages[0].pdf?.index == 2, "deleting a page keeps original PDF indices")
third.undo()
check(third.currentNotebook?.currentPage == importedPage, "undo restores page dimensions, PDF and ink")
let fourth = NotebookController(store: NotebookStore(baseURL: base))
fourth.openNotebook(imported.id)
check(fourth.currentNotebook?.currentPage == importedPage, "PDF and ink survive relaunch")
check(fourth.currentNotebook?.paper == .creamGrid, "paper survives relaunch")
fourth.openNotebook(nbA)
check(fourth.currentNotebook?.paper == .plain, "other notebook keeps its own paper")
fourth.deleteNotebook(imported.id)
check(!FileManager.default.fileExists(atPath: original.path), "deletion removes the PDF copy")

section("continuous paper geometry")
var stack = PaperStack([importedPage, NotePage(width: 410, height: 580), .blank()])
stack.width = 820
check(stack.frame(0).height == 580 && stack.frame(1).minY == 592, "each PDF keeps its ratio")
check(stack.nearest(585) == 0 && stack.nearest(587) == 1, "nearest page at a seam")
check(stack.frame(2).minY == 1764 && stack.size.height == 2924, "blank sheet follows PDF with no extra trailing gap")
let longBook = (0..<2000).map { NotePage(height: $0.isMultiple(of: 2) ? 410 : 1160) }
var narrow = PaperStack(longBook)
narrow.width = 331.25
var wide = narrow
wide.width = 1180.5
wide.gap = 12 / 8
for index in [0, 1, 3, 988, 1999] {
    let y = narrow.frame(index).midY
    let mapped = wide.remap(y, from: narrow)
    check(wide.nearest(mapped) == index, "page index at 8×")
    check(abs(wide.frame(index).midY - mapped) < 0.00001, "no cumulative gutter drift")
    check(abs(narrow.remap(mapped, from: wide) - y) < 0.00001, "resize round trip")
    for fraction: CGFloat in [0.1, 0.5, 0.9] {
        let inGap = narrow.frame(index).minY - fraction * narrow.gap
        let after = wide.remap(inGap, from: narrow)
        check(abs(wide.frame(index).minY - after - fraction * wide.gap) < 0.00001, "anchor inside gap stays in gap")
    }
}

print(failures == 0 ? "Model host test passed (all checks)" : "\(failures) model check(s) FAILED")
exit(failures == 0 ? 0 : 1)
