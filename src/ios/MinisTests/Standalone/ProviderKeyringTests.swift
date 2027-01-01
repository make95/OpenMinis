#!/usr/bin/env swift
// [batch17-A] Multiple API keys per provider instance.
//
// The keyring splits in two: metadata (id / label / createdAt / which key
// is in use) in UserDefaults, secrets in the Keychain under the instance's
// existing service, one account per key. The migrated legacy key keeps
// the historic account `api-key` (id `default`), so migration writes only
// metadata and cannot lose the key; `loadAPIKey(instanceId:)` returns the
// key in use, so every existing chat/voice caller switches with it.
//
// This file ports the pure `ProviderKeyring` value type verbatim and pins
// the storage wiring in the shipping sources (the Keychain itself is not
// reachable from a standalone script).
//
// Run: swift ProviderKeyringTests.swift
import Foundation

var failures = 0
func check(_ label: String, _ cond: Bool) {
    print(cond ? "  ✅ \(label)" : "  ❌ \(label)")
    if !cond { failures += 1 }
}

func source(_ rel: String) -> String {
    let here = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return (try? String(contentsOf: here.appendingPathComponent(rel), encoding: .utf8)) ?? ""
}

func codeOnly(_ src: String) -> String {
    src.components(separatedBy: "\n")
        .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        .joined(separator: "\n")
}

// MARK: - Ported verbatim from Providers/ProviderConfigStore.swift

struct ProviderKeyring: Codable, Equatable {
    struct Item: Codable, Equatable {
        var id: String
        var label: String
        var createdAt: Date
    }

    static let defaultKeyId = "default"

    var items: [Item] = []
    var activeKeyId: String?

    var activeItem: Item? {
        items.first(where: { $0.id == activeKeyId }) ?? items.first
    }

    static func account(forKeyId keyId: String) -> String {
        keyId == defaultKeyId ? "api-key" : "api-key#\(keyId)"
    }

    @discardableResult
    mutating func normalize() -> Bool {
        let repaired = activeItem?.id
        guard repaired != activeKeyId else { return false }
        activeKeyId = repaired
        return true
    }

    mutating func add(_ item: Item, makeActive: Bool) {
        items.append(item)
        if makeActive || activeItem == nil {
            activeKeyId = item.id
        }
    }

    @discardableResult
    mutating func remove(id: String) -> Bool {
        let wasActive = activeItem?.id == id
        items.removeAll(where: { $0.id == id })
        if wasActive {
            activeKeyId = items.first?.id
        }
        return wasActive
    }

    mutating func rename(id: String, label: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].label = label
    }

    static func maskedTail(secret: String?) -> String {
        guard let secret, secret.count > 4 else { return "••••" }
        return "••••" + String(secret.suffix(4))
    }
}

func item(_ id: String, _ label: String) -> ProviderKeyring.Item {
    ProviderKeyring.Item(id: id, label: label, createdAt: Date(timeIntervalSince1970: 0))
}

print("▶️  1. accounts: the migrated key keeps the legacy account")
check("default -> api-key", ProviderKeyring.account(forKeyId: "default") == "api-key")
check("added key -> api-key#<id>", ProviderKeyring.account(forKeyId: "ABC") == "api-key#ABC")

print("\n▶️  2. add / switch")
var ring = ProviderKeyring(items: [item("default", "Default")], activeKeyId: "default")
ring.add(item("k2", "Work"), makeActive: false)
check("adding without makeActive keeps the key in use", ring.activeItem?.id == "default")
check("order preserved", ring.items.map(\.id) == ["default", "k2"])
ring.add(item("k3", "Backup"), makeActive: true)
check("makeActive switches", ring.activeItem?.id == "k3")
var empty = ProviderKeyring()
empty.add(item("k1", "First"), makeActive: false)
check("first key becomes active even without makeActive", empty.activeItem?.id == "k1")

