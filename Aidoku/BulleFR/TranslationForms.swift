//
//  TranslationForms.swift
//  Yomibulle
//
//  Clés, lexique, personnages et liaison avec le PC. Le moteur garde les données, ces écrans les montrent.
//

import SwiftUI

private typealias Values = [String: Any]

@MainActor
private func setting(_ name: String, _ values: Values = [:]) async throws -> Values {
    try await TranslationEngine.shared.setting(name, values)
}

private func text(of error: Error) -> String {
    (error as? TranslationError)?.message ?? "Le moteur de traduction n'a pas répondu."
}

/// Chargement et erreur, communs à ces écrans.
private struct LoadingRows: View {
    let error: String?
    let retry: () -> Void

    var body: some View {
        if let error {
            Text(error)
            Button("Réessayer", action: retry)
        } else {
            HStack(spacing: 10) {
                ProgressView()
                Text("Chargement…").foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Clés, style et dépense

struct TranslationKeysView: View {
    struct Service: Identifiable {
        struct Model: Identifiable {
            let name: String
            let price: String
            var id: String { name }
        }
        let id: String
        let name: String
        var hasKey: Bool
        let site: String
        let info: String
        let models: [Model]
    }

    @State private var services: [Service] = []
    @State private var style = "libre"
    @State private var savedStyle = "libre"
    @State private var limit = ""
    @State private var savedLimit = ""
    @State private var sentences = 0
    @State private var isLoaded = false
    @State private var error: String?
    @State private var confirmsErase = false
    @FocusState private var isEditingLimit: Bool

    var body: some View {
        Form {
            if isLoaded {
                Section {
                    ForEach(services) { service in
                        NavigationLink {
                            ServiceKeyView(service: service) { Task { await load() } }
                        } label: {
                            LabeledContent(service.name, value: service.hasKey ? "Clé enregistrée" : "Aucune clé")
                        }
                    }
                } header: {
                    Text("Services en ligne")
                } footer: {
                    Text("Les clés sont chiffrées et restent sur cet appareil.")
                }
                Section {
                    Picker("Style", selection: $style) {
                        Text("Adaptation libre").tag("libre")
                        Text("Naturel").tag("")
                        Text("Fidèle au texte").tag("fidele")
                    }
                    .onChange(of: style) {
                        guard style != savedStyle else { return }
                        savedStyle = style
                        send("style", ["v": style])
                    }
                } footer: {
                    Text("Pour Gemma, Gemini, ChatGPT et Claude. L'adaptation libre se lit comme une édition française, « Naturel » reste plus proche de l'anglais.")
                }
                Section {
                    LabeledContent("Plafond") {
                        HStack(spacing: 4) {
                            TextField("5", text: $limit)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .focused($isEditingLimit)
                            Text("$").foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("Dépense maximale à chaque ouverture de l'app, avec les services payants.")
                }
                Section {
                    LabeledContent("Phrases gardées", value: sentences.formatted())
                    Button("Vider la mémoire", role: .destructive) { confirmsErase = true }
                        .disabled(sentences == 0)
                        .confirmationDialog("Vider la mémoire des traductions ?", isPresented: $confirmsErase, titleVisibility: .visible) {
                            Button("Vider", role: .destructive) {
                                send("memoire")
                                sentences = 0
                            }
                        }
                } header: {
                    Text("Mémoire")
                } footer: {
                    Text("Une phrase déjà traduite est réutilisée sans nouvelle demande. Les pages traduites ne changent pas.")
                }
                if let error { Section { Text(error).foregroundStyle(.red) } }
            } else {
                LoadingRows(error: error) { Task { await load() } }
            }
        }
        .navigationTitle("Clés, style et dépense")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { isEditingLimit = false }
            }
        }
        .onChange(of: isEditingLimit) { if !isEditingLimit { saveLimit() } }
        .onDisappear(perform: saveLimit)
        .task { await load() }
    }

    private func load() async {
        error = nil
        do {
            let values = try await setting("cles")
            services = (values["services"] as? [Values] ?? []).map { item in
                Service(
                    id: item["id"] as? String ?? "",
                    name: item["nom"] as? String ?? "",
                    hasKey: item["cle"] as? Bool ?? false,
                    site: item["site"] as? String ?? "",
                    info: item["info"] as? String ?? "",
                    models: (item["modeles"] as? [Values] ?? []).map {
                        .init(name: $0["nom"] as? String ?? "", price: $0["prix"] as? String ?? "")
                    }
                )
            }
            savedStyle = values["style"] as? String ?? "libre"
            style = savedStyle
            limit = (values["plafond"] as? Double ?? 5).formatted(.number.grouping(.never))
            savedLimit = limit
            sentences = values["memoire"] as? Int ?? 0
            isLoaded = true
        } catch {
            self.error = text(of: error)
        }
    }

    private func saveLimit() {
        guard isLoaded, limit != savedLimit else { return }
        guard let value = Double(limit.replacingOccurrences(of: ",", with: ".")), value > 0 else {
            error = "Indique un plafond supérieur à 0."
            limit = savedLimit
            return
        }
        savedLimit = limit
        send("plafond", ["v": value])
    }

    private func send(_ name: String, _ values: [String: Any] = [:]) {
        guard isLoaded else { return }
        Task {
            do {
                error = nil
                _ = try await setting(name, values)
                TranslationCenter.shared.settingsDidChange()
            } catch {
                self.error = text(of: error)
            }
        }
    }
}

/// Clé d'un service, avec le prix de ses modèles.
struct ServiceKeyView: View {
    @State var service: TranslationKeysView.Service
    let onChange: () -> Void

    @State private var key = ""
    @State private var isChecking = false
    @State private var message: String?
    @State private var isProblem = false
    @State private var quota: String?
    @State private var confirmsRemoval = false

    var body: some View {
        Form {
            Section {
                SecureField(service.hasKey ? "Remplacer la clé enregistrée" : "Colle ta clé ici", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(save)
                Button(action: save) {
                    HStack {
                        Text(isChecking ? "Vérification…" : "Enregistrer")
                        if isChecking {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isChecking || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if service.hasKey {
                    Button("Supprimer la clé", role: .destructive) { confirmsRemoval = true }
                        .confirmationDialog("Supprimer la clé de cet appareil ?", isPresented: $confirmsRemoval, titleVisibility: .visible) {
                            Button("Supprimer", role: .destructive, action: remove)
                        }
                }
            } header: {
                Text("Clé API")
            } footer: {
                if let message { Text(message).foregroundStyle(isProblem ? Color.red : Color.secondary) }
            }
            Section {
                if let url = URL(string: "https://" + service.site) {
                    Link(destination: url) { Label(service.site, systemImage: "safari") }
                }
                if let quota { LabeledContent("Caractères utilisés", value: quota) }
            } header: {
                Text("Créer une clé")
            } footer: {
                Text(service.info)
            }
            Section {
                ForEach(service.models) { LabeledContent($0.name, value: $0.price) }
            } header: {
                Text("Chapitre de 20 pages, environ")
            } footer: {
                Text(["deepl", "gemini"].contains(service.id) ? "0 $ dans la limite de l'offre gratuite. Tarifs relevés le 27 décembre 2026." : "Tarifs relevés le 27 décembre 2026.")
            }
        }
        .navigationTitle(service.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadQuota() }
    }

    private func loadQuota() async {
        guard service.id == "deepl", service.hasKey, let values = try? await setting("quota") else { return }
        quota = "\((values["utilises"] as? Int ?? 0).formatted()) sur \((values["limite"] as? Int ?? 0).formatted())"
    }

    private func save() {
        guard !isChecking else { return }
        isChecking = true
        message = nil
        Task {
            do {
                _ = try await setting("cle", ["service": service.id, "v": key])
                key = ""
                service.hasKey = true
                show("Clé vérifiée et enregistrée.", isProblem: false)
                TranslationCenter.shared.settingsDidChange()
                onChange()
                await loadQuota()
            } catch {
                show(text(of: error), isProblem: true)
            }
            isChecking = false
        }
    }

    private func remove() {
        Task {
            do {
                _ = try await setting("cle-retiree", ["service": service.id])
                service.hasKey = false
                quota = nil
                show("Clé supprimée de cet appareil.", isProblem: false)
                TranslationCenter.shared.settingsDidChange()
                onChange()
            } catch {
                show(text(of: error), isProblem: true)
            }
        }
    }

    private func show(_ text: String, isProblem: Bool) {
        message = text
        self.isProblem = isProblem
    }
}

// MARK: - Lexique

struct GlossaryView: View {
    private struct Term: Identifiable, Equatable {
        let id = UUID()
        var en: String
        var fr: String
        static func == (a: Term, b: Term) -> Bool { a.en == b.en && a.fr == b.fr }
    }

    let series: String
    @State private var terms: [Term] = []
    @State private var saved: [Term] = []
    @State private var isLoaded = false
    @State private var error: String?

    var body: some View {
        Form {
            if isLoaded {
                Section {
                    ForEach($terms) { $term in
                        HStack(spacing: 10) {
                            TextField("Anglais", text: $term.en).autocorrectionDisabled()
                            Image(systemName: "arrow.right").font(.footnote).foregroundStyle(.tertiary).accessibilityHidden(true)
                            TextField("Français", text: $term.fr).autocorrectionDisabled()
                        }
                    }
                    .onDelete { terms.remove(atOffsets: $0) }
                    Button("Ajouter un terme", systemImage: "plus") { terms.append(.init(en: "", fr: "")) }
                } header: {
                    Text(series)
                } footer: {
                    Text("Noms, techniques, surnoms : la traduction indiquée est imposée dans toute la série. Pour garder un nom tel quel, écris-le pareil des deux côtés. Glisse une ligne vers la gauche pour la retirer.\n\nLes changements s'enregistrent quand tu quittes cet écran. Les pages déjà traduites de la série seront refaites.")
                }
                NameSuggestions(series: series, known: terms.map(\.en)) { name in
                    terms.removeAll { $0.en.isEmpty && $0.fr.isEmpty }
                    terms.append(.init(en: name, fr: name))
                }
            } else {
                LoadingRows(error: error) { Task { await load() } }
            }
        }
        .navigationTitle("Lexique")
        .navigationBarTitleDisplayMode(.inline)
        .task { if !isLoaded { await load() } }
        .onDisappear(perform: save)
    }

    private func load() async {
        error = nil
        do {
            let list = try await setting("serie", ["serie": series])["termes"] as? [Values] ?? []
            terms = list.map { .init(en: $0["en"] as? String ?? "", fr: $0["fr"] as? String ?? "") }
            saved = terms
            isLoaded = true
        } catch {
            self.error = text(of: error)
        }
    }

    private func save() {
        let kept = terms
            .map { Term(en: $0.en.trimmingCharacters(in: .whitespaces), fr: $0.fr.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.en.isEmpty && !$0.fr.isEmpty }
        guard isLoaded, kept != saved else { return }
        saved = kept
        Task {
            _ = try? await setting("termes", ["serie": series, "v": kept.map { ["en": $0.en, "fr": $0.fr] }])
            TranslationCenter.shared.settingsDidChange()
        }
    }
}

/// Noms qui reviennent dans les pages déjà lues de la série.
private struct NameSuggestions: View {
    let series: String
    let known: [String]
    let add: (String) -> Void
    @State private var names: [String]?
    @State private var isSearching = false

    var body: some View {
        Section {
            if let names, !names.isEmpty {
                ForEach(names.filter { name in !known.contains { $0.caseInsensitiveCompare(name) == .orderedSame } }, id: \.self) { name in
                    Button(name, systemImage: "plus.circle") { add(name) }
                }
            } else {
                Button("Proposer des noms", systemImage: "text.magnifyingglass") {
                    isSearching = true
                    Task {
                        names = try? await setting("noms", ["serie": series, "sauf": known])["noms"] as? [String] ?? []
                        isSearching = false
                    }
                }
                .disabled(isSearching)
            }
        } footer: {
            if names?.isEmpty == true {
                Text("Aucun nom ne revient au moins deux fois dans les pages ouvertes de cette série.")
            }
        }
    }
}

// MARK: - Personnages

struct CharactersView: View {
    private struct Person: Identifiable, Equatable {
        let id = UUID()
        var name = ""
        var gender = ""
        var details = ""
    }

    private struct Relation: Identifiable, Equatable {
        let id = UUID()
        var first = ""
        var second = ""
        var kind = "tu"
    }

    let series: String
    @State private var people: [Person] = []
    @State private var relations: [Relation] = []
    @State private var savedPeople: [Person] = []
    @State private var savedRelations: [Relation] = []
    @State private var isLoaded = false
    @State private var error: String?

    private var names: [String] {
        var seen = Set<String>()
        return people.map { $0.name.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    var body: some View {
        Form {
            if isLoaded {
                Section {
                    ForEach($people) { $person in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                TextField("Nom", text: $person.name).autocorrectionDisabled().fontWeight(.medium)
                                Picker("Genre", selection: $person.gender) {
                                    Text("Genre ?").tag("")
                                    Text("Homme").tag("h")
                                    Text("Femme").tag("f")
                                }
                                .labelsHidden()
                            }
                            TextField("Rôle, façon de parler", text: $person.details).font(.subheadline)
                        }
                    }
                    .onDelete { people.remove(atOffsets: $0) }
                    Button("Ajouter un personnage", systemImage: "plus") { people.append(.init()) }
                } header: {
                    Text(series)
                } footer: {
                    Text("L'anglais ne dit ni le genre, ni « tu » ou « vous ». Ces indications partent avec chaque page de la série vers Gemma, l'IA d'Apple, Gemini, ChatGPT ou Claude. DeepL n'utilise que le genre.")
                }
                NameSuggestions(series: series, known: names) { name in
                    people.removeAll { $0.name.isEmpty && $0.details.isEmpty }
                    people.append(.init(name: name))
                }
                Section {
                    ForEach($relations) { $relation in
                        VStack(alignment: .leading, spacing: 4) {
                            person("Premier personnage", $relation.first)
                            Picker("Relation", selection: $relation.kind) {
                                Text("se tutoie avec").tag("tu")
                                Text("se vouvoie avec").tag("vous")
                                Text("vouvoie, est tutoyé par").tag("va")
                            }
                            .labelsHidden()
                            person("Second personnage", $relation.second)
                        }
                    }
                    .onDelete { relations.remove(atOffsets: $0) }
                    Button("Ajouter une relation", systemImage: "plus") { relations.append(.init()) }.disabled(names.count < 2)
                } header: {
                    Text("Tu ou vous")
                } footer: {
                    Text("Glisse une ligne vers la gauche pour la retirer. Les changements s'enregistrent quand tu quittes cet écran, et les pages déjà traduites de la série seront refaites.")
                }
            } else {
                LoadingRows(error: error) { Task { await load() } }
            }
        }
        .navigationTitle("Personnages")
        .navigationBarTitleDisplayMode(.inline)
        .task { if !isLoaded { await load() } }
        .onDisappear(perform: save)
    }

    private func person(_ title: String, _ selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            Text("Choisir").tag("")
            ForEach(names, id: \.self) { Text($0).tag($0) }
            // nom retiré entre-temps
            if !selection.wrappedValue.isEmpty, !names.contains(selection.wrappedValue) {
                Text(selection.wrappedValue).tag(selection.wrappedValue)
            }
        }
        .labelsHidden()
    }

    private func load() async {
        error = nil
        do {
            let values = try await setting("serie", ["serie": series])
            people = (values["persos"] as? [Values] ?? []).map {
                .init(name: $0["n"] as? String ?? "", gender: $0["g"] as? String ?? "", details: $0["d"] as? String ?? "")
            }
            relations = (values["relations"] as? [Values] ?? []).map {
                .init(first: $0["a"] as? String ?? "", second: $0["b"] as? String ?? "", kind: $0["t"] as? String ?? "tu")
            }
            savedPeople = people
            savedRelations = relations
            isLoaded = true
        } catch {
            self.error = text(of: error)
        }
    }

    private func save() {
        guard isLoaded, people != savedPeople || relations != savedRelations else { return }
        savedPeople = people
        savedRelations = relations
        let known = names
        let list = people.map {
            ["n": $0.name.trimmingCharacters(in: .whitespaces), "g": $0.gender, "d": String($0.details.trimmingCharacters(in: .whitespaces).prefix(160))]
        }.filter { $0["n"]?.isEmpty == false }
        let links = relations
            .filter { $0.first != $0.second && known.contains($0.first) && known.contains($0.second) }
            .map { ["a": $0.first, "b": $0.second, "t": $0.kind] }
        Task {
            _ = try? await setting("persos", ["serie": series, "v": list, "relations": links])
            TranslationCenter.shared.settingsDidChange()
        }
    }
}

// MARK: - Liaison avec le PC

struct ComputerLinkView: View {
    /// Code scanné, relié dès l'ouverture.
    var code: String?
    let onChange: () -> Void

    private struct Computer {
        let isLinked: Bool
        let isReady: Bool
        let hasOllama: Bool
        let name: String
        let models: [String]

        init(_ values: Values) {
            isLinked = values["relie"] as? Bool ?? false
            isReady = values["pret"] as? Bool ?? false
            hasOllama = values["ollama"] as? Bool ?? false
            name = values["nom"] as? String ?? ""
            models = values["modeles"] as? [String] ?? []
        }

        var state: String { isReady ? hasOllama ? "Prêt" : "Ollama arrêté" : "Injoignable" }
    }

    @State private var computer: Computer?
    @State private var typed = ""
    @State private var busyText: String?
    @State private var message: String?
    @State private var isProblem = false
    @State private var confirmsRemoval = false
    @State private var hasStarted = false

    var body: some View {
        Form {
            if let busyText {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(busyText).foregroundStyle(.secondary)
                }
            }
            if let message {
                Label(message, systemImage: isProblem ? "exclamationmark.triangle" : "checkmark.circle")
                    .foregroundStyle(isProblem ? Color.orange : Color.green)
            }
            if let computer, computer.isLinked { linked(computer) } else if busyText == nil { unlinked }
        }
        .navigationTitle("Gemma sur mon PC")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard !hasStarted else { return }
            hasStarted = true
            if let code { await link(code) } else { await check() }
        }
    }

    @ViewBuilder
    private func linked(_ computer: Computer) -> some View {
        Section {
            LabeledContent("PC", value: computer.name)
            LabeledContent("État") {
                Text(computer.state).foregroundStyle(computer.isReady && computer.hasOllama ? Color.green : Color.orange)
            }
            Button("Vérifier", systemImage: "arrow.clockwise") { Task { await check() } }.disabled(busyText != nil)
        } footer: {
            Text(computer.isReady
                ? "Choisis le modèle dans la liste des traducteurs."
                : "Vérifie que le PC est allumé, que Yomibulle y est ouvert, et que les deux sont sur le même Wi-Fi.")
        }
        if !computer.models.isEmpty {
            Section("Modèles du PC") { ForEach(computer.models, id: \.self) { Text($0) } }
        }
        Section {
            Button("Délier ce PC", role: .destructive) { confirmsRemoval = true }
                .disabled(busyText != nil)
                .confirmationDialog("Délier ce PC ?", isPresented: $confirmsRemoval, titleVisibility: .visible) {
                    Button("Délier", role: .destructive) { Task { await unlink() } }
                }
        }
    }

    @ViewBuilder private var unlinked: some View {
        Section {
            Label("Sur le PC, ouvre Yomibulle, puis Paramètres › Liaison iPad et iPhone › Relier un appareil.", systemImage: "1.circle")
            Label("Reviens à l'écran précédent et touche « Scanner le code du PC ».", systemImage: "2.circle")
            Label("La première fois, autorise l'accès au réseau local.", systemImage: "3.circle")
        } header: {
            Text("Relier un PC")
        }
        Section {
            TextField("bullefr://lier?…", text: $typed)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Relier") { Task { await link(typed) } }
                .disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: {
            Text("Ou coller le code copié depuis le PC")
        }
    }

    private func run(_ label: String, _ name: String, _ values: Values = [:]) async -> Values? {
        busyText = label
        message = nil
        defer { busyText = nil }
        do {
            let result = try await setting(name, values)
            computer = Computer(result)
            TranslationEngine.shared.forgetTranslators()
            return result
        } catch {
            message = text(of: error)
            isProblem = true
            return nil
        }
    }

    private func check() async {
        if await run("Recherche du PC…", "pc") != nil { onChange() }
    }

    private func link(_ code: String) async {
        guard let result = await run("Connexion au PC…", "pc-relier", ["v": code]) else { return }
        let model = result["choisi"] as? String ?? ""
        isProblem = model.isEmpty
        message = model.isEmpty ? "Relié, mais aucun modèle n'est installé. Installe-le sur le PC : Paramètres › Traduction en français › IA sur ce PC." : "Relié. \(model) est prêt à servir."
        TranslationCenter.shared.settingsDidChange()
        onChange()
    }

    private func unlink() async {
        guard await run("Suppression…", "pc-delier") != nil else { return }
        message = "PC délié. Retire aussi cet appareil de la liste sur le PC."
        isProblem = false
        TranslationCenter.shared.settingsDidChange()
        onChange()
    }
}
