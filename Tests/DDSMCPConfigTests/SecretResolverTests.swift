import Foundation
import Testing

@testable import DDSMCPConfig
@testable import DDSMCPCore

@Suite("SecretResolver")
struct SecretResolverTests {
    private func resolver(env: [String: String] = [:], files: [String: String] = [:]) -> SecretResolver {
        SecretResolver(
            environment: { env[$0] },
            fileReader: { path in
                guard let value = files[path] else {
                    throw DDSMCPError.validation("file not found: \(path)")
                }
                return value
            }
        )
    }

    @Test("Resolves env var")
    func resolvesEnv() throws {
        let r = resolver(env: ["FOO": "bar"])
        #expect(try r.resolve("hello ${env:FOO}") == "hello bar")
    }

    @Test("Multiple substitutions in one string")
    func multiple() throws {
        let r = resolver(env: ["A": "1", "B": "2"])
        #expect(try r.resolve("a=${env:A}, b=${env:B}") == "a=1, b=2")
    }

    @Test("Default value when env var unset")
    func defaultValue() throws {
        let r = resolver(env: [:])
        #expect(try r.resolve("${env:MISSING:fallback}") == "fallback")
    }

    @Test("Missing env throws validation error")
    func missingEnv() {
        let r = resolver()
        #expect(throws: DDSMCPError.self) {
            _ = try r.resolve("${env:NOT_SET}")
        }
    }

    @Test("File interpolation reads file")
    func fileInterp() throws {
        let r = resolver(files: ["/run/secrets/db": "s3cret"])
        #expect(try r.resolve("url=postgres://${env:USER:dds}:${file:/run/secrets/db}@h/d") ==
            "url=postgres://dds:s3cret@h/d")
    }

    @Test("Strings with no interpolation pass through unchanged")
    func passthrough() throws {
        let r = resolver()
        let s = "no interpolation here"
        #expect(try r.resolve(s) == s)
    }
}
