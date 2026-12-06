// SPDX-License-Identifier: Apache-2.0
import AuthenticationServices
import Foundation
import KomadoAPI
import KomadoCache
import KomadoCore
import OpenAPIURLSession
import SwiftUI

/// The signed-in state that the welcome window shows and changes.
@MainActor
@Observable
final class AccountModel {
    enum Step { case terms, signIn, setUp, done, unreachable }

    let serverURL: URL
    /// Why ~/.komado/config.toml was not used, shown until the file is fixed.
    let configProblem: String?
    /// What one-pager HTML may reach on the network (spec 7.4).
    let htmlNetwork: HTMLNetwork
    private(set) var step: Step = .terms
    /// Changes whenever someone has to agree, sign in or choose an ID, so the first-run window opens.
    private(set) var onboardingRequest = 0
    var errorMessage: String?
    let session: KomadoSession
    /// What the app knows from the server: the encrypted cache.db once someone is signed in with an
    /// ID, and memory before that or when the cache cannot be opened (spec 7.1).
    private(set) var store: any LocalStore = MemoryLocalStore()
    /// The encrypted cache once opened, first as the last user left it and then for the user /me names.
    private var cache: SQLCipherLocalStore?
    /// True while `me` comes from the cache because /me could not be reached; /me is read again
    /// after the first sync round that succeeds.
    private var meIsFromCache = false
    private let cacheFile = KomadoHome().cacheFile
    private(set) var sync: SyncEngine?
    /// Attachments fetched for this sign-in.
    private(set) var assets: AssetLoader
    /// Answers waiting out the undo window, for the signed-in user once /me has named them.
    private(set) var answers: AnswerQueue?
    /// Answers Claude drafted for this user to confirm (spec 8.6).
    private(set) var claudeDrafts: ClaudeDrafts?
    /// An answer in its undo window, offered with Undo in the inbox whoever sent it (D-108).
    struct UndoableAnswer {
        let draft: AnswerDraft
        let label: String
    }

    /// Answers still in their undo window, the latest last.
    private(set) var undoable: [UndoableAnswer] = []
    /// Ends each question's Undo; replaced when the question is answered again, so an earlier
    /// window never takes down a later answer's Undo.
    private var undoTimers: [String: Task<Void, Never>] = [:]

    /// Offers Undo in the inbox for as long as the answer waits.
    func holdForUndo(_ draft: AnswerDraft, label: String) {
        let questionID = draft.questionID
        endUndo(questionID)
        undoable.append(UndoableAnswer(draft: draft, label: label))
        undoTimers[questionID] = Task {
            do { try await Task.sleep(for: AnswerQueue.undoWindow) } catch { return }
            endUndo(questionID)
        }
    }

    private func endUndo(_ questionID: String) {
        undoTimers.removeValue(forKey: questionID)?.cancel()
        undoable.removeAll { $0.draft.questionID == questionID }
    }

    /// Takes back an answer still in its undo window; true when it had not been sent.
    func undoAnswer(_ questionID: String) async -> Bool {
        endUndo(questionID)
        guard await answers?.undo(questionID) == true else { return false }
        await updateUnansweredCount()
        return true
    }

