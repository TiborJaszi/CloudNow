@testable import CloudNow
import Foundation
import Testing

struct CloudColorShareTests {
    @Test("The server sets the pace, within limits")
    func requestedInterval() {
        #expect(CloudColorShare.requestedInterval(in: Data("{\"every\": 0.033}".utf8)) == 0.033)
        #expect(CloudColorShare.requestedInterval(in: Data("{\"every\": 0}".utf8)) == 0.02)
        #expect(CloudColorShare.requestedInterval(in: Data("{\"every\": 900}".utf8)) == 60)
        #expect(CloudColorShare.requestedInterval(in: Data("no".utf8)) == nil)
        #expect(CloudColorShare.requestedInterval(in: nil) == nil)
    }
}
