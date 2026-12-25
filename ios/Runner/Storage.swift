import CommonCrypto
import CryptoKit
import Foundation
import SQLite3
import Security

enum Crypto {
  /// PBKDF2 with HMAC-SHA256 and a 32-byte result, as on Android.
  static func pbkdf2(password: String, salt: String, rounds: Int) throws -> String {
    guard let salt = Data(base64Encoded: salt), !salt.isEmpty, rounds > 0 else { throw CryptoError.input }
    let secret = Array(password.utf8CString), saltBytes = [UInt8](salt)
    let size = 32
    var derived = [UInt8](repeating: 0, count: size)
    let status = CCKeyDerivationPBKDF(
      CCPBKDFAlgorithm(kCCPBKDF2), secret, secret.count - 1, saltBytes, saltBytes.count,
      CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &derived, size)
    guard status == Int32(kCCSuccess) else { throw CryptoError.input }
    return Data(derived).base64EncodedString()
  }

  /// The 16-byte tag follows the ciphertext, as in Java.
  static func seal(_ data: Data, key: Data, iv: Data, aad: Data = Data()) throws -> Data {
    let box = try AES.GCM.seal(data, using: SymmetricKey(data: key), nonce: AES.GCM.Nonce(data: iv), authenticating: aad)
    return box.ciphertext + box.tag
  }

  static func open(_ data: Data, key: Data, iv: Data, aad: Data = Data()) throws -> Data {
    guard data.count >= 16 else { throw CryptoError.input }
    let box = try AES.GCM.SealedBox(
      nonce: AES.GCM.Nonce(data: iv), ciphertext: data.prefix(data.count - 16), tag: data.suffix(16))
    return try AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: aad)
  }

  static func random(_ count: Int) throws -> Data {
    var bytes = [UInt8](repeating: 0, count: count)
    guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else { throw CryptoError.input }
    return Data(bytes)
  }

  enum CryptoError: Error { case input }
}

