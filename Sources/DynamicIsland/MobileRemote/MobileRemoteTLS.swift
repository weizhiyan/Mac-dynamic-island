import CryptoKit
import Foundation
import HummingbirdTLS

struct MobileRemoteTLSMaterial: Sendable {
    let configuration: TLSConfiguration
    let certificateAuthorityDER: Data
    let leafCertificateSHA256: String
}

enum MobileRemoteTLSError: LocalizedError {
    case opensslFailed(String)
    case missingCertificate
    case invalidCertificate

    var errorDescription: String? {
        switch self {
        case .opensslFailed(let output):
            return output.isEmpty ? "无法生成局域网证书。" : "无法生成局域网证书：\(output)"
        case .missingCertificate:
            return "找不到局域网证书文件。"
        case .invalidCertificate:
            return "局域网证书格式无效。"
        }
    }
}

final class MobileRemoteTLSStore {
    private struct Metadata: Codable {
        let names: [String]
        let generatedAt: Date
    }

    private let fileManager = FileManager.default
    private let directory: URL

    init() {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        directory = base
            .appendingPathComponent("DynamicIsland", isDirectory: true)
            .appendingPathComponent("MobileRemote", isDirectory: true)
            .appendingPathComponent("TLS", isDirectory: true)
    }

    func loadOrCreate(names: [String]) throws -> MobileRemoteTLSMaterial {
        try prepareDirectory()
        let cleanNames = Self.sortedNames(names)
        let metadataURL = directory.appendingPathComponent("metadata.json")
        let existingMetadata = (try? Data(contentsOf: metadataURL))
            .flatMap { try? JSONDecoder().decode(Metadata.self, from: $0) }
        let hasFiles = [
            "ca-cert.pem",
            "ca-key.pem",
            "server-cert.pem",
            "server-key.pem",
            "server-chain.pem",
            "ca-cert.der"
        ]
            .allSatisfy { fileManager.fileExists(atPath: directory.appendingPathComponent($0).path) }
        let needsLeaf = existingMetadata?.names != cleanNames
            || existingMetadata.map { Date().timeIntervalSince($0.generatedAt) > 350 * 24 * 60 * 60 } == true

        if !hasFiles {
            try createAuthority()
        }
        if !hasFiles || needsLeaf {
            try createServerCertificate(names: cleanNames)
            let metadata = Metadata(names: cleanNames, generatedAt: Date())
            try JSONEncoder().encode(metadata).write(to: metadataURL, options: .atomic)
        }

        let chainURL = directory.appendingPathComponent("server-chain.pem")
        let keyURL = directory.appendingPathComponent("server-key.pem")
        let caDERURL = directory.appendingPathComponent("ca-cert.der")
        guard let chainPEM = try? String(contentsOf: chainURL, encoding: .utf8),
              let keyPEM = try? String(contentsOf: keyURL, encoding: .utf8),
              let caDER = try? Data(contentsOf: caDERURL) else {
            throw MobileRemoteTLSError.missingCertificate
        }

        do {
            let certificates = try NIOSSLCertificate.fromPEMBytes(Array(chainPEM.utf8))
            let privateKey = try NIOSSLPrivateKey(bytes: Array(keyPEM.utf8), format: .pem)
            let leafDER = try certificates.first.map { try Data($0.toDERBytes()) } ?? Data()
            let leafSHA256 = SHA256.hash(data: leafDER)
                .map { String(format: "%02x", $0) }
                .joined()
            let configuration = TLSConfiguration.makeServerConfiguration(
                certificateChain: certificates.map { .certificate($0) },
                privateKey: .privateKey(privateKey)
            )
            return MobileRemoteTLSMaterial(
                configuration: configuration,
                certificateAuthorityDER: caDER,
                leafCertificateSHA256: leafSHA256
            )
        } catch {
            throw MobileRemoteTLSError.invalidCertificate
        }
    }