    /// Changed when a draft is saved or removed, so the inbox shows it.
    var draftsChanged = 0
    /// Answers and requests handed to Claude Code sessions, for the signed-in user.
    private(set) var deliveries: Deliveries?
    /// The last answer the server refused, shown until the next decision or until dismissed.
    var refusedAnswer: (draft: AnswerDraft, refusal: AnswerRefusal)?
    /// Changes after each successful sync round and at sign-out, so open windows reread the store.
    private(set) var syncRevision = 0
    private(set) var lastSyncedAt: Date?
    /// The signed-in user, as /me last returned it.
    private(set) var me: Components.Schemas.Me?
    /// The signed-in user's favorites on this server.
    var favorites: Favorites? {
        me.map { Favorites(server: serverURL, userID: $0.userId) }
    }
    private let consent = TermsConsent()
    /// Questions waiting for the user, shown as a count in the menu bar (spec 7.1).
    private(set) var unansweredCount = 0
    private var arrivals = ArrivalTracker()
    private var stranded: StrandedAnswers?
    private var neglected: NeglectedQuestions?
    /// Asks whether to change the recipient of blocking questions left unanswered (spec 4).
    var notifyNeglected: @MainActor ([Question]) -> Void = { _ in }
    /// Runs once someone is signed in with an ID, for offers that need a signed-in user.
    var onSignedIn: @MainActor () -> Void = {}
    /// Tells the user an answer is waiting for a Claude Code session that seems closed (spec 8.4).
    var notifyStranded: @MainActor ([Question]) -> Void = { _ in }
    /// Tells the user Claude is sending an answer, which they can undo for ten seconds (spec 8.6).
    var notifyClaudeAnswer: @MainActor (Question, String) -> Void = { _, _ in }
    /// Tells the user an answer left from the last run is about to be sent, with Undo (D-108).
    var notifyResumedAnswer: @MainActor (String, String) -> Void = { _, _ in }
    /// Posts a notification for each question that has just arrived.
    var notify: @MainActor ([Question]) -> Void = { _ in }
    /// Asks macOS to allow notifications, once there is a signed-in user to notify.
    var requestNotificationPermission: @MainActor () -> Void = {}
    private(set) var isDeletingAccount = false

    /// Starts a sync round without waiting, after a change made from Claude Code.
    func syncSoon() {
        Task { try? await sync?.syncNow() }
    }

    /// Why the last Away change failed, shown in the menu.
    private(set) var awayError: String?

    /// The Google client ID comes from the build (KOMADO_GOOGLE_CLIENT_ID), set by komado-ops.
    let googleClientID = Bundle.main.object(forInfoDictionaryKey: "KomadoGoogleClientID") as? String ?? ""

    init(serverURL: URL, htmlNetwork: HTMLNetwork, configProblem: String?) {
        self.serverURL = serverURL
        self.htmlNetwork = htmlNetwork
        self.configProblem = configProblem
        session = KomadoSession(
            serverURL: serverURL,
            transport: URLSessionTransport(),
            store: KeychainTokenStore(server: serverURL)
        )
        assets = AssetLoader(client: session.client)
        Task { await refreshStep() }
    }

    func refreshStep() async {
        if !consent.isAccepted { askToOnboard(.terms); return }
        guard await session.isSignedIn else { askToOnboard(.signIn); return }
        // Opening the cache and asking /me overlap; the cache is needed whichever way /me answers.
        async let lastCacheOpened: Void = openLastCache()
        let response = await Task { try await session.client.meOpsGet() }.result
        await lastCacheOpened
        do {
            switch try response.get() {
            case .ok(let ok):
                meIsFromCache = false
                await enter(try ok.body.json)
            case .unauthorized:
                await signedOut()
            default:
                await enterFromCache()
            }
        } catch {
            if KomadoSession.requiresSignIn(error) { await signedOut() } else { await enterFromCache() }
        }
    }

    /// Without the server, the user the cache was last synced for is shown with what it holds
    /// (spec 7.1); the sync rounds keep trying the server.
    private func enterFromCache() async {
        guard let saved = cache?.savedMe(), saved.handle != nil else { step = .unreachable; return }
        meIsFromCache = true
        await enter(saved)
    }

    private func askToOnboard(_ step: Step) {
        self.step = step
        onboardingRequest += 1
    }

