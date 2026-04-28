import Testing

@testable import DDSMCPCore
@testable import DDSMCPPostgres

@Suite("PostgresURL")
struct PostgresURLTests {
    @Test("Basic postgres:// URL with all parts")
    func basic() throws {
        let url = try PostgresURL("postgres://alice:s3cret@db.example.com:6543/trades")
        #expect(url.host == "db.example.com")
        #expect(url.port == 6543)
        #expect(url.username == "alice")
        #expect(url.password == "s3cret")
        #expect(url.database == "trades")
    }

    @Test("Default port is 5432")
    func defaultPort() throws {
        let url = try PostgresURL("postgresql://u@h/d")
        #expect(url.port == 5432)
    }

    @Test("No username defaults to 'postgres'")
    func defaultUser() throws {
        let url = try PostgresURL("postgres://h/d")
        #expect(url.username == "postgres")
    }

    @Test("No database is nil")
    func noDatabase() throws {
        let url = try PostgresURL("postgres://h")
        #expect(url.database == nil)
    }

    @Test("Percent-encoded password is decoded")
    func percentEncodedPassword() throws {
        let url = try PostgresURL("postgres://u:p%40ss@h/d")
        #expect(url.password == "p@ss")
    }

    @Test("sslmode query parameter is honoured")
    func sslMode() throws {
        let url = try PostgresURL("postgres://u@h/d?sslmode=require")
        #expect(url.sslMode == .require)
    }

    @Test("Default sslmode is prefer")
    func defaultSSLMode() throws {
        let url = try PostgresURL("postgres://u@h/d")
        #expect(url.sslMode == .prefer)
    }

    @Test(
        "Bad schemes rejected",
        arguments: ["mysql://h/d", "http://h/d", "h/d", ""]
    )
    func rejectsBadScheme(raw: String) {
        #expect(throws: DDSMCPError.self) {
            _ = try PostgresURL(raw)
        }
    }
}