/// 256-bit keys that never leave this device or its backups.
enum DeviceKey {
  private static func query(_ name: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "edu.faceattend.classroom",
      kSecAttrAccount as String: name,
    ]
  }

  static func load(_ name: String) throws -> Data? {
    var ask = query(name)
    ask[kSecReturnData as String] = true
    ask[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    switch SecItemCopyMatching(ask as CFDictionary, &item) {
    case errSecSuccess: return item as? Data
    case errSecItemNotFound: return nil
    case let status: throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
  }

  static func create(_ name: String) throws -> Data {
    let key = try Crypto.random(32)
    var item = query(name)
    SecItemDelete(item as CFDictionary)
    item[kSecValueData as String] = key
    item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let status = SecItemAdd(item as CFDictionary, nil)
    guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    return key
  }
}

enum Folder {
  /// Private to the app and left out of backups, because the keys are not in them either.
  static func url() throws -> URL {
    let base = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    var folder = base.appendingPathComponent("FaceAttend", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try folder.setResourceValues(values)
    return folder
  }
}

/// Encrypted key/value rows in SQLite. Used by one queue only.
final class Vault {
  private var db: OpaquePointer?
  private var secret: Data?
  private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  private static func problem(_ code: String, _ text: String) -> Notice { Notice("\(text) [\(code)]", code: "storage") }

  private static func unavailable(_ db: OpaquePointer?) -> Notice {
    if db != nil, sqlite3_errcode(db) == SQLITE_FULL {
      return problem("DB-01", "This phone is out of storage. Free some space and try again.")
    }
    return problem("DB-02", "The saved register could not be opened. Restart the phone and keep the app installed.")
  }

  private func execute(_ sql: String) throws {
    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw Self.unavailable(db) }
  }

  private func statement(_ sql: String) throws -> OpaquePointer? {
    var query: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK else { throw Self.unavailable(db) }
    return query
  }

  func prepare() throws {
    if secret != nil { return }
    if db == nil {
      let path = try Folder.url().appendingPathComponent("register.db").path
      guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK
      else {
        let error = Self.unavailable(db)
        sqlite3_close(db)
        db = nil
        throw error
      }
      try execute("CREATE TABLE IF NOT EXISTS vault (k TEXT PRIMARY KEY, iv BLOB NOT NULL, data BLOB NOT NULL)")
    }
    let count = try statement("SELECT COUNT(*) FROM vault")
    defer { sqlite3_finalize(count) }
    guard sqlite3_step(count) == SQLITE_ROW else { throw Self.unavailable(db) }
    let empty = sqlite3_column_int64(count, 0) == 0
    do {
      if let key = try DeviceKey.load("register") {
        secret = key
      } else if empty {
        secret = try DeviceKey.create("register")
      }
    } catch {
      throw Self.problem("KEY-01", "iOS could not open the device key. Unlock and restart this phone. Keep the app installed.")
    }
    if secret == nil {
      throw Self.problem("KEY-02", "The key for the saved register is missing on this phone. Keep the app installed.")
    }
  }

  private func key() throws -> Data {
    guard let secret = secret else { throw Notice("Sign in to open the register.", code: "expired") }
    return secret
  }

  private static func blob(_ row: OpaquePointer?, _ column: Int32) -> Data {
    guard let bytes = sqlite3_column_blob(row, column) else { return Data() }
    return Data(bytes: bytes, count: Int(sqlite3_column_bytes(row, column)))
  }

  func read() throws -> String {
    let key = try self.key(), rows = try statement("SELECT k,iv,data FROM vault")
    defer { sqlite3_finalize(rows) }
    var all: [String: String] = [:]
    while true {
      let step = sqlite3_step(rows)
      if step == SQLITE_DONE { break }
      guard step == SQLITE_ROW, let name = sqlite3_column_text(rows, 0) else { throw Self.unavailable(db) }
      let k = String(cString: name)
      guard let plain = try? Crypto.open(Self.blob(rows, 2), key: key, iv: Self.blob(rows, 1), aad: Data(k.utf8)) else {
        throw Self.problem("KEY-03", "A saved record could not be decrypted. Retry after unlocking this phone. Keep the app installed.")
      }
      all[k] = String(decoding: plain, as: UTF8.self)
    }
    return String(decoding: try JSONSerialization.data(withJSONObject: all), as: UTF8.self)
  }

  /// Every change is saved as a whole or not at all. A null value removes the row.
  func write(_ json: String) throws {
    let key = try self.key()
    guard let diff = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else {
      throw Self.problem("DB-05", "The change could not be read. Reopen FaceAttend and try again.")
    }
    try execute("BEGIN IMMEDIATE")
    do {
      for (k, value) in diff {
        if value is NSNull {
          let query = try statement("DELETE FROM vault WHERE k=?")
          defer { sqlite3_finalize(query) }
          sqlite3_bind_text(query, 1, k, -1, Self.transient)
          guard sqlite3_step(query) == SQLITE_DONE else { throw Self.unavailable(db) }
          continue
        }
        guard let text = value as? String else {
          throw Self.problem("DB-05", "The change could not be read. Reopen FaceAttend and try again.")
        }
        let plain = Data(text.utf8)
        if plain.count > 1_499_984 {
          throw Self.problem("DB-06", "This record is too large to save. Reduce its size and retry.")
        }
        let iv = try Crypto.random(12), box = try Crypto.seal(plain, key: key, iv: iv, aad: Data(k.utf8))
        let query = try statement("INSERT OR REPLACE INTO vault(k,iv,data) VALUES (?,?,?)")
        defer { sqlite3_finalize(query) }
        sqlite3_bind_text(query, 1, k, -1, Self.transient)
        _ = iv.withUnsafeBytes { sqlite3_bind_blob(query, 2, $0.baseAddress, Int32($0.count), Self.transient) }
        _ = box.withUnsafeBytes { sqlite3_bind_blob(query, 3, $0.baseAddress, Int32($0.count), Self.transient) }
        guard sqlite3_step(query) == SQLITE_DONE else { throw Self.unavailable(db) }
      }
      try execute("COMMIT")
    } catch {
      sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
      throw error
    }
  }

  deinit { sqlite3_close(db) }
}

/// Unsent changes, encrypted. One file per campus and teacher.
enum Outbox {
  private struct Unreadable: Error {}

  static func request(campus: String, user: String, op: String, value: String?) throws -> String? {
    let aad = Data("\(campus)\n\(user)".utf8)
    let name = Data(SHA256.hash(data: aad)).base64EncodedString()
      .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
    let file = try Folder.url().appendingPathComponent("pending-\(name).bin")
    let exists = FileManager.default.fileExists(atPath: file.path)
    switch op {
    case "draftClear":
      if exists { try FileManager.default.removeItem(at: file) }
      return nil
    case "draftRead":
      if !exists { return nil }
      let blob = try Data(contentsOf: file)
      guard blob.count >= 28, let key = try DeviceKey.load("outbox") else { throw Unreadable() }
      let plain = try Crypto.open(Data(blob.dropFirst(12)), key: key, iv: Data(blob.prefix(12)), aad: aad)
      return String(decoding: plain, as: UTF8.self)
    case "draftWrite":
      guard let value = value, value.utf8.count <= 48_000_000 else { throw Unreadable() }
      let saved = try DeviceKey.load("outbox")
      if saved == nil && exists { throw Unreadable() }
      let key = try saved ?? DeviceKey.create("outbox"), iv = try Crypto.random(12)
      try (iv + Crypto.seal(Data(value.utf8), key: key, iv: iv, aad: aad)).write(to: file, options: .atomic)
      return nil
    default:
      throw Unreadable()
    }
  }
}
