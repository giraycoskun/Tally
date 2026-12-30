//
//  SettingsView.swift
//  Tally
//

import SwiftUI
import SwiftData
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var inbox: NotificationInbox
    @Query private var habits: [Habit]
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("selectedTheme") private var selectedThemeRaw: String = ThemeColor.purple.rawValue
    @AppStorage("daySwitchHour") private var daySwitchHour: Int = 0
    @State private var showingResetAlert = false
    @State private var exportItem: ExportItem?
    @State private var exportError: String?
    @State private var showingExportError = false
    @State private var showingImportPicker = false
    @State private var showingImportConfirm = false
    @State private var importError: String?
    @State private var showingImportError = false
    @State private var pendingImport: ExportData?
    @ObservedObject private var sync = SyncService.shared
    @State private var syncSheetMode: SyncSheetMode?
    @State private var syncCodeAlert: String?
    @State private var showingReplaceSyncAlert = false
    @State private var showingDisconnectErrorAlert = false
    @State private var disconnectErrorMessage: String?

    private var selectedTheme: ThemeColor {
        ThemeColor(rawValue: selectedThemeRaw) ?? .purple
    }

    private var resetAlertMessage: String {
        if sync.account == nil {
            return "This will permanently delete all habits and their history. This action cannot be undone."
        }
        return "This will permanently delete all habits and their history. Sync is connected, so this reset also deletes them from your account and other devices on the next sync. This action cannot be undone."
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.surfaceBackground
                    .ignoresSafeArea()

                Form {
                    appearanceSection
                    dayBoundarySection
                    notificationsSection
                    dataSection
                    aboutSection
                    syncSection
                    feedbackSection
                    resetSection
                }
                .scrollContentBackground(.hidden)
                .modifier(SettingsSyncPresentation(
                    sync: sync,
                    syncCodeAlert: $syncCodeAlert,
                    showingReplaceSyncAlert: $showingReplaceSyncAlert,
                    showingDisconnectErrorAlert: $showingDisconnectErrorAlert,
                    disconnectErrorMessage: $disconnectErrorMessage,
                    syncSheetMode: $syncSheetMode
                ))
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(selectedTheme.darkColor, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .alert("Reset All Data?", isPresented: $showingResetAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Reset", role: .destructive) {
                    SyncStateStore.shared.recordHabitDeletions(habits)
                    habits.forEach { modelContext.delete($0) }
                    try? modelContext.save()
                    NotificationService.shared.resetAllNotifications()
                    ExportService.shared.removeAllExportFiles()
                    WidgetSnapshotPublisher.publish(context: modelContext)
                }
            } message: {
                Text(resetAlertMessage)
            }
            .sheet(item: $exportItem, onDismiss: {
                ExportService.shared.removeAllExportFiles()
            }) { item in
                ShareSheet(activityItems: [item.url]) {
                    ExportService.shared.removeExportFile(at: item.url)
                }
            }
            .alert("Export Failed", isPresented: $showingExportError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(exportError ?? "An unknown error occurred.")
            }
            .alert("Import Data?", isPresented: $showingImportConfirm) {
                Button("Cancel", role: .cancel) {
                    pendingImport = nil
                }
                Button("Import", role: .destructive) {
                    applyPendingImport()
                }
            } message: {
                Text("Importing will merge habits and notification history, restore preferences, and update existing items with the same ID.")
            }
            .alert("Import Failed", isPresented: $showingImportError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importError ?? "An unknown error occurred.")
            }
            .fileImporter(
                isPresented: $showingImportPicker,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    do {
                        let data = try Data(contentsOf: url)
                        let exportData = try ExportService.shared.decodeFromJSON(data: data)
                        pendingImport = exportData
                        showingImportConfirm = true
                    } catch {
                        importError = error.localizedDescription
                        showingImportError = true
                    }
                case .failure(let error):
                    importError = error.localizedDescription
                    showingImportError = true
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func applyPendingImport() {
        guard let pendingImport else { return }
        let updatedHabits = ExportService.shared.applyImport(pendingImport, to: habits, context: modelContext)
        self.pendingImport = nil
        WidgetSnapshotPublisher.publish(context: modelContext)
        Task {
            await NotificationService.shared.restoreRemindersAfterImport(for: updatedHabits)
        }
    }

    private var appearanceSection: some View {
        Section("Appearance") {
            VStack(alignment: .leading, spacing: 12) {
                Text("Theme Color")
                    .font(.subheadline)
                    .foregroundColor(.secondary)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 50))], spacing: 12) {
                    ForEach(ThemeColor.allCases) { theme in
                        ZStack {
                            Circle()
                                .fill(theme.previewColor)
                                .frame(width: 44, height: 44)

                            if selectedTheme == theme {
                                Image(systemName: "checkmark")
                                    .font(.headline)
                                    .foregroundColor(.white)
                            }
                        }
                        .contentShape(Circle())
                        .onTapGesture {
                            selectedThemeRaw = theme.rawValue
                        }
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }

    private var dayBoundarySection: some View {
        Section {
            Picker("Day Starts At", selection: $daySwitchHour) {
                Text("Midnight (12:00 AM)").tag(0)
                Text("1:00 AM").tag(1)
                Text("2:00 AM").tag(2)
                Text("3:00 AM").tag(3)
                Text("4:00 AM").tag(4)
                Text("5:00 AM").tag(5)
                Text("6:00 AM").tag(6)
            }

        } header: {
            Text("Day Boundary")
        } footer: {
            Text("Set when a new day begins. Useful if you're a night owl—completing habits after midnight will count for the previous day.")
        }
    }

    private var notificationsSection: some View {
        Section("Notifications") {
            Toggle("Enable Reminders", isOn: $notificationsEnabled)
                .onChange(of: notificationsEnabled) { _, newValue in
                    if newValue {
                        Task {
                            await NotificationService.shared.requestPermission()
                            NotificationService.shared.scheduleSmartReminders(for: habits)
                        }
                    } else {
                        NotificationService.shared.cancelAllReminders()
                    }
                }

            Button {
                router.openNotifications()
            } label: {
                HStack {
                    Label("Notification History", systemImage: "bell.badge")
                    Spacer()
                    if inbox.unreadCount > 0 {
                        Text("\(inbox.unreadCount) new")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(selectedTheme.primaryColor)
                            .clipShape(Capsule())
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                }
            }
            .accessibilityIdentifier("notificationHistoryButton")
        }
    }

    private var syncSection: some View {
        Section("Sync") {
            if let account = sync.account {
                HStack {
                    Text("Status")
                    Spacer()
                    Text("Connected")
                        .foregroundColor(.green)
                        .accessibilityIdentifier("syncConnectedLabel")
                }
                HStack {
                    Text("Username")
                    Spacer()
                    Text(account.username)
                        .foregroundColor(.secondary)
                        .accessibilityIdentifier("syncUsernameLabel")
                }
                HStack {
                    Text("Server")
                    Spacer()
                    Text(account.serverURL)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                HStack {
                    Text("Last Synced")
                    Spacer()
                    Text(sync.lastSyncedAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Never")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .accessibilityIdentifier("syncLastSyncedLabel")
                }
                if let statusMessage = sync.statusMessage {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .accessibilityIdentifier("syncStatusMessage")
                }
                Button {
                    Task { await sync.syncNow(context: modelContext) }
                } label: {
                    Label(sync.isSyncing ? "Syncing…" : "Sync Now", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(sync.isSyncing)
                .accessibilityIdentifier("syncNowButton")

                if sync.requiresAccountReplacement {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Sync paused", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.orange)
                        Text("This device's local data belongs to a different sync account. Sync is paused so the two accounts do not mix. Export local data first if you want to keep it.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                        Button("Replace Local Data with Account Data", role: .destructive) {
                            showingReplaceSyncAlert = true
                        }
                        .accessibilityIdentifier("syncReplaceButton")
                    }
                    .padding(.vertical, 4)
                }
                if let errorMessage = sync.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundColor(.red)
                        .accessibilityIdentifier("syncErrorMessage")
                }
                Text("Habits and completion history sync to your Tally server. Theme, day boundary, reminder preferences and notification permission stay on this device. Manual export/import remains available below.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                Button(role: .destructive) {
                    Task {
                        do {
                            try await sync.disconnect()
                        } catch {
                            disconnectErrorMessage = error.localizedDescription
                            showingDisconnectErrorAlert = true
                        }
                    }
                } label: {
                    Label("Disconnect This Device", systemImage: "link.badge.minus")
                }
                .accessibilityIdentifier("syncDisconnectButton")
            } else {
                Text("Tally works locally without an account. Sign in to sync habits and history with your Tally server. Theme, reminder preferences and notification permissions stay on this device.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                Button {
                    syncSheetMode = .create
                } label: {
                    Label("Create Sync Account", systemImage: "person.crop.circle.badge.plus")
                }
                .accessibilityIdentifier("createSyncAccountButton")
                Button {
                    syncSheetMode = .signIn
                } label: {
                    Label("Sign In to Sync Account", systemImage: "person.crop.circle")
                }
                .accessibilityIdentifier("signInSyncAccountButton")
                if let errorMessage = sync.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundColor(.red)
                        .accessibilityIdentifier("syncErrorMessage")
                }
            }
        }
    }

    private var dataSection: some View {
        Section("Data") {
            Button {
                do {
                    WidgetSnapshotPublisher.reconcilePendingToggles(context: modelContext)
                    let descriptor = FetchDescriptor<Habit>(
                        sortBy: [SortDescriptor(\Habit.sortOrder), SortDescriptor(\Habit.createdAt)]
                    )
                    let currentHabits = (try? modelContext.fetch(descriptor)) ?? habits
                    let url = try ExportService.shared.generateExportURL(habits: currentHabits)
                    exportItem = ExportItem(url: url)
                } catch {
                    exportError = error.localizedDescription
                    showingExportError = true
                }
            } label: {
                Label("Export as JSON", systemImage: "square.and.arrow.up")
            }

            Button {
                showingImportPicker = true
            } label: {
                Label("Import from JSON", systemImage: "square.and.arrow.down")
            }
        }
    }

    private var aboutSection: some View {
        Section("About") {
            HStack {
                Text("Version")
                Spacer()
                Text(AppVersion.version)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }

            HStack {
                Text("Habits")
                Spacer()
                Text("\(habits.count)")
                    .foregroundColor(.secondary)
            }

            HStack {
                Text("Total Entries")
                Spacer()
                Text("\(habits.flatMap { $0.entries }.count)")
                    .foregroundColor(.secondary)
            }
        }
    }

    private var feedbackSection: some View {
        Section("Feedback") {
            Link(destination: URL(string: "mailto:feedback@tally.app")!) {
                Label("Send Feedback", systemImage: "envelope")
            }

            Link(destination: URL(string: "https://apps.apple.com/app/tally")!) {
                Label("Rate on App Store", systemImage: "star")
            }
        }
    }

    private var resetSection: some View {
        Section {
            Button(role: .destructive) {
                showingResetAlert = true
            } label: {
                Label("Reset All Data", systemImage: "trash")
            }
            .accessibilityIdentifier("resetAllDataButton")
        }
    }
}

struct SettingsSyncPresentation: ViewModifier {
    @ObservedObject var sync: SyncService
    @Binding var syncCodeAlert: String?
    @Binding var showingReplaceSyncAlert: Bool
    @Binding var showingDisconnectErrorAlert: Bool
    @Binding var disconnectErrorMessage: String?
    @Binding var syncSheetMode: SyncSheetMode?
    @Environment(\.modelContext) private var modelContext

    private var syncCodeAlertBinding: Binding<Bool> {
        Binding(
            get: { syncCodeAlert != nil },
            set: { presented in
                if !presented {
                    syncCodeAlert = nil
                }
            }
        )
    }

    func body(content: Content) -> some View {
        content
            .alert("Save Your Sync Code", isPresented: syncCodeAlertBinding) {
                Button("Copy") {
                    if let syncCodeAlert {
                        UIPasteboard.general.string = syncCodeAlert
                    }
                }
                Button("Done", role: .cancel) {}
            } message: {
                Text("You will need this code to sign in on another device. It is shown once and cannot be viewed again.\n\n\(syncCodeAlert ?? "")")
            }
            .alert("Replace Local Data?", isPresented: $showingReplaceSyncAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Replace Local Data", role: .destructive) {
                    Task { await sync.replaceLocalDataWithAccount(context: modelContext) }
                }
            } message: {
                Text("This deletes all habits and history on this device and replaces them with the signed-in sync account's data. Export local data first if you need a copy. Theme, day boundary, reminder preferences and permissions stay on this device.")
            }
            .alert("Could Not Disconnect", isPresented: $showingDisconnectErrorAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Disconnect Locally", role: .destructive) {
                    Task { try? await sync.disconnect(forceLocal: true) }
                }
            } message: {
                Text(disconnectErrorMessage ?? "Could not revoke this session on the sync server.")
            }
            .sheet(item: $syncSheetMode) { mode in
                SyncAccountSheet(mode: mode) { code in
                    if let code {
                        syncCodeAlert = code
                    }
                }
            }
    }
}

