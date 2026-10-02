import Foundation
import XCTest
@testable import NarrasonTerminalCore

final class TerminalConfigurationTransportTests: XCTestCase {
    func testConfigurationUsesSavedServiceAndPreservesEncodedPathAndQuery() throws {
        let transport = TerminalConfigurationTransport(serviceURL: URL(string: "https://narrason.example.ts.net/service%20root/")!)
        let body = Data(#"{"name":"朗读者"}"#.utf8)
        let request = try transport.request(path: "/api/personas/reader/voices/voice_1/clone?model=flash", method: "POST", body: body,
                                            headers: ["content-type": "application/json", "host": "elsewhere.example", "authorization": "should-not-forward"])
        XCTAssertEqual(request.url?.absoluteString, "https://narrason.example.ts.net/service%20root/api/personas/reader/voices/voice_1/clone?model=flash")
        XCTAssertEqual(request.httpBody, body)
        XCTAssertEqual(request.value(forHTTPHeaderField: "content-type"), "application/json")
        XCTAssertNil(request.value(forHTTPHeaderField: "host"))
        XCTAssertNil(request.value(forHTTPHeaderField: "authorization"))
    }

    func testHostCannotForwardExternalOrNonConfigurationRequests() throws {
        let transport = TerminalConfigurationTransport(serviceURL: URL(string: "http://127.0.0.1:17831")!)
        for path in ["https://elsewhere.example/api/config", "//elsewhere.example/api/config", "/v1/audio/speech", "/api/../health", "/api/%2e%2e/health", "/api/config#fragment", "/api/\\elsewhere"] {
            XCTAssertThrowsError(try transport.request(path: path), path)
        }
        XCTAssertThrowsError(try transport.request(path: "/api/config", method: "DELETE"))
    }

    func testMasterRecordingRequestsRetainRangeAndStayOnServiceOrigin() throws {
        let transport = TerminalConfigurationTransport(serviceURL: URL(string: "http://127.0.0.1:17831")!)
        let request = try transport.request(path: "/api/personas/reader/voices/voice_1/master", headers: ["Range": "bytes=0-1023"])
        XCTAssertEqual(request.url?.host, "127.0.0.1")
        XCTAssertEqual(request.url?.port, 17831)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Range"), "bytes=0-1023")
    }
}
