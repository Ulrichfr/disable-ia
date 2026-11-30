import SwiftUI

@main
struct RAIWApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .frame(minWidth: 980, minHeight: 640)
        }
        .defaultSize(width: 1120, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Traitement") {
                Button("Mettre à jour le traitement") {
                    Task { await model.updateFromGitHub() }
                }
                .disabled(model.isBusy || model.phase != .ready)
                Button("Réinstaller le traitement") {
                    Task { await model.reinstallPackages() }
                }
                .disabled(model.isBusy || model.phase != .ready)
                Divider()
                Button("Ouvrir la page sur ce Mac") {
                    model.openWebService()
                }
                .disabled(!model.engine.ready || model.phase != .ready)
                Button("Montrer les fichiers du traitement") {
                    model.reveal(model.paths.engine)
                }
                .disabled(!model.engine.ready)
            }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.phase {
            case .loading:
                ProgressView("Lecture du traitement…")
                    .controlSize(.large)
            case .needsSetup:
                SetupView()
            case .ready:
                WorkspaceView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await model.bootstrap() }
    }
}
