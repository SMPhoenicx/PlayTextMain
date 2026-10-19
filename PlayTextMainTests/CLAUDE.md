# Test target rules

<!-- Install at <repo>/<AppName>Tests/CLAUDE.md. Loads only when Claude works on files in this folder. -->

- New tests use Swift Testing: a `@Suite` per type under test, `@Test("plain-English behavior")` per case. Extend existing XCTest files in XCTest style.
- Arrange / Act / Assert, with a blank line between phases. One behavior per test.
- `#expect` for ordinary checks; `#require` when the rest of the test can't continue (unwrapping).
- Async code: `await` directly in the test. No `XCTestExpectation` or `sleep`; if a test needs to wait, inject a clock or use `confirmation`.
- Tests never depend on the real date, time zone, or network. Inject a date/clock provider and a fake transport.
- Fixtures (sample JSON) load from the test bundle; don't inline large JSON strings.
- Test files mirror source files: `FeedViewModel.swift` → `FeedViewModelTests.swift`.
- Don't run the tests; I run the suite myself.
