import AppKit
import CoreGraphics
import PlanCore
import SwiftUI
import UniformTypeIdentifiers

@main
struct PlanSettings: App {
    var body: some Scene {
        Window("Plan Revision Compare", id: "settings") {
            ReportSettings()
        }
        .windowResizability(.contentSize)
    }
}

private struct ReportSettings: View {
    @State private var draft = ReportOptions()
    @State private var saved = ReportOptions()
    @State private var message = ""
    @State private var hasError = false
    @State private var logo: CGImage?
    @State private var choosingLogo = false
    @State private var repairFiles = [String]()
    @State private var logoError: String?
    private let settings = ReportSettingsStore.current

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                Text("PDF Report")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Choose the views for the next Finder export.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 8) {
                Toggle("Overview", isOn: $draft.overview)
                Toggle("Overlay", isOn: $draft.overlay)
                Toggle("Detail Views (Before and After)", isOn: $draft.excerpts)
                Toggle("Differences Only", isOn: $draft.differencesOnly)
                Toggle("Full Sheets Side by Side", isOn: $draft.fullSheets)
                Toggle("Unmatched or Unaligned Sheets", isOn: $draft.exceptionSheets)
                    .help("Show sheets with no clear match or reliable alignment.")
                Divider().padding(.vertical, 1)
                Toggle("Show Unchanged Sheets", isOn: $draft.includeUnchanged)
                    .help("Applies to Overlay and Full Sheets.")
                    .disabled(!draft.overlay && !draft.fullSheets)
                Toggle("Ignore PDF text", isOn: $draft.ignorePDFText)
                Text("Geometry review only. Dimensions, legends, safety notes and revisions may be omitted. Scanned and outlined letters are compared.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Save marked-up copy of After or File B", isOn: $draft.exportMarkupCopy)
                    .help("Add PDF comments for mapped findings. Check the notes file for skipped sheets.")
                Toggle("Export findings CSV", isOn: $draft.exportFindingsCSV)
                    .help("Save an editable findings list beside the PDF report.")
                if !draft.hasViews {
                    Text("Enable at least one view to export a report from Finder.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            .toggleStyle(.checkbox)

            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("Report Branding (Optional)").fontWeight(.semibold)
                HStack(spacing: 10) {
                    if let logo {
                        Image(logo, scale: 1, label: Text("Logo preview"))
                            .resizable()
                            .scaledToFit()
                            .frame(width: 76, height: 34)
                            .padding(3)
                            .background(.white)
                            .border(.secondary.opacity(0.35))
                    }
                    Button(logo == nil ? "Choose Logo…" : "Replace Logo…") { choosingLogo = true }
                    if logo != nil {
                        Button("Remove Logo", action: removeLogo)
                    }
                }
                if let logoError {
                    Text(logoError).font(.callout).foregroundStyle(.red)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                HStack {
                    Text("Company name").frame(width: 125, alignment: .leading)
                    TextField("Optional", text: $draft.companyName)
                        .accessibilityLabel("Company name")
                }.textFieldStyle(.roundedBorder)
                    .help("Up to 60 characters; shown in the report footer.")
                    .onChange(of: draft.companyName) { _, value in
                        if value.count > ReportOptions.companyNameLimit {
                            draft.companyName = String(value.prefix(ReportOptions.companyNameLimit))
                        }
                    }
                HStack {
                    Text("Report footer text").frame(width: 125, alignment: .leading)
                    TextField("Optional", text: $draft.reportFooterText)
                        .accessibilityLabel("Report footer text")
                }.textFieldStyle(.roundedBorder)
                    .help("Up to 120 characters; leave blank to hide it.")
                    .onChange(of: draft.reportFooterText) { _, value in
                        if value.count > ReportOptions.reportFooterTextLimit {
                            draft.reportFooterText = String(value.prefix(ReportOptions.reportFooterTextLimit))
                        }
                    }
            }

            Divider()
            HStack(spacing: 12) {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(hasError ? Color.red : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.updatesFrequently)
                Spacer(minLength: 0)
                Button("Repair alignment…") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.pdf]
                    panel.allowsMultipleSelection = true
                    panel.message = "Select the two original PDFs containing a sheet with uncertain alignment."
                    if panel.runModal() == .OK { repairFiles = panel.urls.map(\.path) }
                }
                .disabled(draft != saved)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft == saved && !hasError)
            }
        }
        .padding(24)
        .frame(width: 466)
        .onAppear(perform: load)
        .sheet(isPresented: Binding(get: { !repairFiles.isEmpty }, set: { if !$0 { repairFiles = [] } })) {
            AlignmentEditor(paths: repairFiles)
        }
        .fileImporter(isPresented: $choosingLogo, allowedContentTypes: [.png, .jpeg], onCompletion: importLogo)
        .onChange(of: draft) { _, _ in
            if !hasError { message = "" }
        }
    }

    private func load() {
        logo = settings.loadLogo()
        do {
            saved = try settings.loadOptions()
            draft = saved
        } catch {
            hasError = true
            message = "Could not read saved settings."
        }
    }

    private func importLogo(_ result: Result<URL, Error>) {
        logoError = nil
        do {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            logo = try settings.importLogo(from: url)
        } catch let error as CocoaError where error.code == .userCancelled {
            return
        } catch {
            logoError = (error as? ReportLogoError)?.errorDescription ?? "Could not import the logo."
        }
    }

    private func removeLogo() {
        do {
            try settings.removeLogo()
            logo = nil
            logoError = nil
        } catch {
            logoError = "Could not remove the logo."
        }
    }

    private func save() {
        do {
            try settings.saveOptions(draft)
            saved = draft
            hasError = false
            message = "Saved."
        } catch {
            hasError = true
            message = "Could not save settings."
        }
    }
}
