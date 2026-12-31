import SwiftUI
import UIKit

@main
struct Yigitzra1nApp: App {
    @StateObject private var state = AppState()
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: Int = 0

    init() {
        let bgColor = UIColor(red: 0.03, green: 0.03, blue: 0.038, alpha: 1.0)
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = bgColor
        tabAppearance.shadowColor = UIColor.white.withAlphaComponent(0.08)
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = bgColor
        navAppearance.shadowColor = .clear
        navAppearance.titleTextAttributes = [.foregroundColor: UIColor.white]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
    }

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 0) {
                topActionBanner

                TabView(selection: $selectedTab) {
                    FeaturesView()
                        .tabItem {
                            Label("Features", systemImage: "slider.horizontal.3")
                        }
                        .tag(0)

                    WallpapersView()
                        .tabItem {
                            Label("Wallpapers", systemImage: "photo.stack")
                        }
                        .tag(1)

                    DeviceView()
                        .tabItem {
                            Label("Device", systemImage: "cpu")
                        }
                        .tag(2)

                    UpdatesView()
                        .tabItem {
                            Label("Updates", systemImage: "arrow.down.circle")
                        }
                        .badge(state.pendingOtaPatches.count)
                        .tag(3)

                    MessagesView()
                        .tabItem {
                            Label("Messages", systemImage: "bubble.left.and.bubble.right")
                        }
                        .badge(state.unreadMessagesCount)
                        .tag(4)
                }
            }
            .background(YGTheme.bg)
            .tint(YGTheme.primary)
            .preferredColorScheme(.dark)
            .environmentObject(state)
            .onAppear {
                state.refreshStatus(force: true)
                state.checkBroadcastNotifications()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    state.checkForAutoUpdate(force: true)
                }
            }
            .onChange(of: selectedTab) { tab in
                state.isOnMessagesTab = (tab == 4)
                if tab == 4 {
                    state.latestUnreadReply = nil
                }
            }
            .onChange(of: state.shouldOpenMessagesTab) { shouldOpen in
                if shouldOpen {
                    selectedTab = 4
                    state.shouldOpenMessagesTab = false
                }
            }
            .onChange(of: state.status?.deviceClientId) { cid in
                if let cid = cid, !cid.isEmpty {
                    state.checkBroadcastNotifications()
                    if selectedTab != 4 {
                        state.checkUnreadMessages()
                    }
                }
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active {
                    state.refreshStatus(force: false)
                    state.checkForAutoUpdate(force: false)
                    state.checkBroadcastNotifications()
                    if selectedTab != 4 {
                        state.checkUnreadMessages()
                    }
                }
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                    if Task.isCancelled { break }
                    await MainActor.run {
                        if scenePhase == .active {
                            state.checkBroadcastNotifications()
                            if selectedTab != 4 {
                                state.checkUnreadMessages()
                            }
                        }
                    }
                }
            }
            .alert("Update Installed", isPresented: $state.showRestartAlert) {
                Button("Restart Now") {
                    YGHaptics.impact(.medium)
                    state.restartAppNow()
                }
                Button("Later", role: .cancel) {}
            } message: {
                Text("yigitzra1n \(state.pendingRestartVersion ?? "") has been installed. Restart the app now to apply the update?")
            }
        }
    }

    @ViewBuilder
    private var topActionBanner: some View {
        if let note = state.activeBroadcastNotification {
            noticeBanner(note)
        } else if let reply = state.latestUnreadReply, selectedTab != 4 {
            bannerStrip(
                icon: "bubble.left.and.bubble.right.fill",
                tint: YGTheme.accent,
                title: "New message from Yigit",
                subtitle: reply.text.trimmingCharacters(in: .whitespacesAndNewlines),
                buttonTitle: "Open",
                isBusy: false
            ) {
                YGHaptics.impact(.light)
                state.latestUnreadReply = nil
                selectedTab = 4
            }
        } else if let pending = state.pendingRestartVersion {
            bannerStrip(
                icon: "arrow.triangle.2.circlepath.circle.fill",
                tint: YGTheme.accent,
                title: "App update ready (\(pending))",
                subtitle: "Restart yigitzra1n before applying OTA patches.",
                buttonTitle: "Restart",
                isBusy: false
            ) {
                YGHaptics.impact(.medium)
                state.restartAppNow()
            }
        } else if state.otaNeedsRespring {
            bannerStrip(
                icon: "checkmark.circle.fill",
                tint: YGTheme.accent,
                title: "Patches applied",
                subtitle: "Respring to finish applying system changes.",
                buttonTitle: "Respring",
                isBusy: false
            ) {
                YGHaptics.impact(.medium)
                state.otaNeedsRespring = false
                state.triggerRespring(withBackboard: false)
            }
        } else if state.status != nil, !state.isLoading, !state.pendingOtaPatches.isEmpty, state.otaZipAsset != nil, !state.hasPendingAppUpdate {
            bannerStrip(
                icon: "arrow.down.circle.fill",
                tint: YGTheme.accent,
                title: "\(state.pendingOtaPatches.count) patch update(s) ready",
                subtitle: state.isApplyingOta ? (state.otaStatusText ?? "Applying patches...") : "Install all latest system patches on-device.",
                buttonTitle: "Install",
                isBusy: state.isApplyingOta
            ) {
                YGHaptics.impact(.medium)
                state.applyOtaPatch(patchId: "all")
            }
        }
    }

    private func noticeBanner(_ note: BroadcastNotification) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(YGTheme.blue)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                if !note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(note.title)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(YGTheme.primary)
                }
                Text(note.body)
                    .font(.caption)
                    .foregroundColor(YGTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            Button {
                YGHaptics.impact(.light)
                state.dismissBroadcastNotification(note)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundColor(YGTheme.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss notice")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(YGTheme.cardElevated)
        .overlay(Rectangle().frame(height: 0.5).foregroundColor(YGTheme.border), alignment: .bottom)
    }

    private func bannerStrip(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        buttonTitle: String,
        isBusy: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(YGTheme.primary)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundColor(YGTheme.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 6)
            if isBusy {
                ProgressView()
                    .tint(YGTheme.primary)
            } else {
                Button(buttonTitle, action: action)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(YGTheme.primary)
                    .cornerRadius(8)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(YGTheme.cardElevated)
        .overlay(Rectangle().frame(height: 0.5).foregroundColor(YGTheme.border), alignment: .bottom)
    }
}
