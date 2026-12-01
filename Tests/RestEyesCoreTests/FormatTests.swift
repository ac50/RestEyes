import XCTest
@testable import RestEyesCore

final class FormatTests: XCTestCase {
    func testMMSS() {
        XCTAssertEqual(Format.mmss(0), "0:00")
        XCTAssertEqual(Format.mmss(59.4), "0:59")
        XCTAssertEqual(Format.mmss(60), "1:00")
        XCTAssertEqual(Format.mmss(3599), "59:59")
        XCTAssertEqual(Format.mmss(-5), "0:00")
    }

    func testPauseLabel() {
        XCTAssertEqual(Format.pauseLabel(minutes: 2), "2 分钟")
        XCTAssertEqual(Format.pauseLabel(minutes: 10), "10 分钟")
        XCTAssertEqual(Format.pauseLabel(minutes: 60), "1 小时")
        XCTAssertEqual(Format.pauseLabel(minutes: 120), "2 小时")
        XCTAssertEqual(Format.pauseLabel(minutes: 1440), "24 小时")
        XCTAssertEqual(Format.pauseLabel(minutes: 90), "90 分钟")
        XCTAssertEqual(Format.pauseLabel(minutes: 1.5), "1.5 分钟")
        XCTAssertEqual(Format.pauseLabel(minutes: 0.5), "30 秒")
        XCTAssertEqual(Format.pauseLabel(minutes: 1.0 / 60), "1 秒")
    }
}
