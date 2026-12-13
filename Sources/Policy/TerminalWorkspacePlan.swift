// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation

struct TerminalWorkspaceSnapshot: Codable {
    struct Split: Codable {
        let direction: SplitDirection
        let directory: String?
        let selectsSecondary: Bool
        let dividerFraction: Double?

        init(
            direction: SplitDirection, directory: String?, selectsSecondary: Bool,
            dividerFraction: Double? = nil
        ) {
            self.direction = direction
            self.directory = directory
            self.selectsSecondary = selectsSecondary
            self.dividerFraction = SplitDividerGeometry.validFraction(dividerFraction)
        }
    }

    struct Group: Codable {
        let directories: [String?]
        let selectedTab: Int
        let customTabTitles: [Int: String]?
        let splits: [Int: Split]?
        let frame: CGRect?

        init(
            directories: [String?], selectedTab: Int, customTabTitles: [Int: String] = [:],
            splits: [Int: Split] = [:], frame: CGRect? = nil
        ) {
            self.directories = directories
            self.selectedTab = selectedTab
            self.customTabTitles = customTabTitles.isEmpty ? nil : customTabTitles
            self.splits = splits.isEmpty ? nil : splits
            self.frame = frame
        }

        var directoryCandidates: Set<String> {
            Set(directories.compactMap { $0 }).union(
                directories.indices.compactMap { splits?[$0]?.directory })
        }
    }

    private enum CodingKeys: String, CodingKey {
        case version, groups, frontGroup
    }

    static let currentVersion = 2

    let version: Int
    let groups: [Group]
    let frontGroup: Int

    init(groups: [Group], frontGroup: Int = 0) {
        self.init(groupSlots: groups.map(Optional.some), frontGroup: frontGroup)
    }

    // Closing every window removes the preference. An existing record with no
    // surviving groups is not evidence that the user closed every window.
    init?(restoring data: Data?) {
        guard let data, let snapshot = try? JSONDecoder().decode(Self.self, from: data),
            !snapshot.groups.isEmpty
        else { return nil }
        self = snapshot
    }

    private init(groupSlots: [Group?], frontGroup: Int) {
        let groups = groupSlots.enumerated().compactMap {
            index, group -> (index: Int, group: Group)? in
            guard let group, !group.directories.isEmpty else { return nil }
            return (index, group)
        }
        version = Self.currentVersion
        self.groups = groups.map(\.group)
        self.frontGroup = groups.firstIndex { $0.index == frontGroup } ?? 0
    }

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        switch try fields.decode(Int.self, forKey: .version) {
        case 1:
            self.init(groups: [try Group(from: decoder)])
        case Self.currentVersion:
            let groups = try fields.decode([DecodedWorkspaceValue<Group>].self, forKey: .groups)
            let frontGroup = (try? fields.decode(Int.self, forKey: .frontGroup)) ?? 0
            self.init(groupSlots: groups.map(\.value), frontGroup: frontGroup)
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .version, in: fields, debugDescription: "Unsupported workspace version")
        }
    }

    var directoryCandidates: Set<String> {
        groups.reduce(into: Set<String>()) { $0.formUnion($1.directoryCandidates) }
    }
}

private struct DecodedWorkspaceValue<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) { value = try? Value(from: decoder) }
}

extension TerminalWorkspaceSnapshot.Split {
    private enum CodingKeys: String, CodingKey {
        case direction, directory, selectsSecondary, dividerFraction
    }

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            direction: try fields.decode(SplitDirection.self, forKey: .direction),
            directory: try? fields.decode(String.self, forKey: .directory),
            selectsSecondary: try fields.decode(Bool.self, forKey: .selectsSecondary),
            dividerFraction: try? fields.decode(Double.self, forKey: .dividerFraction))
    }
}

extension TerminalWorkspaceSnapshot.Group {
    private enum CodingKeys: String, CodingKey {
        case directories, selectedTab, customTabTitles, splits, frame
    }

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let directories = try fields.decode(
            [DecodedWorkspaceValue<String>].self, forKey: .directories
        )
        .map(\.value)
        self.init(
            directories: directories,
            selectedTab: (try? fields.decode(Int.self, forKey: .selectedTab)) ?? 0,
            customTabTitles: Self.tabEntries(
                String.self, for: .customTabTitles, in: fields,
                indices: directories.indices),
            splits: Self.tabEntries(
                TerminalWorkspaceSnapshot.Split.self, for: .splits, in: fields,
                indices: directories.indices),
            frame: try? fields.decode(CGRect.self, forKey: .frame))
    }

    private static func tabEntries<Value: Decodable>(
        _: Value.Type, for key: CodingKeys, in fields: KeyedDecodingContainer<CodingKeys>,
        indices: Range<Int>
    ) -> [Int: Value] {
        let entries =
            (try? fields.decode([String: DecodedWorkspaceValue<Value>].self, forKey: key)) ?? [:]
        return Dictionary(
            uniqueKeysWithValues: indices.compactMap { index in
                entries[String(index)]?.value.map { (index, $0) }
            })
    }
}

struct TerminalWorkspacePlan {
    struct Split {
        let direction: SplitDirection
        let launchPlan: ShellLaunchPlan
        let selectsSecondary: Bool
        let dividerFraction: Double?
    }

    struct Tab {
        let launchPlan: ShellLaunchPlan
        let customTitle: String?
        let split: Split?
    }

    struct Group {
        let tabs: [Tab]
        let selectedTab: Int
        let frame: CGRect?

        init(
            snapshot: TerminalWorkspaceSnapshot.Group, defaultPlan: ShellLaunchPlan,
            availableDirectories: Set<String>
        ) {
            func launchPlan(in directory: String?) -> ShellLaunchPlan {
                let available = directory.flatMap { availableDirectories.contains($0) ? $0 : nil }
                return defaultPlan.inheriting(available)
            }
            tabs = snapshot.directories.enumerated().map { index, directory in
                let split = snapshot.splits?[index].map { saved in
                    Split(
                        direction: saved.direction, launchPlan: launchPlan(in: saved.directory),
                        selectsSecondary: saved.selectsSecondary,
                        dividerFraction: saved.dividerFraction)
                }
                return Tab(
                    launchPlan: launchPlan(in: directory),
                    customTitle: snapshot.customTabTitles?[index], split: split)
            }
            selectedTab =
                snapshot.directories.indices.contains(snapshot.selectedTab)
                ? snapshot.selectedTab : 0
            frame = snapshot.frame
        }
    }

    let groups: [Group]
    let frontGroup: Int

    init?(
        snapshot: TerminalWorkspaceSnapshot, defaultPlan: ShellLaunchPlan,
        availableDirectories: Set<String>
    ) {
        guard !snapshot.groups.isEmpty else { return nil }
        groups = snapshot.groups.map {
            Group(
                snapshot: $0, defaultPlan: defaultPlan, availableDirectories: availableDirectories)
        }
        frontGroup = snapshot.frontGroup
    }
}