    private func enter(_ me: Components.Schemas.Me) async {
        self.me = me
        guard me.handle != nil else { askToOnboard(.setUp); return }
        step = .done
        await startSync(for: me.userId)
        cache?.saveMe(me)
        onSignedIn()
        if deliveries == nil {
            deliveries = Deliveries(
                client: session.client,
                delivered: DefaultsIDSet("deliveredReplies", server: serverURL, userID: me.userId)
            )
            stranded = StrandedAnswers(announced: DefaultsIDSet("strandedAnswers", server: serverURL, userID: me.userId))
            neglected = NeglectedQuestions(announced: DefaultsIDSet("neglectedQuestions", server: serverURL, userID: me.userId))
        }
        if claudeDrafts == nil {
            claudeDrafts = ClaudeDrafts(store: KeychainWaitingAnswerStore.drafts(server: serverURL, userID: me.userId))
        }
        if answers == nil {
            let queue = makeAnswerQueue(for: me.userId)
            answers = queue
            // Answers this user left waiting when the app last quit (spec 7.1): the user may not
            // have seen their undo window, so each gets a new one and a notification (D-108).
            let resumed = await queue.resume()
            let known = resumed.isEmpty ? [] : await store.questions()
            for draft in resumed {
                let question = known.first { $0.id == draft.questionID }
                let label = question.map { AnswerDraft.buttonLabel(card: $0.card, optionID: draft.optionID) }
                    ?? String(localized: "Your answer")
                holdForUndo(draft, label: label)
                notifyResumedAnswer(draft.questionID, label)
            }
            if !resumed.isEmpty { await updateUnansweredCount() }
        }
    }

    /// Reads /me again once the server answers after a launch that used the cached user.
    private func refreshMe() async {
        guard case .ok(let ok) = try? await session.client.meOpsGet(), let fresh = try? ok.body.json else { return }
        // The cache was for another user than the tokens, so what was shown and synced is not theirs.
        guard fresh.userId == me?.userId else { await signedOut(); return }
        keep(fresh)
    }

    private func keep(_ fresh: Components.Schemas.Me) {
        me = fresh
        cache?.saveMe(fresh)
    }

    func acceptTerms() async {
        consent.accept()
        await refreshStep()
    }

    /// komado.dev signs in with the built-in Google client; another server with the provider it
    /// publishes (D-082).
    private func signInConfiguration() async throws -> (OIDCAuthorization.Configuration, scheme: String) {
        guard KomadoConfig.isSampleServer(serverURL) else {
            let discovery = try await ServerDiscovery.fetch(server: serverURL)
            return (try await discovery.signInConfiguration(), ServerDiscovery.callbackScheme)
        }
        // A Google native-app client redirects to its reversed client ID.
        let scheme = googleClientID.split(separator: ".").reversed().joined(separator: ".")
        return (.google(clientID: googleClientID, redirectURI: OIDCAuthorization.redirectURI(scheme: scheme)), scheme)
    }

    func signIn(with webAuthentication: WebAuthenticationSession) async {
        errorMessage = nil
        if KomadoConfig.isSampleServer(serverURL), googleClientID.isEmpty {
            errorMessage = String(localized: "This build has no Google sign-in configured.")
            return
        }
        let configuration: OIDCAuthorization.Configuration
        let scheme: String
        do {
            (configuration, scheme) = try await signInConfiguration()
        } catch {
            errorMessage = ServerDiscovery.describe(error as? ServerDiscovery.Failure ?? .unreachable)
            return
        }
        let authorization = OIDCAuthorization(configuration: configuration)
        do {
            let callback = try await webAuthentication.authenticate(
                using: authorization.authorizationURL,
                callbackURLScheme: scheme
            )
            let code = try authorization.code(fromCallback: callback)
            let (data, _) = try await URLSession.shared.data(for: authorization.tokenRequest(code: code))
            try await session.signIn(idToken: OIDCAuthorization.idToken(fromTokenResponse: data))
            await refreshStep()
        } catch {
            errorMessage = String(localized: "Sign-in did not complete. Try again.")
        }
    }

