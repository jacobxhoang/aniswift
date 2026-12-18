import XCTest

final class ListNavigationTests: XCTestCase {
    @MainActor
    func testBackKeepsTheFilteredListAndVisibleTitleAtLargeText() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        // The welcome tour opens on a first launch, so a fresh simulator is
        // told it was already seen: the test walks the list, not the tour.
        app.launchArguments += ["-aniswift.settings.tour.seen", "YES"]
        var lists: [Any] = []
        for kind in ["anime", "manga"] {
            let rows: [[String: Any]] = (1...40).map { id in
                let name = String(format: "Series %02d", id)
                let title: [String: Any] = ["malID": id, "kind": kind, "name": name,
                                            "original": name, "isAiring": false]
                return ["title": title, "status": kind == "anime" ? "watching" : "reading",
                        "progress": 3, "rating": 8, "updated": "2026-01-01"]
            }
            lists += [kind, ["items": rows, "page": 1, "more": false, "needsReconciliation": false] as [String: Any]]
        }
        let fixture: [String: Any] = ["account": ["id": 1, "name": "Fixture"] as [String: Any], "lists": lists]
        let data = try JSONSerialization.data(withJSONObject: fixture)
        app.launchEnvironment["ANISWIFT_UI_TEST_LIST"] = String(decoding: data, as: UTF8.self)
        app.launch()
        for kind in ["anime", "manga"] {
            let tab = app.tabBars.buttons[kind.capitalized]
            if tab.exists { tab.tap() }
            let filter = app.buttons["Sort and filter"]
            XCTAssertTrue(filter.waitForExistence(timeout: 10))
            filter.tap()
            let completed = app.buttons["Completed"]
            XCTAssertTrue(completed.waitForExistence(timeout: 5))
            if !completed.isHittable { app.swipeUp() }
            completed.tap()
            app.buttons["Close"].tap()
            let search = app.searchFields.firstMatch
            search.tap()
            search.typeText("Series")
            if app.keyboards.buttons["Search"].exists { app.keyboards.buttons["Search"].tap() }
            app.swipeUp(velocity: .slow)
            app.swipeUp(velocity: .slow)
            let visibleRows = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH %@", "list-entry-\(kind)-"))
                .allElementsBoundByIndex.filter { $0.isHittable }
            guard let visible = visibleRows.dropFirst().first ?? visibleRows.first else {
                XCTFail("No titles are accessible in the scrolled list: \(app.debugDescription)")
                return
            }
            let row = app.descendants(matching: .any)[visible.identifier].firstMatch
            row.tap()
            let back = app.navigationBars.buttons.element(boundBy: 0)
            XCTAssertTrue(back.waitForExistence(timeout: 8))
            back.tap()
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertTrue(row.isHittable, "Back should return to the same neighborhood of the list")
            for _ in 0..<18 {
                if search.exists && search.isHittable { break }
                app.swipeDown()
            }
            XCTAssertEqual(search.value as? String, "Series")
            // Active search owns the navigation bar, including its Close button.
            if !filter.exists { app.buttons["Close"].tap() }
            XCTAssertTrue(filter.waitForExistence(timeout: 5))
            XCTAssertEqual(filter.value as? String, "Filters active")
        }
    }
}