print("\n▶️  3. delete")
check("deleting a non-active key reports wasActive=false", ring.remove(id: "k2") == false)
check("... and keeps the key in use", ring.activeItem?.id == "k3")
check("deleting the active key reports wasActive=true", ring.remove(id: "k3") == true)
check("... and falls back to the first remaining key", ring.activeItem?.id == "default")
check("deleting the last key empties the ring", ring.remove(id: "default") && ring.items.isEmpty && ring.activeKeyId == nil)

print("\n▶️  4. rename / normalize / masked tail")
var ring2 = ProviderKeyring(items: [item("default", "Default"), item("k2", "Work")], activeKeyId: "gone")
check("stale selection falls back to first", ring2.activeItem?.id == "default")
check("normalize repairs and reports the change", ring2.normalize() && ring2.activeKeyId == "default")
check("normalize is then a no-op", ring2.normalize() == false)
ring2.rename(id: "k2", label: "Personal")
check("rename sticks", ring2.items.last?.label == "Personal")
check("tail shows last 4", ProviderKeyring.maskedTail(secret: "sk-1234567890") == "••••7890")
check("short secret shows no tail", ProviderKeyring.maskedTail(secret: "abcd") == "••••")
check("missing secret shows no tail", ProviderKeyring.maskedTail(secret: nil) == "••••")

print("\n▶️  5. metadata round-trips through JSON (the UserDefaults payload)")
do {
    let data = try JSONEncoder().encode(ring2)
    let back = try JSONDecoder().decode(ProviderKeyring.self, from: data)
    check("round-trip equal", back == ring2)
    check("payload carries no secret-shaped field",
          !(String(data: data, encoding: .utf8) ?? "").contains("secret"))
} catch {
    check("round-trip equal", false)
}

print("\n▶️  6. shipping wiring (source guards)")
let store = codeOnly(source("Providers/ProviderConfigStore.swift"))
let detail = codeOnly(source("Views/Providers/ProviderInstanceDetailView.swift"))
guard !store.isEmpty, !detail.isEmpty else {
    print("  ⏭  sources not readable from \(#filePath)")
    exit(failures == 0 ? 0 : 1)
}
check("metadata lives in UserDefaults providerKeyring.<instanceId>",
      store.contains("\"providerKeyring.\\(instanceId)\""))
check("secrets stay under the existing per-instance service",
      store.contains("\"com.openminis.app.provider.\\(instanceId)\""))
check("lazy migration creates the Default entry without copying the secret",
      store.contains("keyring migrated legacy key")
      && store.contains("id: ProviderKeyring.defaultKeyId"))
check("loadAPIKey returns the key in use",
      store.contains("let resolved = resolveKeyring(instanceId: instanceId, caller: caller)")
      && store.contains("ProviderKeyring.account(forKeyId: active.id)"))
check("saveAPIKey overwrites the key in use (legacy callers unchanged)",
      store.contains("if let ring = keyring(instanceId: instanceId, caller: caller), let active = ring.activeItem"))
check("deleteAPIKey(instanceId:) clears every key, not just the active one",
      store.contains("for item in ring.items {\n                accounts.insert(ProviderKeyring.account(forKeyId: item.id))"))
check("switching notifies auth change (caches + authRevision)",
      store.contains("keyring setActive") && store.contains("notifyAuthChanged(instanceId: instanceId)"))
check("detail lists keys and switches on tap",
      detail.contains("ForEach(keyEntries)")
      && detail.contains("ProviderKeychainHelper.setActiveAPIKey(keyId: entry.id, instanceId: instance.id)"))
check("detail adds through the keyring API",
      detail.contains("ProviderKeychainHelper.addAPIKey(label: label, secret: secret,"))
check("detail deletes one key through the keyring API",
      detail.contains("ProviderKeychainHelper.deleteAPIKey(keyId: entry.id, instanceId: instanceId)"))
check("no secret is written to UserDefaults by the keyring code",
      !store.contains("UserDefaults.standard.set(secret")
      && !store.contains("UserDefaults.standard.set(key,")
      && !store.contains("UserDefaults.standard.set(trimmedSecret"))

print(failures == 0 ? "\n🎉 ProviderKeyringTests passed" : "\n💥 \(failures) failed")
exit(failures == 0 ? 0 : 1)
