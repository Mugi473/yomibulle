//
//  PageExchange.swift
//  Yomibulle
//
//  Dès que le PC répond, toutes les pages traduites ici partent vers lui, même celles faites quand il était éteint.
//  L'iPad prend en retour celles des autres appareils. L'iPhone, qui a peu de place, efface les siennes une fois arrivées.
//

import SwiftUI
import UIKit

/// Pages venues du PC, gardées sous leur nom partagé jusqu'à leur lecture.
actor PageReserve {
    static let shared = PageReserve()
    static let limit: Int64 = 1_000_000_000

    nonisolated static let folder: URL = {
        var url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TraductionsPC", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }()

    /// Nom et taille de l'image, lus une seule fois sur le disque.
    private var known: [String: Int64]?

    func sizes() -> [String: Int64] {
        if let known { return known }
        var found: [String: Int64] = [:]
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        for file in files where file.pathExtension == "jpg" {
            found[file.deletingPathExtension().lastPathComponent] = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        known = found
        return found
    }

    /// Un millier de pages au plus : les parcourir ne coûte rien.
    func names(_ hash: String) -> [String] { sizes().keys.filter { $0.hasPrefix(hash + "-") } }

    func page(_ name: String) -> (image: Data, bubbles: String?)? {
        let base = Self.folder.appendingPathComponent(name)
        guard let image = try? Data(contentsOf: base.appendingPathExtension("jpg")) else { return nil }
        guard !image.isEmpty else { return (image, nil) }
        guard let bubbles = try? String(contentsOf: base.appendingPathExtension("json"), encoding: .utf8) else { return nil }
        return (image, bubbles)
    }

    func save(_ name: String, _ page: (image: Data, bubbles: String?)) throws {
        _ = sizes()
        let base = Self.folder.appendingPathComponent(name)
        if let bubbles = page.bubbles { try Data(bubbles.utf8).write(to: base.appendingPathExtension("json"), options: .atomic) }
        try page.image.write(to: base.appendingPathExtension("jpg"), options: .atomic)
        known?[name] = Int64(page.image.count)
    }

    func remove(_ isGone: (String) -> Bool) {
        for name in sizes().keys.filter(isGone) {
            let base = Self.folder.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: base.appendingPathExtension("jpg"))
            try? FileManager.default.removeItem(at: base.appendingPathExtension("json"))
            known?[name] = nil
        }
    }
}

@MainActor
final class PageExchange: ObservableObject {
    static let shared = PageExchange()
    /// Garder le moins possible ici : allumé au départ sur iPhone seulement.
    static let lightKey = "Yomibulle.allegeAppareil"
    static let readKey = "Yomibulle.effaceLu"

    static var isLight: Bool { UserDefaults.standard.object(forKey: lightKey) as? Bool ?? (UIDevice.current.userInterfaceIdiom == .phone) }
    static var erasesRead: Bool { UserDefaults.standard.bool(forKey: readKey) }

    private struct State: Codable {
        /// PC relié. S'il change, tout est à renvoyer.
        var computer: String?
        /// Pages que le PC a, ou a eues : effacées là-bas, elles n'y retournent pas.
        var sent: Set<String> = []
        /// Chapitres lus à effacer, dès que le PC a leurs pages.
        var erasing: Set<String> = []
        /// Contenus effacés ici exprès : ils ne reviennent pas tout seuls.
        var refused: Set<String> = []
        /// Traductions effacées en entier : seules les pages plus récentes reviennent.
        var since = Date.distantPast
    }

    /// Pages qui partent ou arrivent en ce moment.
    @Published private(set) var remaining = 0

    private var state = State()
    private var running: Task<Void, Never>?
    private var next = Date.distantPast
    private var read: [(series: String, chapter: String)] = []
    private static let day = 86400.0
    private static let file = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("echange-pages.json")

    private init() {
        if let data = try? Data(contentsOf: Self.file), let value = try? JSONDecoder().decode(State.self, from: data) { state = value }
    }

    private func save() { try? JSONEncoder().encode(state).write(to: Self.file, options: .atomic) }

    /// La lecture et la traduction passent toujours devant.
    private var canWork: Bool {
        !Task.isCancelled && CloudOptions.sharesPages && (isTest || ReaderTranslationController.active == nil)
            && !ChapterTranslator.shared.isRunning && UIApplication.shared.applicationState == .active
    }

    /// Le PC vient de répondre après une absence : l'échange commence tout de suite.
    func computerDidAppear() { next = .distantPast }

    /// Appelé toutes les cinq secondes, app ouverte.
    func tick() {
        guard running == nil, Date() > next, canWork else { return }
        running = Task {
            await exchange()
            save()
            remaining = 0
            running = nil
            next = Date().addingTimeInterval(60)
        }
    }

    /// Essai automatique : un échange complet, tout de suite, même si l'essai tient un lecteur ouvert.
    private var isTest = false
    func exchangeNow() async {
        isTest = true
        defer { isTest = false }
        await exchange()
        save()
        remaining = 0
    }

    private func exchange() async {
        guard let list = await HomeRelay.shared.list() else {
            if state.computer == nil { await lightenThroughCloud() }
            return
        }
        if let computer = list.computer, computer != state.computer {
            // un tout premier PC ne fait pas oublier ce qui a été effacé ici
            state.sent = []
            state.computer = computer
        }
        var there: [String: [(name: SharedName, size: Int64)]] = [:]
        for (text, file) in list.files {
            guard let name = SharedName(text) else { continue }
            there[name.hash, default: []].append((name, file.size))
        }
        guard await send(there) else { return }
        if UIDevice.current.userInterfaceIdiom == .pad, !Self.isLight { await take(list.files, there) }
        await erase(there)
    }

    // MARK: Vers le PC

    /// Faux s'il faut s'arrêter là : PC parti, ou lecture commencée.
    private func send(_ there: [String: [(name: SharedName, size: Int64)]]) async -> Bool {
        let store = TranslationCenter.shared.store, here = await store.inventory()
        var waiting: [(key: String, file: String, page: ChapterVersions.Kept, name: SharedName)] = []
        var seen: Set<String> = []
        for page in ChapterVersions.shared.kept {
            guard let (hash, signature) = Self.parts(page.file) else { continue }
            if here[page.file] != nil, seen.insert(page.file).inserted {
                if there[hash]?.contains(where: { $0.name.signature == signature }) == true {
                    state.sent.insert(page.file)
                } else if !state.sent.contains(page.file) {
                    waiting.append((page.file, page.file, page, .init(
                        hash: hash, signature: signature, rank: TranslationRelay.rank(page.model), device: CloudSync.device
                    )))
                }
            }
            // une correction garde son nom : sa taille dit si elle a changé
            let file = "\(hash)-\(TranslationStore.correction).jpg"
            guard let item = here[file], seen.insert(file).inserted else { continue }
            let key = "\(file)@\(item.size)", others = there[hash]?.filter(\.name.isCorrection) ?? []
            if others.contains(where: { $0.size == item.size }) {
                state.sent.insert(key)
            } else if !state.sent.contains(key), others.isEmpty || ChapterVersions.shared.correctionOwner(hash) != nil {
                waiting.append((key, file, page, .init(
                    hash: hash, signature: TranslationStore.correction, rank: TranslationRelay.rank(page.model), device: CloudSync.device
                )))
            }
        }
        remaining = waiting.count
        for (index, item) in waiting.enumerated() {
            guard canWork else { return false }
            remaining = waiting.count - index
            let url = await store.url(named: item.file)
            guard let image = try? Data(contentsOf: url) else { continue }
            let bubbles = await store.bubbles(named: item.file)
            guard await HomeRelay.shared.share(
                item.name.text, image: image, bubbles: bubbles, series: item.page.series, chapter: item.page.chapter
            ) else { return false }
            state.sent.insert(item.key)
            if index % 25 == 24 { save() }
        }
        return canWork
    }

    /// « 9f…-1k2j3.jpg » : contenu et réglages.
    private static func parts(_ file: String) -> (hash: String, signature: String)? {
        let parts = file.removingExtension().split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        return parts.count == 2 && parts[1] != TranslationStore.correction ? (parts[0], parts[1]) : nil
    }

    // MARK: Depuis le PC

    private func take(_ files: [String: HomeRelay.File], _ there: [String: [(name: SharedName, size: Int64)]]) async {
        let here = await TranslationCenter.shared.store.inventory()
        var mine: Set<String> = [], corrected: Set<String> = []
        for file in here.keys {
            let hash = String(file.prefix { $0 != "-" })
            if file.contains("-\(TranslationStore.correction).") { corrected.insert(hash) }
            if !file.contains("-partiel.") { mine.insert(hash) }
        }
        let oldest = max(state.since, Date().addingTimeInterval(-30 * Self.day))
        let wanted = there.compactMap { hash, names -> (name: String, file: HomeRelay.File)? in
            guard !state.refused.contains(hash) else { return nil }
            let others = names.filter { $0.name.device != CloudSync.device }
            let best = others.first { $0.name.isCorrection && !corrected.contains(hash) }
                ?? others.filter { !mine.contains(hash) && !$0.name.isCorrection && $0.name.rank > 1 }.max { $0.name.rank < $1.name.rank }
            guard let name = best?.name.text, let file = files[name], file.date > oldest else { return nil }
            return (name, file)
        }
        .sorted { $0.file.date > $1.file.date }
        // les plus récentes d'abord, jusqu'à la place prévue
        var total: Int64 = 0
        let chosen = wanted.prefix { total += $0.file.size; return total <= PageReserve.limit }
        let names = Set(chosen.map(\.name))
        // effacée du PC, ou déjà lue ici
        await PageReserve.shared.remove { !names.contains($0) }
        let kept = await PageReserve.shared.sizes()
        let missing = chosen.filter { kept[$0.name] != $0.file.size }
        for (index, item) in missing.enumerated() {
            guard canWork else { return }
            remaining = missing.count - index
            guard let page = await HomeRelay.shared.page(item.name) else {
                guard await HomeRelay.shared.isReachable else { return }
                continue
            }
            do {
                try await PageReserve.shared.save(item.name, page)
            } catch {
                // plus de place sur l'appareil
                LogManager.logger.info("Pages du PC : \(error)")
                return
            }
        }
    }

    // MARK: Faire de la place

    /// Chapitre fini : ses pages partiront à la fermeture du lecteur.
    func didRead(_ series: String, _ chapter: String) {
        if Self.erasesRead { read.append((series, chapter)) }
    }

    func readerDidClose() {
        guard !read.isEmpty else { return }
        for item in read { state.erasing.formUnion(ChapterVersions.shared.names(item.series, item.chapter)) }
        read = []
        save()
        // sans PC, rien à attendre
        if state.computer == nil { Task { await erase([:]) } } else { next = .distantPast }
    }

    private func erase(_ there: [String: [(name: SharedName, size: Int64)]]) async {
        let isLinked = state.computer != nil
        var gone = state.erasing.filter { !isLinked || state.sent.contains($0) }
        state.erasing.subtract(gone)
        state.refused.formUnion(gone.compactMap { Self.parts($0)?.hash })
        if isLinked, Self.isLight {
            gone.formUnion(await old().filter { file in
                // la liste du PC vient de le confirmer : il a cette page
                guard let (hash, signature) = Self.parts(file) else { return false }
                return there[hash]?.contains { $0.name.signature == signature } == true
            })
        }
        await remove(gone)
    }

    /// Aucun PC relié : iCloud garde les pages pour l'iPad.
    private func lightenThroughCloud() async {
        guard Self.isLight else { return }
        let old = Set(await self.old())
        var gone: Set<String> = []
        for page in ChapterVersions.shared.kept where old.contains(page.file) && canWork {
            guard let (hash, signature) = Self.parts(page.file) else { continue }
            if await CloudFolder.pages.isShared(hash, signature, series: page.series) { gone.insert(page.file) }
        }
        await remove(gone)
    }

    /// Pages plus ouvertes depuis trois jours. Un chapitre préparé et jamais ouvert reste deux semaines, pour lire hors de chez soi.
    private func old() async -> [String] {
        await TranslationCenter.shared.store.inventory().filter { _, item in
            let isOpened = item.opened.timeIntervalSince(item.made) > 60
            return item.opened.timeIntervalSinceNow < -(isOpened ? 3 : 14) * Self.day
        }
        .map(\.key)
    }

    /// Les corrections faites à la main restent toujours.
    private func remove(_ names: Set<String>) async {
        let names = names.filter { Self.parts($0) != nil }
        guard !names.isEmpty, ReaderTranslationController.active == nil else { return }
        await TranslationCenter.shared.store.remove(names, corrections: [])
        ChapterTranslator.shared.forget(names)
    }

    /// Toutes les traductions de l'appareil viennent d'être effacées.
    func didEraseAll() async {
        running?.cancel()
        state.since = Date()
        state.erasing = []
        save()
        await PageReserve.shared.remove { _ in true }
    }
}

/// Réglages de place, dans la page Stockage.
struct PageExchangeSection: View {
    @AppStorage(PageExchange.lightKey) private var isLight = UIDevice.current.userInterfaceIdiom == .phone
    @AppStorage(PageExchange.readKey) private var erasesRead = false
    @ObservedObject private var exchange = PageExchange.shared

    var body: some View {
        Section {
            Toggle("Garder le moins possible ici", isOn: $isLight)
            Toggle("Effacer un chapitre une fois lu", isOn: $erasesRead)
            if exchange.remaining > 0 { LabeledContent("Échange avec le PC", value: "\(exchange.remaining) page\(exchange.remaining > 1 ? "s" : "")") }
        } header: {
            Text("Pages traduites")
        } footer: {
            Text("Garder le moins possible : une page que tu n'as pas ouverte depuis trois jours part d'ici quand le PC l'a bien reçue. Un chapitre préparé à l'avance et pas encore ouvert reste deux semaines. Sans PC relié, iCloud prend le relais.\n\nEffacer un chapitre une fois lu : seules ses pages traduites partent, et seulement d'ici. Ton avancée, le chapitre d'origine et tes corrections restent.")
        }
    }
}
