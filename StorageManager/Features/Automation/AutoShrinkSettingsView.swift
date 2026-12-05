import SwiftUI

/// Turn Overnight Shrink on and choose which videos it shrinks.
struct AutoShrinkSettingsView: View {
    @Environment(AutoShrinkService.self) private var autoShrink
    @Environment(LibraryScanner.self) private var scanner
    @State private var rule = AutoShrinkRule()
    @State private var loaded = false

    private let sizeOptions = [0, 100, 500, 1024, 2048, 5120]
    private let ageOptions = [0, 7, 30, 90, 180, 365]

    var body: some View {
        Form {
            Section {
                Toggle("Shrink Overnight", isOn: $rule.isEnabled)
            } footer: {
                Text("While your iPhone is charging, usually at night, Offload saves smaller copies of matching videos in Photos. The originals stay until you tap Free on the Storage tab, because iOS asks you to confirm deletions.")
            }

            Section {
                Picker("Larger than", selection: $rule.minimumSizeMB) {
                    ForEach(sizeOptions, id: \.self) { mb in
                        Text(mb == 0 ? "Any size" : mb >= 1024 ? "\(mb / 1024) GB" : "\(mb) MB").tag(mb)
                    }
                }
                Picker("Older than", selection: $rule.olderThanDays) {
                    ForEach(ageOptions, id: \.self) { days in
                        Text(days == 0 ? "Any age" : "\(days) days").tag(days)
                    }
                }
                Toggle("Skip favorites", isOn: $rule.skipFavorites)
            } header: {
                Text("Which Videos")
            } footer: {
                Text("Already shrunk copies, slow-motion, Cinematic and iCloud-only videos are skipped, as are videos too small to be worth it.")
            }
            .disabled(!rule.isEnabled)

            Section {
                Picker("Quality", selection: $rule.preset) {
                    ForEach(ShrinkPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
            } footer: {
                Text(rule.preset.detail)
            }
            .disabled(!rule.isEnabled)

            if rule.isEnabled {
                Section {
                    let plan = rule.plan(scanner.videos, copyPresets: [:], excluding: [])
                    let saving = ShrinkPlan(videos: plan, preset: rule.preset).savedBytes
                    Text(plan.isEmpty
                         ? "No videos on this iPhone match right now."
                         : "\(plan.count) video\(plan.count == 1 ? "" : "s") match now, saving about \(ByteFormatting.string(saving)).")
                        .foregroundStyle(.secondary)
                }
            }

            if let message = autoShrink.lastRunMessage, let lastRun = autoShrink.lastRun {
                Section("Last Run") {
                    LabeledContent(lastRun.formatted(date: .abbreviated, time: .shortened), value: message)
                }
            }
        }
        .navigationTitle("Overnight Shrink")
        .onAppear {
            guard !loaded else { return }
            rule = autoShrink.rule
            loaded = true
        }
        .onChange(of: rule) { _, new in
            guard loaded, new != autoShrink.rule else { return }
            autoShrink.save(new)
        }
    }
}
