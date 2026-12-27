//
//  WidgetAppGroup.swift
//  Tally
//
//  Resolves the App Group shared by Tally and its widget extension. Xcode and
//  paid-account builds grant the canonical group. AltStore and SideStore
//  re-sign sideloaded builds under the user's team and rename the group
//  (usually by appending ".<TEAMID>"), so the granted group is discovered at
//  runtime from ALTAppGroups (AltStore) or embedded.mobileprovision (SideStore).
//

import Foundation

enum TallyAppGroup {
    static let configuredInfoKey = "TallyAppGroupIdentifier"
    static let altStoreInfoKey = "ALTAppGroups"
    static let entitlementKey = "com.apple.security.application-groups"

    /// First usable App Group identifier this process is entitled to, or the canonical one
    /// when none is granted (callers then fail gracefully with no container).
    static let resolvedIdentifier: String = resolve()

    /// Shared container for the current process, resolved through the runtime App Group.
    static let containerURL: URL? = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: resolvedIdentifier
    )

    static func normalizedIdentifier(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              value.hasPrefix("group."),
              value.count > "group.".count,
              !value.contains("$("),
              !value.contains(" ") else {
            return nil
        }
        return value
    }

    static func configuredIdentifier(in bundle: Bundle = .main) -> String {
        let bundles = [bundle] + (containingAppBundle(for: bundle).map { [$0] } ?? [])
        for bundle in bundles {
            if let value = bundle.object(forInfoDictionaryKey: configuredInfoKey) as? String,
               let identifier = normalizedIdentifier(value) {
                return identifier
            }
        }
        return TallyWidgetConstants.appGroupIdentifier
    }

    static func altStoreGroups(from value: Any?) -> [String] {
        if let value = value as? String {
            return [value]
        }
        if let values = value as? [Any] {
            return values.compactMap { $0 as? String }
        }
        return []
    }

    /// Ordered, deduplicated candidates. The canonical group comes first, then groups derived
    /// from it (shortest first, then lexicographic), then unrelated groups. Deterministic order
    /// keeps the app and widget extension choosing the same group when both are granted several.
    static func candidateGroups(
        configured: String,
        altStoreGroups: [String],
        profileGroups: [String]
    ) -> [String] {
        let canonical = normalizedIdentifier(configured) ?? TallyWidgetConstants.appGroupIdentifier
        var all: [String] = []
        for raw in altStoreGroups + profileGroups {
            if let identifier = normalizedIdentifier(raw) {
                all.append(identifier)
            }
        }
        let derived = Set(all.filter { $0.hasPrefix(canonical + ".") })
            .sorted { lhs, rhs in
                lhs.count == rhs.count ? lhs < rhs : lhs.count < rhs.count
            }
        let others = Set(all.filter { $0 != canonical && !$0.hasPrefix(canonical + ".") }).sorted()

        var result = [canonical]
        for group in derived + others where !result.contains(group) {
            result.append(group)
        }
        return result
    }

    static func resolveIdentifier(
        configured: String,
        altStoreGroups: [String],
        profileGroups: [String],
        isEntitled: (String) -> Bool
    ) -> String {
        let candidates = candidateGroups(
            configured: configured,
            altStoreGroups: altStoreGroups,
            profileGroups: profileGroups
        )
        return candidates.first(where: isEntitled) ?? candidates[0]
    }

    static func resolve(
        bundle: Bundle = .main,
        isEntitled: (String) -> Bool = {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }
    ) -> String {
        let bundles = [bundle] + (containingAppBundle(for: bundle).map { [$0] } ?? [])
        let configured = configuredIdentifier(in: bundle)
        let altGroups = bundles.flatMap {
            altStoreGroups(from: $0.object(forInfoDictionaryKey: altStoreInfoKey))
        }
        let profileGroups = bundles.flatMap { profileAppGroups(in: $0) }
        return resolveIdentifier(
            configured: configured,
            altStoreGroups: altGroups,
            profileGroups: profileGroups,
            isEntitled: isEntitled
        )
    }

    /// Widget extensions live at App.app/PlugIns/Widget.appex. Reading the containing app's
    /// Info.plist and provisioning profile covers sideloaders that only patch the app bundle.
    static func containingAppBundle(for bundle: Bundle) -> Bundle? {
        guard bundle.bundleURL.pathExtension == "appex" else { return nil }
        let appURL = bundle.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        guard appURL.pathExtension == "app",
              let appBundle = Bundle(url: appURL),
              appBundle != bundle else {
            return nil
        }
        return appBundle
    }

    static func profileAppGroups(in bundle: Bundle) -> [String] {
        let url = bundle.bundleURL.appendingPathComponent("embedded.mobileprovision", isDirectory: false)
        guard let data = try? Data(contentsOf: url) else { return [] }
        return profileAppGroups(from: data)
    }

    /// A provisioning profile is a CMS blob with an XML plist payload. Slice out the plist
    /// and read only the App Group entitlement.
    static func profileAppGroups(from data: Data) -> [String] {
        guard let start = data.range(of: Data("<plist".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              start.lowerBound < end.upperBound,
              let plist = try? PropertyListSerialization.propertyList(
                  from: data.subdata(in: start.lowerBound..<end.upperBound),
                  options: [],
                  format: nil
              ) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements[entitlementKey] as? [String] else {
            return []
        }
        var valid: [String] = []
        for group in groups {
            if let identifier = normalizedIdentifier(group) {
                valid.append(identifier)
            }
        }
        return valid
    }
}
