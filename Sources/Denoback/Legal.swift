import SwiftUI

/// Terms and policies of the community server. They are pages of the project's website.
enum Legal {
    /// Date of the current terms. Change it together with docs/terms.html; the server stores it on sign-up.
    static let termsVersion = "2026-12-17"

    private static let site = "https://soup-97.github.io/Denoback"
    static let terms = URL(string: "\(site)/terms.html")!
    static let privacy = URL(string: "\(site)/privacy.html")!
    static let notice = URL(string: "\(site)/legal.html")!
}

/// Small row of links to the legal pages.
struct LegalLinks: View {
    var body: some View {
        HStack(spacing: 14) {
            Link("Terms of Use", destination: Legal.terms)
            Link("Privacy Policy", destination: Legal.privacy)
            Link("Legal Notice", destination: Legal.notice)
        }
        .font(.caption)
        .tint(.secondary)
    }
}

// MARK: - Reporting

enum ReportReason: String, CaseIterable, Identifiable {
    case copyright, illegal, sexual, hateful, privacy, other

    var id: String { rawValue }
    var title: String {
        switch self {
        case .copyright: return "Uses someone’s work without permission"
        case .illegal: return "Illegal content"
        case .sexual: return "Sexual content"
        case .hateful: return "Hate, violence or harassment"
        case .privacy: return "Shows a person without consent"
        case .other: return "Something else"
        }
    }
}

struct ReportSheet: View {
    let wallpaper: RemoteWallpaper
    @ObservedObject var community: CommunityModel
    @Environment(\.dismiss) private var dismiss
    @State private var reason: ReportReason = .copyright
    @State private var details = ""
    @State private var busy = false
    @State private var sent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if sent {
                Label("Report Sent", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text("Thank you. We’ll review “\(wallpaper.title)” and remove it if it breaks the rules.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).glassButton(prominent: true)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Report Wallpaper").font(.system(size: 22, weight: .bold, design: .rounded))
                    Text("“\(wallpaper.title)” by \(wallpaper.authorName)").foregroundStyle(.secondary).lineLimit(1)
                }
                Picker("Reason", selection: $reason) {
                    ForEach(ReportReason.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                TextField("Details, e.g. a link to the original work", text: $details, axis: .vertical)
                    .lineLimit(3...6)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: details) { _, text in
                        if text.count > 1000 { details = String(text.prefix(1000)) }
                    }
                Text("The uploader doesn’t see who reported the wallpaper.")
                    .font(.caption).foregroundStyle(.secondary)
                if let error = community.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).glassButton()
                    Button("Send Report") {
                        busy = true
                        Task {
                            sent = await community.report(wallpaper, reason: reason, details: details)
                            busy = false
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .glassButton(prominent: true)
                    .disabled(busy || (reason == .other && details.trimmingCharacters(in: .whitespaces).isEmpty))
                }
            }
        }
        .padding(24)
        .frame(width: 460)
        .onAppear { community.errorMessage = nil }
    }
}