enum SyncSheetMode: String, Identifiable {
    case create
    case signIn

    var id: String { rawValue }
}

struct SyncAccountSheet: View {
    let mode: SyncSheetMode
    let onFinished: (String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @ObservedObject private var sync = SyncService.shared
    @State private var serverURL = ""
    @State private var username = ""
    @State private var syncCode = ""
    @State private var errorMessage: String?
    @State private var isSubmitting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://tally.example.com", text: $serverURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("syncServerURLField")
                    TextField("username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("syncUsernameField")
                    if mode == .signIn {
                        TextField("TALLY-XXXX-...", text: $syncCode)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("syncCodeField")
                    }
                } header: {
                    Text(mode == .create ? "Create Sync Account" : "Sign In")
                } footer: {
                    Text(mode == .create
                         ? "The server returns a high-entropy sync code once. Save it to sign in on other devices."
                         : "Use the username and sync code created on your other Tally device.")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundColor(.red)
                            .accessibilityIdentifier("syncFormError")
                    }
                }

                Section {
                    Button {
                        submit()
                    } label: {
                        HStack {
                            Spacer()
                            if isSubmitting {
                                ProgressView()
                            }
                            Text(isSubmitting ? "Connecting…" : (mode == .create ? "Create Account" : "Sign In"))
                            Spacer()
                        }
                    }
                    .disabled(isSubmitting || serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (mode == .signIn && syncCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    .accessibilityIdentifier("syncSubmitButton")
                }
            }
            .navigationTitle(mode == .create ? "Create Sync Account" : "Sign In to Sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                if serverURL.isEmpty {
                    serverURL = sync.lastServerURL
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func submit() {
        errorMessage = nil
        isSubmitting = true
        Task {
            do {
                if mode == .create {
                    let code = try await sync.createAccount(username: username, serverURL: serverURL, context: modelContext)
                    isSubmitting = false
                    dismiss()
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    onFinished(code)
                } else {
                    try await sync.signIn(username: username, syncCode: syncCode, serverURL: serverURL, context: modelContext)
                    isSubmitting = false
                    onFinished(nil)
                    dismiss()
                }
            } catch {
                errorMessage = error.localizedDescription
                isSubmitting = false
            }
        }
    }
}

struct ExportItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]
    var onComplete: (() -> Void)? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in
            onComplete?()
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

#Preview {
    SettingsView()
        .environmentObject(AppRouter())
        .environmentObject(NotificationInbox())
        .modelContainer(for: [Habit.self, HabitEntry.self], inMemory: true)
}
