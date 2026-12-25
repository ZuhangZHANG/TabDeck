import XCTest
@testable import TabDeck

final class UpdateTests: XCTestCase {
    private func result(_ json: String, status: Int = 200, headers: [String:String]? = nil) async -> UpdateChecker.Outcome {
        await UpdateChecker.check(installed: "0.3.1") { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.host, "api.github.com")
            XCTAssertEqual(url.path, "/repos/\(UpdateChecker.repository)/releases")
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            XCTAssertNil(request.value(forHTTPHeaderField:"Authorization"))
            let response = try XCTUnwrap(HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:headers))
            return (Data(json.utf8),response)
        }
    }

    func testVersionOrder() throws {
        let ordered = ["v0.3.1","0.3.2-beta.2","0.3.2-beta.10","0.3.2","0.10.0","1.0"]
        let versions = try ordered.map { try XCTUnwrap(ReleaseVersion($0)) }
        XCTAssertEqual(versions.reversed().sorted(),versions)
        XCTAssertEqual(ReleaseVersion("v1.0"),ReleaseVersion("1.0.0"))
        for tag in ["","v","../1.2.3","v1.a.0","0.5.1-","1.2.3/notes","2.0-rc..1"] {
            XCTAssertNil(ReleaseVersion(tag))
        }
    }

    func testPublicReleaseOrderAndTrustedPage() async {
        let outcome = await result("""
            [
              {"tag_name":"v3.0.0","draft":true,"prerelease":false},
              {"tag_name":"v0.4.0","draft":false,"prerelease":true},
              {"tag_name":"v0.10.0","draft":false,"prerelease":false,"html_url":"https://example.org/download"},
              {"tag_name":"v0.5.1","draft":false,"prerelease":false}
            ]
            """)
        XCTAssertEqual(outcome,.available(tag:"v0.10.0", preview:false,
            url:UpdateChecker.page.appendingPathComponent("tag/v0.10.0")))
    }

    func testPreviewAndCurrentAreDistinct() async {
        let preview = await result(#"[{"tag_name":"v0.3.2","draft":false,"prerelease":true}]"#)
        XCTAssertEqual(preview,.available(tag:"v0.3.2", preview:true,
            url:UpdateChecker.page.appendingPathComponent("tag/v0.3.2")))
        let current = await result(#"[{"tag_name":"v0.3.1","draft":false,"prerelease":true}]"#)
        XCTAssertEqual(current,.current)
        let older = await result(#"[{"tag_name":"v0.3.0","draft":false,"prerelease":false}]"#)
        XCTAssertEqual(older,.current)
    }

    func testNoReleaseAndFailureNeverClaimCurrent() async {
        let draft = await result(#"[{"tag_name":"v0.4.0","draft":true,"prerelease":false}]"#)
        let invalidTag = await result(#"[{"tag_name":"nightly","draft":false,"prerelease":false}]"#)
        let empty = await result("[]")
        let malformed = await result("invalid")
        let missing = await result("{}",status:404)
        let limited = await result("{}",status:403,headers:["X-RateLimit-Remaining":"0"])
        let offline = await UpdateChecker.check(installed:"0.3.1") { _ in throw URLError(.notConnectedToInternet) }
        XCTAssertEqual([draft,invalidTag,empty,malformed,missing,limited,offline],
                       [.noReleases,.failed,.noReleases,.failed,.notPublished,.rateLimited,.offline])
    }
}
