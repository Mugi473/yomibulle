//
//  TranslationSettingsView.swift
//  Yomibulle
//

import SwiftUI

struct TranslationSettingsView: View {
    /// Série en cours de lecture, si l'écran est ouvert depuis le lecteur.
    var series: String?
    /// Ouvert depuis les réglages de l'app : on peut alors choisir les traducteurs affichés.
    var isComplete = false

    @State private var translators: [TranslationEngine.Translator] = []
    @State private var selected = ""
    @State private var hidden = HiddenTranslators.ids
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var size = 0
    @State private var confirmsErase = false
    @State private var form: Screen?
    @AppStorage(TranslationEngine.fastKey) private var isFast = true
    @AppStorage(TranslationEngine.styleRulesKey) private var usesStyleRules = true
    @AppStorage(TranslationStore.limitKey) private var limit = TranslationStore.defaultLimit

    var body: some View {
        List {
            ChapterTranslationSection()
            translatorSection
            DeviceTranslatorsSection { Task { await reload() } }
            TranslationRelaySection(translators: translators, selected: selected)
            QualityModeSection(translators: translators)
            SeriesTextsSection()
            Section {
                Button("Scanner le code du PC", systemImage: "qrcode.viewfinder", action: scan)
                NavigationLink { ComputerLinkView { Task { await reload() } } } label: { Label("Liaison avec le PC", systemImage: "desktopcomputer") }
                Toggle("Traduction rapide", isOn: $isFast)
                    .onChange(of: isFast) { TranslationCenter.shared.settingsDidChange() }
            } header: {
                Text("Gemma sur mon PC")
            } footer: {
                Text("Sur le PC, ouvre Yomibulle, puis Paramètres › Liaison iPad et iPhone › Relier un appareil. L'app et le PC doivent être sur le même Wi-Fi.\n\nTraduction rapide : Gemma traduit en une passe. Désactivée, il relit et réécrit chaque page avec le style Libre : plus soigné, mais environ deux fois plus lent.")
            }
            Section {
                NavigationLink { TranslationKeysView() } label: { Label("Clés, style et dépense", systemImage: "key") }
                Toggle("Style manga avec DeepL", isOn: $usesStyleRules)
                if DeviceTranslators.intelligenceProblem == nil {
                    NavigationLink("Consignes de l'IA d'Apple") { GuidelinesView() }
                }
            } footer: {
                Text("DeepL reçoit des consignes : français parlé, expressions adaptées, phrases courtes. Si DeepL te paraît plus lent, désactive-les. Les pages déjà traduites ne changent pas, pour ne pas dépenser ton crédit : touche « Refaire cette page » pour comparer.")
            }
            if let series {
                Section {
                    NavigationLink { GlossaryView(series: series) } label: { Label("Lexique", systemImage: "character.book.closed") }
                    NavigationLink { CharactersView(series: series) } label: { Label("Personnages, tu ou vous", systemImage: "person.2") }
                } header: {
                    Text(series)
                }
            }
            Section {
                Button("Convertir PDF, CBR, EPUB… en CBZ", systemImage: "arrow.triangle.2.circlepath.doc.on.clipboard") {
                    ConverterViewController.present(from: host)
                }
            } footer: {
                Text("Plusieurs fichiers à la fois. Les tomes et chapitres sont rangés par série dans ta bibliothèque.")
            }
            storageSection
            TranslationTimesSection()
        }
        .navigationTitle("Traduction")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await reload()
            await refreshComputer()
        }
        .onAppear { if !isLoading { Task { await reload() } } }
        .sheet(item: $form, onDismiss: { Task { await reload() } }) { form in
            NavigationStack {
                Group {
                    switch form {
                        case .keys: TranslationKeysView()
                        case .computer(let code): ComputerLinkView(code: code) {}
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("OK") { self.form = nil } }
                }
            }
        }
    }

    /// Écran ouvert par une action, et non par une ligne de la liste.
    private enum Screen: Identifiable {
        case keys
        case computer(String?)

        var id: String {
            switch self {
                case .keys: "cles"
                case .computer: "pc"
            }
        }
    }

    private var translatorSection: some View {
        Section {
            if isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Démarrage du moteur…").foregroundStyle(.secondary)
                }
            } else if let errorMessage {
                Text(errorMessage)
                Button("Réessayer") { Task { await reload() } }
            } else {
                ForEach(translators.filter { $0.id == selected || (!hidden.contains($0.id) && TranslationRelay.isLiveCapable($0.id)) }) { translator in
                    Button { choose(translator) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(translator.name).foregroundStyle(.primary)
                                if !translator.hasKey {
                                    Text("Clé à ajouter").font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if translator.id == selected {
                                Image(systemName: "checkmark").fontWeight(.semibold)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .tint(.primary)
                    .accessibilityAddTraits(translator.id == selected ? .isSelected : [])
                }
                if isComplete {
                    ShownTranslatorsRows(translators: translators, selected: selected) { hidden = HiddenTranslators.ids }
                }
            }
        } header: {
            Text("Traducteur pour la lecture")
        } footer: {
            Text((TranslationRelay.isLiveCapable(selected) ? "" : "Celui-ci est trop lent ou trop limité pour lire en direct : choisis-en un autre ici, et garde-le pour les chapitres préparés à l'avance, plus bas.\n\n") + "Avec un service en ligne, seul le texte des bulles est envoyé, jamais les images.")
        }
    }

    private var storageSection: some View {
        Section {
            NavigationLink { TranslatedWorksView() } label: { Label("Œuvres traduites", systemImage: "books.vertical") }
            LabeledContent("Place occupée", value: ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
            Picker("Limite", selection: $limit) {
                Text("500 Mo").tag(500)
                Text("1 Go").tag(1024)
                Text("2 Go").tag(2048)
                Text("5 Go").tag(5120)
                Text("10 Go").tag(10240)
            }
            Button("Effacer les traductions", role: .destructive) { confirmsErase = true }
                .confirmationDialog(CloudOptions.sharesPages ? "Effacer toutes les pages traduites, ici et dans iCloud ? Celles du PC s'effacent sur le PC." : "Effacer toutes les pages traduites ?", isPresented: $confirmsErase, titleVisibility: .visible) {
                    Button("Effacer", role: .destructive) {
                        Task {
                            await TranslationCenter.shared.store.removeAll()
                            await PageExchange.shared.didEraseAll()
                            if CloudOptions.sharesPages { await CloudFolder.pages.removeSharedPages() }
                            ChapterTranslator.shared.forgetAll()
                            TranslationCenter.shared.settingsDidChange()
                            size = await TranslationCenter.shared.store.size()
                        }
                    }
                }
        } header: {
            Text("Pages traduites")
        } footer: {
            Text("Tes chapitres d'origine ne sont jamais modifiés. Au-delà de la limite, les traductions les plus anciennes partent en premier.")
        }
    }

    private func reload() async {
        isLoading = translators.isEmpty
        errorMessage = nil
        size = await TranslationCenter.shared.store.size()
        do {
            let state = try await TranslationEngine.shared.translators()
            translators = state.list
            selected = state.selected
        } catch {
            errorMessage = (error as? TranslationError)?.message ?? "Le moteur de traduction n'a pas démarré."
        }
        isLoading = false
        if ReaderTranslationController.active == nil, !ChapterTranslator.shared.isRunning { TranslationEngine.shared.releaseWhenIdle() }
    }

    /// Un modèle installé sur le PC depuis la dernière fois rejoint la liste. PC éteint : rien ne change.
    private func refreshComputer() async {
        guard let link = try? await TranslationEngine.shared.setting("pc"), link["relie"] as? Bool == true, link["pret"] as? Bool == true else { return }
        await reload()
    }

    private func choose(_ translator: TranslationEngine.Translator) {
        Task {
            guard translator.id != selected else { return }
            if (try? await TranslationEngine.shared.select(translator.id)) == true {
                selected = translator.id
                TranslationCenter.shared.settingsDidChange()
            } else {
                form = .keys
            }
        }
    }

    private var host: UIViewController? { UIApplication.shared.appDelegate?.topViewController }

    private func scan() {
        guard let host else { return }
        Task {
            let isScanning = await ComputerCodeScanner.present(from: host) { form = .computer($0) }
            if !isScanning { form = .computer(nil) }
        }
    }
}

extension TranslationSettingsView {
    /// Ouvre les réglages dans une fenêtre, depuis n'importe quel écran.
    static func present(from host: UIViewController?, series: String? = nil) {
        guard let host else { return }
        let view = NavigationStack {
            TranslationSettingsView(series: series)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("OK") { [weak host] in host?.dismiss(animated: true) }
                    }
                }
        }
        host.present(UIHostingController(rootView: view), animated: true)
    }

    static func barButton() -> UIBarButtonItem {
        let button = UIBarButtonItem(
            title: nil,
            image: UIImage(systemName: "character.bubble"),
            primaryAction: UIAction { _ in present(from: UIApplication.shared.appDelegate?.topViewController) }
        )
        button.image = UIImage(systemName: "character.bubble")
        button.accessibilityLabel = "Réglages de traduction"
        return button
    }
}
