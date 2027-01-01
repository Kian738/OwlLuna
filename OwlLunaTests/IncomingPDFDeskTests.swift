import XCTest
@testable import OwlLuna

@MainActor
final class IncomingPDFDeskTests: XCTestCase {
    func testAnActiveShelfReceivesThePDFWithoutAsking() {
        let desk = IncomingPDFDesk()
        let shelf = UUID()
        let pdf = URL(fileURLWithPath: "/tmp/lecture.pdf")
        var received: ([URL], UUID?)?
        desk.toShelf = { received = ($0, $1) }

        desk.receive([pdf], shelf: shelf, hasShelves: true)

        XCTAssertEqual(received?.0, [pdf])
        XCTAssertEqual(received?.1, shelf)
        XCTAssertTrue(desk.asking.isEmpty)
    }

    func testAnUnscopedPDFWaitsForAShelfWhenShelvesExist() {
        let desk = IncomingPDFDesk()
        let shelf = UUID()
        let pdf = URL(fileURLWithPath: "/tmp/lecture.pdf")
        var received: ([URL], UUID?)?
        desk.toShelf = { received = ($0, $1) }

        desk.receive([pdf], shelf: nil, hasShelves: true)

        XCTAssertNil(received)
        XCTAssertEqual(desk.asking, [pdf])
        desk.chooseShelf(shelf)
        XCTAssertEqual(received?.0, [pdf])
        XCTAssertEqual(received?.1, shelf)
        XCTAssertTrue(desk.asking.isEmpty)
    }

    func testAnUnscopedPDFGoesToAllNotebooksWhenThereAreNoShelves() {
        let desk = IncomingPDFDesk()
        let pdf = URL(fileURLWithPath: "/tmp/lecture.pdf")
        var received: ([URL], UUID?)?
        desk.toShelf = { received = ($0, $1) }

        desk.receive([pdf], shelf: nil, hasShelves: false)

        XCTAssertEqual(received?.0, [pdf])
        XCTAssertNil(received?.1)
        XCTAssertTrue(desk.asking.isEmpty)
    }
}