    func setUp(handle: String, displayName: String) async {
        errorMessage = nil
        do {
            _ = try await ProfileSetup.setUp(client: session.client, handle: handle, displayName: displayName)
            await refreshStep()
        } catch ProfileSetup.Failure.handleTaken {
            errorMessage = String(localized: "This ID is already in use.")
        } catch ProfileSetup.Failure.invalidHandle {
            errorMessage = String(localized: "Use @ and 3 to 30 lowercase letters, digits or _.")
        } catch ProfileSetup.Failure.invalidDisplayName {
            errorMessage = String(localized: "Enter a display name of up to 50 characters.")
        } catch where KomadoSession.requiresSignIn(error) {
            await signedOut()
        } catch {
            errorMessage = String(localized: "The ID could not be saved. Try again.")
        }
    }

    /// The user signs out; the server forgets the sign-in before what was synced is dropped.
    func signOut() async {
        await session.revokeAndSignOut()
        await signedOut()
    }

    /// The server no longer accepts the tokens.
    func sessionExpired() async {
        await signedOut()
    }

    /// What was synced belonged to that sign-in, so it is dropped before anyone signs in again,
    /// possibly as someone else. Waiting answers stay saved for the same user, unless the account
    /// itself is gone.
    private func signedOut(accountDeleted: Bool = false) async {
        await sync?.stop()
        sync = nil
        store = MemoryLocalStore()
        cache = nil
        meIsFromCache = false
        try? LocalCache.remove(file: cacheFile, keyItem: LocalCache.keyItem(for: cacheFile))
        assets = AssetLoader(client: session.client)
        if accountDeleted {
            await answers?.cancelAll()
            try? claudeDrafts?.removeAll()
        } else {
            await answers?.stop()
        }
        answers = nil
        claudeDrafts = nil
        deliveries = nil
        refusedAnswer = nil
        undoTimers.values.forEach { $0.cancel() }
        undoTimers = [:]
        undoable = []
        me = nil
        unansweredCount = 0
        arrivals = ArrivalTracker()
        stranded = nil
        neglected = nil
        lastSyncedAt = nil
        syncRevision += 1
        try? await session.signOut()
        askToOnboard(.signIn)
    }

    private func makeAnswerQueue(for userID: String) -> AnswerQueue {
        AnswerQueue(session: session, store: KeychainWaitingAnswerStore(server: serverURL, userID: userID)) { [weak self] draft, outcome in
            await self?.answered(draft, outcome)
        }
    }

    private func answered(_ draft: AnswerDraft, _ outcome: AnswerQueue.Outcome) async {
        switch outcome {
        case .decided(let decision):
            // The inbox leaves the question out from the moment it is answered; keeping the
            // decision now stops it coming back while the sync is on its way.
            await store.remember(decision)
        case .refused(let refusal):
            refusedAnswer = (draft, refusal)
        }
        try? await sync?.syncNow()
    }

    /// Opens the cache for `userID`, or as the last user left it; opening derives the key from the
    /// passphrase, which is slow enough to keep off the main actor.
    private func openCache(for userID: String?) async -> SQLCipherLocalStore? {
        let (file, server) = (cacheFile, serverURL)
        return await Task.detached {
            let keyItem = LocalCache.keyItem(for: file)
            guard let userID else { return LocalCache.openLast(file: file, server: server, keyItem: keyItem) }
            return try? LocalCache.open(file: file, server: server, userID: userID, keyItem: keyItem)
        }.value
    }

    private func openLastCache() async {
        guard cache == nil else { return }
        let opened = await openCache(for: nil)
        if cache == nil { cache = opened }
    }

    private func startSync(for userID: String) async {
        guard sync == nil else { return }
        if cache?.userID != userID {
            let opened = await openCache(for: userID)
            guard sync == nil else { return }
            cache = opened
        }
        if let cache {
            store = cache
            lastSyncedAt = lastSyncedAt ?? cache.syncedAt()
        }
        requestNotificationPermission()
        let engine = SyncEngine(
            session: session,
            store: store,
            isForeground: { await MainActor.run { NSApplication.shared.isActive } },
            onRound: { [weak self] error in await self?.finishedRound(error) }
        )
        sync = engine
        Task { await engine.start() }
    }

