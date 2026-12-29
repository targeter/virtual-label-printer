import Foundation
import Security

enum TLSIdentityError: LocalizedError {
    case opensslMissing
    case opensslFailed(String)
    case identityImportFailed
    case appSupportDirectoryUnavailable
    case certificateLoadFailed
    case keychainOperationFailed(String)

    var errorDescription: String? {
        switch self {
        case .opensslMissing:
            return "OpenSSL is unavailable."
        case .opensslFailed(let output):
            return "OpenSSL failed: \(output)"
        case .identityImportFailed:
            return "Could not import the local HTTPS identity."
        case .appSupportDirectoryUnavailable:
            return "The Application Support directory is unavailable."
        case .certificateLoadFailed:
            return "Could not read the local HTTPS certificate as a PEM-encoded X.509 certificate."
        case .keychainOperationFailed(let message):
            return message
        }
    }
}

enum CertificateTrustResult {
    case installed
    case alreadyTrusted
}

final class TLSIdentityManager {
    private let passphrase = "virtual-label-printer"

    func loadOrCreateIdentity() throws -> (identity: SecIdentity, certificates: [SecCertificate]) {
        let paths = try certificatePaths()
        try ensureCertificateFiles(paths: paths)

        let data = try Data(contentsOf: paths.pkcs12)
        var importedItems: CFArray?
        var options: [String: Any] = [kSecImportExportPassphrase as String: passphrase]
        if #available(macOS 15.0, *) {
            options[kSecImportToMemoryOnly as String] = true
        }
        let status = SecPKCS12Import(data as CFData, options as CFDictionary, &importedItems)
        guard status == errSecSuccess,
              let items = importedItems as? [[String: Any]],
              let first = items.first,
              let identity = first[kSecImportItemIdentity as String] as! SecIdentity? else {
            throw TLSIdentityError.identityImportFailed
        }

        let chain = first[kSecImportItemCertChain as String] as? [SecCertificate]
        let certificates = chain ?? []
        return (identity, certificates)
    }

    func trustCertificateForCurrentUser() throws -> CertificateTrustResult {
        let paths = try certificatePaths()
        try ensureCertificateFiles(paths: paths)

        let pem = try String(contentsOf: paths.cert, encoding: .utf8)
        let lines = pem.split(whereSeparator: \.isNewline)
        guard lines.first == "-----BEGIN CERTIFICATE-----",
              lines.last == "-----END CERTIFICATE-----",
              let der = Data(base64Encoded: lines.dropFirst().dropLast().joined()),
              let certificate = SecCertificateCreateWithData(nil, der as CFData) else {
            throw TLSIdentityError.certificateLoadFailed
        }

        let addStatus = SecItemAdd([
            kSecClass as String: kSecClassCertificate,
            kSecValueRef as String: certificate
        ] as CFDictionary, nil)

        guard addStatus == errSecSuccess || addStatus == errSecDuplicateItem else {
            let detail = SecCopyErrorMessageString(addStatus, nil) as String? ?? "Unknown Keychain error"
            throw TLSIdentityError.keychainOperationFailed(
                "Could not add the certificate to the Keychain (OSStatus \(addStatus)): \(detail)"
            )
        }

        if isLocalhostTrusted(certificate) {
            return .alreadyTrusted
        }

        let sslPolicy = SecPolicyCreateSSL(true, "localhost" as CFString)
        let trustSettings: [[String: Any]] = [[
            kSecTrustSettingsPolicy as String: sslPolicy,
            kSecTrustSettingsPolicyString as String: "localhost",
            kSecTrustSettingsResult as String: SecTrustSettingsResult.trustRoot.rawValue
        ]]

        let status = SecTrustSettingsSetTrustSettings(
            certificate,
            SecTrustSettingsDomain.user,
            trustSettings as CFTypeRef
        )

        guard status == errSecSuccess else {
            let detail = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown Keychain error"
            throw TLSIdentityError.keychainOperationFailed(
                "Could not set certificate trust (OSStatus \(status)): \(detail)"
            )
        }

        return .installed
    }

    private func certificatePaths() throws -> (directory: URL, cert: URL, key: URL, pkcs12: URL) {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw TLSIdentityError.appSupportDirectoryUnavailable
        }
        // Keep the legacy identity intact. It lacks a subject alternative name.
        let directory = appSupport
            .appendingPathComponent("VirtualLabelPrinter", isDirectory: true)
            .appendingPathComponent("localhost-tls-v2", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (
            directory,
            directory.appendingPathComponent("localhost-cert.pem"),
            directory.appendingPathComponent("localhost-key.pem"),
            directory.appendingPathComponent("localhost-identity.p12")
        )
    }

    private func generateCertificateFiles(paths: (directory: URL, cert: URL, key: URL, pkcs12: URL)) throws {
        guard FileManager.default.isReadableFile(atPath: "/usr/bin/openssl") else {
            throw TLSIdentityError.opensslMissing
        }

        try runOpenSSL(arguments: [
            "req", "-x509", "-newkey", "rsa:2048", "-nodes",
            "-keyout", paths.key.path,
            "-out", paths.cert.path,
            "-days", "825",
            "-sha256",
            "-subj", "/CN=localhost",
            "-addext", "subjectAltName=DNS:localhost,IP:127.0.0.1",
            "-addext", "extendedKeyUsage=serverAuth"
        ])

        try runOpenSSL(arguments: [
            "pkcs12", "-export",
            "-inkey", paths.key.path,
            "-in", paths.cert.path,
            "-out", paths.pkcs12.path,
            "-passout", "pass:\(passphrase)"
        ])
    }

    private func ensureCertificateFiles(paths: (directory: URL, cert: URL, key: URL, pkcs12: URL)) throws {
        let fileManager = FileManager.default
        let hasPKCS12 = fileManager.fileExists(atPath: paths.pkcs12.path)
        let hasCertificate = fileManager.fileExists(atPath: paths.cert.path)
        let hasKey = fileManager.fileExists(atPath: paths.key.path)

        if hasPKCS12 && hasCertificate && hasKey {
            return
        }

        try generateCertificateFiles(paths: paths)
    }

    private func isLocalhostTrusted(_ certificate: SecCertificate) -> Bool {
        var trustSettings: CFArray?
        let status = SecTrustSettingsCopyTrustSettings(certificate, .user, &trustSettings)
        guard status == errSecSuccess,
              let items = trustSettings as? [[String: Any]] else {
            return false
        }

        for item in items {
            let policyString = item[kSecTrustSettingsPolicyString as String] as? String
            let resultRaw = (item[kSecTrustSettingsResult as String] as? NSNumber)?.intValue
                ?? Int(SecTrustSettingsResult.invalid.rawValue)

            let isTrustedResult = resultRaw == Int(SecTrustSettingsResult.trustRoot.rawValue)

            if isTrustedResult && (policyString == nil || policyString == "localhost") {
                return true
            }
        }

        return false
    }

    private func runOpenSSL(arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        process.arguments = arguments

        let stderrPipe = Pipe()
        process.standardError = stderrPipe

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? "Unknown OpenSSL error"
            throw TLSIdentityError.opensslFailed(output)
        }
    }
}