    private func prepareDirectory() throws {
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    private func createAuthority() throws {
        let config = """
        [req]
        prompt = no
        distinguished_name = dn
        x509_extensions = v3_ca

        [dn]
        CN = Dynamic Island Local CA
        O = Dynamic Island

        [v3_ca]
        basicConstraints = critical,CA:TRUE,pathlen:0
        keyUsage = critical,keyCertSign,cRLSign
        subjectKeyIdentifier = hash
        """
        let configURL = directory.appendingPathComponent("ca.cnf")
        try Data(config.utf8).write(to: configURL, options: .atomic)

        try runOpenSSL([
            "req", "-x509", "-new", "-nodes", "-newkey", "rsa:2048",
            "-keyout", directory.appendingPathComponent("ca-key.pem").path,
            "-sha256", "-days", "3650",
            "-config", configURL.path,
            "-out", directory.appendingPathComponent("ca-cert.pem").path
        ])
        try secureKey("ca-key.pem")
    }

    private func createServerCertificate(names: [String]) throws {
        let dnsNames = names.filter { !Self.isIPv4($0) }
        let ipNames = names.filter(Self.isIPv4)
        let commonName = dnsNames.first(where: { $0.hasSuffix(".local") }) ?? "localhost"
        let altNames = Self.altNamesSection(dnsNames: dnsNames, ipNames: ipNames)
        let requestConfig = """
        [req]
        prompt = no
        distinguished_name = dn
        req_extensions = server_req

        [dn]
        CN = \(commonName)
        O = Dynamic Island

        [server_req]
        subjectAltName = @alt_names

        \(altNames)
        """
        let signingConfig = """
        [server_ext]
        basicConstraints = critical,CA:FALSE
        keyUsage = critical,digitalSignature,keyEncipherment
        extendedKeyUsage = serverAuth
        subjectAltName = @alt_names

        \(altNames)
        """
        let requestConfigURL = directory.appendingPathComponent("server.cnf")
        let signingConfigURL = directory.appendingPathComponent("server-ext.cnf")
        try Data(requestConfig.utf8).write(to: requestConfigURL, options: .atomic)
        try Data(signingConfig.utf8).write(to: signingConfigURL, options: .atomic)

        let serverKey = directory.appendingPathComponent("server-key.pem")
        let request = directory.appendingPathComponent("server.csr")
        try runOpenSSL([
            "req", "-new", "-nodes", "-newkey", "rsa:2048",
            "-keyout", serverKey.path,
            "-sha256",
            "-config", requestConfigURL.path,
            "-out", request.path
        ])
        try secureKey("server-key.pem")

        let certificate = directory.appendingPathComponent("server-cert.pem")
        try runOpenSSL([
            "x509", "-req",
            "-in", request.path,
            "-CA", directory.appendingPathComponent("ca-cert.pem").path,
            "-CAkey", directory.appendingPathComponent("ca-key.pem").path,
            "-CAcreateserial",
            "-out", certificate.path,
            "-days", "397",
            "-sha256",
            "-extfile", signingConfigURL.path,
            "-extensions", "server_ext"
        ])

        let leafPEM = try String(contentsOf: certificate, encoding: .utf8)
        let caPEM = try String(contentsOf: directory.appendingPathComponent("ca-cert.pem"), encoding: .utf8)
        try Data((leafPEM + "\n" + caPEM).utf8)
            .write(to: directory.appendingPathComponent("server-chain.pem"), options: .atomic)
        try runOpenSSL([
            "x509",
            "-in", directory.appendingPathComponent("ca-cert.pem").path,
            "-outform", "DER",
            "-out", directory.appendingPathComponent("ca-cert.der").path
        ])
        try? fileManager.removeItem(at: request)
    }

    private func secureKey(_ filename: String) throws {
        try fileManager.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: directory.appendingPathComponent(filename).path
        )
    }

    private func runOpenSSL(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        process.arguments = arguments
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = Pipe()
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            throw MobileRemoteTLSError.opensslFailed(
                String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            )
        }
    }

    private static func sortedNames(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { name in
                guard !name.isEmpty else { return false }
                let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-:"))
                return name.unicodeScalars.allSatisfy(allowed.contains)
            }
            .filter { seen.insert($0).inserted }
            .sorted()
    }

    private static func altNamesSection(dnsNames: [String], ipNames: [String]) -> String {
        var lines = ["[alt_names]"]
        for (index, name) in dnsNames.enumerated() {
            lines.append("DNS.\(index + 1) = \(name)")
        }
        for (index, name) in ipNames.enumerated() {
            lines.append("IP.\(index + 1) = \(name)")
        }
        return lines.joined(separator: "\n")
    }

    private static func isIPv4(_ value: String) -> Bool {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard let number = Int(part), (0...255).contains(number) else { return false }
            return String(number) == part
        }
    }
}
