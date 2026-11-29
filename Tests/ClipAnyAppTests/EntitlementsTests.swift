import Foundation
import Testing

/// NFR-12, NFR-17, ADR-0003: the Hardened Runtime without exceptions, and no signing
/// identity in the repository. The signature of a built app is checked by
/// `scripts/verify-signature.sh`.
struct EntitlementsTests {
    @Test func testEntitlementsFileIsEmpty() throws {
        #expect(try RepositoryFiles.entitlements().isEmpty)
        #expect(try RepositoryFiles.projectYML().contains("CODE_SIGN_ENTITLEMENTS: App/clipAny.entitlements\n"))
    }

    /// T-114 (ADR-0016): the ad-hoc release's entitlements hold exactly
    /// `disable-library-validation`, so Sparkle loads under the Hardened Runtime. The
    /// release script passes them on the command line; `project.yml` signs with the
    /// empty file above.
    @Test func testAdHocReleaseEntitlementsAreOnlyLibraryValidation() throws {
        let entitlements = try RepositoryFiles.adHocReleaseEntitlements()
        #expect(Set(entitlements.keys) == ["com.apple.security.cs.disable-library-validation"])
        #expect(entitlements["com.apple.security.cs.disable-library-validation"] as? Bool == true)
        #expect(try !RepositoryFiles.projectYML().contains("CODE_SIGN_ENTITLEMENTS: App/clipAny-AdHoc.entitlements"))
    }

    /// Xcode adds `get-task-allow` by itself unless told not to.
    @Test func testReleaseBuildsHaveHardenedRuntimeAndNoAddedEntitlements() throws {
        #expect(try RepositoryFiles.projectBaseSetting("ENABLE_HARDENED_RUNTIME") == "YES")
        #expect(try RepositoryFiles.projectBaseSetting("CODE_SIGN_INJECT_BASE_ENTITLEMENTS[config=Release]") == "NO")
    }

    /// Placeholders only: the release pipeline passes the real values on the command line.
    @Test func testNoSigningIdentityIsCommitted() throws {
        #expect(try RepositoryFiles.projectBaseSetting("CODE_SIGN_STYLE") == "Manual")
        #expect(try RepositoryFiles.projectBaseSetting("CLIPANY_TEAM_ID").isEmpty)
        #expect(try RepositoryFiles.projectBaseSetting("CLIPANY_CODE_SIGN_IDENTITY") == "-")
        #expect(try RepositoryFiles.projectBaseSetting("CLIPANY_CODE_SIGN_FLAGS").isEmpty)
        #expect(try RepositoryFiles.projectBaseSetting("CODE_SIGN_IDENTITY[config=Release]") == "$(CLIPANY_CODE_SIGN_IDENTITY)")
        #expect(try RepositoryFiles.projectBaseSetting("OTHER_CODE_SIGN_FLAGS[config=Release]") == "$(CLIPANY_CODE_SIGN_FLAGS)")
    }
}
