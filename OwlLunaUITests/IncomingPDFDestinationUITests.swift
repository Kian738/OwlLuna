import XCTest

@MainActor
final class IncomingPDFDestinationUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testAnUnscopedSharedPDFAsksForItsDestination() {
        let app = XCUIApplication()
        app.launchArguments = ["-storageRoot", "incomingdestination", "-resetStorage", "-seedLibrary", "3",
                               "-sharePDF", "Lecture 4", "-keepUndoVisible", "-appearance", "light"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Choose a Shelf"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["shelf.destination.all"].exists)
        let biology = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Biology")).firstMatch
        XCTAssertTrue(biology.exists, "the picker lists existing shelves by name")
        biology.tap()

        XCTAssertTrue(app.buttons["notebook.Lecture 4"].waitForExistence(timeout: 30),
                      "the PDF becomes a notebook in the chosen shelf")
    }
}