    private func finishedRound(_ error: (any Error)?) async {
        guard let error else {
            syncRevision += 1
            lastSyncedAt = Date()
            if meIsFromCache {
                meIsFromCache = false
                await refreshMe()
            }
            await countArrivals()
            return
        }
        if KomadoSession.requiresSignIn(error) { await signedOut() }
    }

    private func countArrivals() async {
        guard let me else { return }
        let questions = await store.questions()
        let toYou = Inbox.toYou(questions, me: me.userId)
        await updateUnansweredCount(toYou)
        notify(arrivals.arrivals(in: toYou, away: me.away))
        if let neglected {
            let due = neglected.due(questions, me: me.userId, away: me.away, now: Date())
            if !due.isEmpty { notifyNeglected(due) }
        }
        guard let stranded else { return }
        var decidedAt: [String: Date] = [:]
        for question in stranded.candidates(questions, me: me.userId) {
            decidedAt[question.id] = await store.decision(for: question.id)?.decidedAt
        }
        notifyStranded(stranded.due(questions, me: me.userId, decidedAt: { decidedAt[$0] }, now: Date()))
    }

    /// The menu bar count leaves out questions already answered here and waiting to be sent.
    func updateUnansweredCount(_ waiting: [Question]? = nil) async {
        guard let me else { return }
        let toYou: [Question]
        if let waiting { toYou = waiting } else { toYou = Inbox.toYou(await store.questions(), me: me.userId) }
        let pending = await answers?.pendingIDs ?? []
        unansweredCount = toYou.count { !pending.contains($0.id) }
    }

    /// Why the last change to the display name or to being found by ID did not go through.
    private(set) var profileError: String?

    /// Changes the display name or whether others can find the user by ID (spec 6.3).
    func updateProfile(displayName: String? = nil, discoverable: Bool? = nil) async {
        profileError = nil
        let failed = String(localized: "The change could not be saved. Try again.")
        do {
            switch try await session.client.meOpsUpdate(body: .json(.init(displayName: displayName, discoverable: discoverable))) {
            case .ok(let ok): keep(try ok.body.json)
            case .unprocessableContent: profileError = String(localized: "Enter a display name of up to 50 characters.")
            default: profileError = failed
            }
        } catch {
            profileError = failed
        }
    }

    /// Away stops notifications here and tells askers the user is away (spec 7.1).
    func setAway(_ away: Bool) async {
        awayError = nil
        do {
            switch try await session.client.meOpsUpdate(body: .json(.init(away: away))) {
            case .ok(let ok): keep(try ok.body.json)
            default: awayError = String(localized: "Away could not be changed. Try again.")
            }
        } catch {
            awayError = String(localized: "Away could not be changed. Try again.")
        }
    }

    /// Deletes the account on the server, then forgets everything this sign-in kept (spec 6.3).
    func deleteAccount() async {
        guard !isDeletingAccount else { return }
        isDeletingAccount = true
        defer { isDeletingAccount = false }
        errorMessage = nil
        // Nothing else may sign out halfway and keep this account's answers.
        await sync?.stop()
        await answers?.stop()
        do {
            try await AccountDeletion.delete(client: session.client)
        } catch where KomadoSession.requiresSignIn(error) {
            // Either the account is already gone or the session expired; the user asked for its
            // data to go, so it does.
        } catch {
            errorMessage = String(localized: "The account could not be deleted. Try again.")
            // Still signed in: start syncing again and send the saved answers.
            (sync, answers) = (nil, nil)
            await refreshStep()
            return
        }
        await signedOut(accountDeleted: true)
    }
}
