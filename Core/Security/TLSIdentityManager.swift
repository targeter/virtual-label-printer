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
    private let certificateFilename = "localhost-ca.pem"
    private let identityFilename = "localhost-identity.p12"
    private let migratedIdentityFilename = "zebra-browser-print-identity.p12"

    func loadOrCreateIdentity() throws -> (identity: SecIdentity, certificates: [SecCertificate]) {
        let directory = try identityDirectory()

        let migratedIdentity = directory.appendingPathComponent(migratedIdentityFilename)
        let usesMigratedIdentity = FileManager.default.fileExists(atPath: migratedIdentity.path)
        let identityFile = usesMigratedIdentity ? migratedIdentity : directory.appendingPathComponent(identityFilename)
        let data = try Data(contentsOf: identityFile)
        var importedItems: CFArray?
        var options: [String: Any] = [
            kSecImportExportPassphrase as String: usesMigratedIdentity ? "zebra-emulator" : passphrase
        ]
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
        let certificate = try loadAuthority(in: identityDirectory())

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

        if isTrustedForSSL(certificate) {
            return .alreadyTrusted
        }

        // Chrome and Firefox import SSL trust, but ignore hostname-scoped Keychain entries.
        let sslPolicy = SecPolicyCreateSSL(true, nil)
        let trustSettings: [[String: Any]] = [[
            kSecTrustSettingsPolicy as String: sslPolicy,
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

    func isAuthorityTrustedForCurrentUser() throws -> Bool {
        let directory = try identityStorage().appendingPathComponent("localhost-tls-v3", isDirectory: true)
        guard FileManager.default.fileExists(atPath: directory.path) else { return false }
        return try isTrustedForSSL(loadAuthority(in: directory))
    }

    func hasExistingIdentity(legacyOnly: Bool = false) -> Bool {
        let files = FileManager.default
        guard let appSupport = files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return false
        }
        return ["VirtualLabelPrinter", "ZebraBrowserPrintEmulator"].contains { appDirectory in
            let storage = appSupport.appendingPathComponent(appDirectory, isDirectory: true)
            var directories = [storage, storage.appendingPathComponent("localhost-tls-v2", isDirectory: true)]
            if !legacyOnly {
                directories.append(storage.appendingPathComponent("localhost-tls-v3", isDirectory: true))
            }
            return directories.contains { identity in
                return [identityFilename, migratedIdentityFilename].contains { filename in
                    files.fileExists(atPath: identity.appendingPathComponent(filename).path)
                }
            }
        }
    }

    private func loadAuthority(in directory: URL) throws -> SecCertificate {
        let pem = try String(contentsOf: directory.appendingPathComponent(certificateFilename), encoding: .utf8)
        let lines = pem.split(whereSeparator: \.isNewline)
        guard lines.first == "-----BEGIN CERTIFICATE-----",
              lines.last == "-----END CERTIFICATE-----",
              let der = Data(base64Encoded: lines.dropFirst().dropLast().joined()),
              let certificate = SecCertificateCreateWithData(nil, der as CFData) else {
            throw TLSIdentityError.certificateLoadFailed
        }
        return certificate
    }

    private func identityStorage() throws -> URL {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw TLSIdentityError.appSupportDirectoryUnavailable
        }
        return appSupport.appendingPathComponent("VirtualLabelPrinter", isDirectory: true)
    }

    private func identityDirectory() throws -> URL {
        let fileManager = FileManager.default
        let storage = try identityStorage()
        let identity = storage.appendingPathComponent("localhost-tls-v3", isDirectory: true)
        guard !fileManager.fileExists(atPath: identity.path) else {
            return identity
        }

        let staging = storage.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true, attributes: [
            .posixPermissions: 0o700
        ])
        defer { try? fileManager.removeItem(at: staging) }

        let legacy = storage.deletingLastPathComponent().appendingPathComponent("ZebraBrowserPrintEmulator", isDirectory: true)
            .appendingPathComponent(identity.lastPathComponent, isDirectory: true)
        let legacyCertificate = legacy.appendingPathComponent(certificateFilename)
        let legacyIdentity = legacy.appendingPathComponent(identityFilename)
        if fileManager.fileExists(atPath: legacyCertificate.path),
           fileManager.fileExists(atPath: legacyIdentity.path) {
            try fileManager.copyItem(at: legacyCertificate, to: staging.appendingPathComponent(certificateFilename))
            try fileManager.copyItem(at: legacyIdentity, to: staging.appendingPathComponent(migratedIdentityFilename))
        } else {
            try generateIdentity(in: staging)
        }
        do {
            try fileManager.moveItem(at: staging, to: identity)
        } catch {
            // Another instance may have finished generating the identity first.
            guard fileManager.fileExists(atPath: identity.path) else { throw error }
        }
        return identity
    }

    private func generateIdentity(in directory: URL) throws {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/openssl") else {
            throw TLSIdentityError.opensslMissing
        }

        let work = directory.appendingPathComponent("work", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false)
        let authority = directory.appendingPathComponent(certificateFilename)
        let authorityKey = work.appendingPathComponent("ca.key")
        let key = work.appendingPathComponent("localhost.key")
        let request = work.appendingPathComponent("localhost.csr")
        let certificate = work.appendingPathComponent("localhost.pem")
        let extensions = work.appendingPathComponent("localhost.ext")

        try runOpenSSL(arguments: [
            "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-sha256",
            "-keyout", authorityKey.path, "-out", authority.path,
            "-days", "825", "-subj", "/CN=Virtual Label Printer Local CA",
            "-addext", "basicConstraints=critical,CA:TRUE,pathlen:0",
            "-addext", "keyUsage=critical,keyCertSign",
            "-addext", "nameConstraints=critical,permitted;DNS:localhost,permitted;IP:127.0.0.1/255.255.255.255,permitted;IP:::1/ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff"
        ])
        try runOpenSSL(arguments: [
            "req", "-new", "-newkey", "rsa:2048", "-nodes", "-sha256",
            "-keyout", key.path, "-out", request.path, "-subj", "/CN=localhost"
        ])
        try """
        basicConstraints=critical,CA:FALSE
        keyUsage=critical,digitalSignature,keyEncipherment
        extendedKeyUsage=serverAuth
        subjectAltName=DNS:localhost,IP:127.0.0.1,IP:::1
        """.write(to: extensions, atomically: true, encoding: .utf8)
        try runOpenSSL(arguments: [
            "x509", "-req", "-sha256", "-days", "825",
            "-in", request.path, "-out", certificate.path,
            "-CA", authority.path, "-CAkey", authorityKey.path,
            "-set_serial", "0x" + UUID().uuidString.replacingOccurrences(of: "-", with: ""),
            "-extfile", extensions.path
        ])

        // The CA signs only this identity. Remove its private key before publishing the identity.
        try FileManager.default.removeItem(at: authorityKey)
        try runOpenSSL(arguments: [
            "pkcs12", "-export", "-inkey", key.path, "-in", certificate.path,
            "-certfile", authority.path,
            "-out", directory.appendingPathComponent(identityFilename).path,
            "-passout", "pass:\(passphrase)"
        ])
        try FileManager.default.removeItem(at: work)
    }

    private func isTrustedForSSL(_ certificate: SecCertificate) -> Bool {
        var trustSettings: CFArray?
        let status = SecTrustSettingsCopyTrustSettings(certificate, .user, &trustSettings)
        guard status == errSecSuccess,
              let settings = trustSettings as? [[String: Any]] else {
            return false
        }

        return settings.isEmpty || settings.contains { setting in
            guard setting[kSecTrustSettingsPolicyString as String] == nil,
                  setting[kSecTrustSettingsApplication as String] == nil,
                  setting[kSecTrustSettingsKeyUsage as String] == nil else {
                return false
            }
            if let policy = setting[kSecTrustSettingsPolicy as String] {
                guard let properties = SecPolicyCopyProperties(policy as! SecPolicy) as NSDictionary?,
                      properties[kSecPolicyOid] as? String == kSecPolicyAppleSSL as String else {
                    return false
                }
            }
            let result = setting[kSecTrustSettingsResult as String] as? UInt32
            return result == nil || result == SecTrustSettingsResult.trustRoot.rawValue
        }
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
