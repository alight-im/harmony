import ACSConfiguration
import AI
import AISubscriptions
import ConversationMirror
import Foundation
import HarmonyAuth
import HarmonyCore
import HarmonyWorker
import Hummingbird
import KwiftDB
import KwiftDBQUIC
import Logging
import ServiceLifecycle
import UnixSignals

/// Harmony's server: the database of record, sync over QUIC, and the worker
/// that answers with models (docs/DATA.md).
@main
enum HarmonyServerMain {
  static func main() async throws {
    ServerLogging.bootstrap(ProcessInfo.processInfo.environment)
    try ServerSettings.requireNoMovedVariables(in: ProcessInfo.processInfo.environment)
    // AsyncHTTPClient streams on Linux, where URLSession cannot.
    let network = HTTPClientTransport()
    // API keys and tokens come from ACS Secrets, not from the env file; the
    // configuration and everything after it read this environment, and what
    // sends or checks a key asks `secrets.keys`, which the reload keeps current.
    let secrets = try await ServerSecrets.resolve(ProcessInfo.processInfo.environment, transport: network)
    let environment = secrets.environment
    let configuration = try ServerConfiguration.load(from: environment)
    try FileManager.default.createDirectory(at: configuration.dataDirectory, withIntermediateDirectories: true)

    // Settings that change while the server runs. Subscribed before the first
    // read, so no change between the two is missed.
    let settingsClient = ConfigClient(
      try ServerSettings.declaration(),
      cacheDirectory: configuration.dataDirectory.appending(path: "live-config", directoryHint: .isDirectory))
    let settingsChanges = await settingsClient.changes()
    let settings = ServerSettings(await settingsClient.start())
    ServerLogging.apply(settings)

    let database = try await openDatabase(configuration)
    // Store attachments in ACS Storage Vault when configured so local EBS
    // stays bounded; fall back to LocalFileStore for standalone boxes.
    let fileStore: any FileStore = try {
      if let vault = configuration.acsVault {
        return ACSVaultFileStore(configuration: vault, transport: network)
      }
      return try LocalFileStore(root: configuration.filesDirectory)
    }()
    let alight = configuration.alightAccount.map { pool in
      AlightAccountSignIn(
        verifier: AlightAccountTokenVerifier(pool: pool),
        logger: Logger(label: "harmony.sign-in"),
        createsAccounts: { settings.allowsNewAccounts }
      )
    }
    let signIn = SignIn(
      alight: alight,
      hooks: configuration.hooks.map { HookTokenVerifier(keysURL: $0.keysURL, callers: $0.callers) },
      tokens: try configuration.accountTokens.map { _ in try AccountTokens(keys: secrets.keys) },
      database: database,
      logger: Logger(label: "harmony.sign-in")
    )
    let certificate = SyncHostCertificate(
      serverName: configuration.serverName,
      chainPath: configuration.certificateChainPath,
      privateKeyPath: configuration.privateKeyPath
    )
    // A member of a group writes its database only through the log.
    let replication = try configuration.replication.map { settings in
      (settings, try ReplicationCoordinator(
        group: settings.group,
        database: database,
        replicationDirectory: configuration.dataDirectory.appending(path: "replication", directoryHint: .isDirectory)
      ))
    }
    let server = SyncServer(database: database, functions: try ServerFunctions.make(), replication: replication?.1) { credentials in
      try await signIn.authenticate(credentials)
    }
    let identityLinks = AccountIdentityLinkStore(links: AccountIdentityLinks(server: server, database: database))
    var replicationHost: ReplicationHost?
    if let (settings, coordinator) = replication {
      replicationHost = try await ReplicationHost.bind(
        coordinator: coordinator,
        port: settings.port,
        certificate: certificate,
        trust: .roots(path: settings.trustPath),
        secret: ReplicationSecret(settings.secret)
      )
    }

    let loginRows = ModelLoginRows(server: server, database: database)
    // Requests to the mock model's host are answered here (docs/DATA.md,
    // Mock model); every other one goes to the network.
    // Requests made with a person's login leave from one of their computers.
    let relay = ModelRelay(server: server, database: database)
    let modelTransport = ModelLoginTransport(
      base: HarmonyOpenRouterKeyTransport(base: MockModelTransport(base: network), keys: secrets.keys), relay: relay,
      rows: loginRows, sessions: ModelLoginSessions(rows: loginRows),
      harmonyOpenRouterKey: configuration.harmonyOpenRouterKey.map { _ in HarmonyOpenRouterKeyTransport.placeholder },
      offersCloud: configuration.cloud != nil)
    let gateway = GatewayFactory.make(transport: modelTransport)
    let prices = ModelPrices(transport: network)
    let signIns = ModelSignInWorker(
      rows: loginRows, relay: relay, hostID: try OpenAIHostID.load(in: configuration.dataDirectory),
      openAITokens: IDTokenVerifier(issuer: OpenAISignIn.issuer, keySet: OpenAISignIn.keySetURL))
    let providers = CatalogPublisher.providers(for: gateway, harmonyServes: configuration.harmonyOpenRouterKey != nil)
    let prompts = try AgentPromptLibrary.loadBundled()
    // Every model request, priced and its cache judged (docs/USAGE.md).
    let usageLedger = ModelUsageLedger(server: server, prices: prices)
    let harness = AgentHarness(
      gateway: gateway,
      tools: try AgentToolRegistry(tools: [], promptLibrary: prompts),
      sessionStore: WorkerSessionStore(server: server, database: database),
      promptLibrary: prompts,
      usage: usageLedger
    )
    let resolver = ModelResolver(gateway: gateway, fallback: { settings.defaultRoute })
    let librarian = MemoryLibrarian(
      server: server,
      database: database,
      harness: harness,
      prompts: try AgentPromptLibrary.loadMemoryPrompts(),
      model: { chosen in try resolver.backgroundModel(chosen: chosen) }
    )
    let instance = configuration.instance
    let coldBlobStore: any ColdBlobStore = configuration.acsVault.map { vault in
      ACSVaultColdBlobStore(configuration: vault, transport: network)
    } ?? FileStoreColdBlobStore(store: fileStore)
    let archiver = ConversationArchiver(server: server, database: database, store: coldBlobStore)
    let worker = ReplyWorker(
      server: server,
      database: database,
      harness: harness,
      configuration: WorkerConfiguration(
        instance: instance,
        // A lone server is the only member; a group shares work by who is up.
        liveMembers: {
          let live = await server.liveMembers.map(\.id)
          return live.isEmpty ? [instance] : live
        },
        profile: { command, conversation in try resolver.profile(for: command, in: conversation) },
        librarian: librarian,
        titler: ConversationTitler(
          server: server, database: database, harness: harness, prompts: prompts,
          model: { route in try resolver.model(for: route) }),
        files: fileStore,
        web: configuration.parallelKey.map { _ in WebTools(keys: secrets.keys) },
        prices: prices,
        harmonyServes: configuration.harmonyOpenRouterKey != nil,
        resolveModel: { route in try resolver.model(for: route) },
        exportsDirectory: configuration.exportsDirectory,
        archiver: archiver,
        coldAfterMs: { settings.archiveAfterMs },
        // Replies on Cloud start the account's sandbox when this server
        // makes Cloud computers (docs/DATA.md, Where a conversation works).
        cloudStartWait: configuration.cloud.map { _ in .seconds(90) }
      )
    )
    let host = try await SyncHost.bind(
      server: server, port: configuration.syncPort, certificate: certificate,
      transientStreams: { caller, stream in try await relay.accept(caller: caller, stream: stream) },
      transientStreamLimit: ModelRelay.streamsPerComputer)

    let router = Hummingbird.Router()
    router.get("health") { _, _ in "ok" }
    // Each App package is fetched from the file store once and then served
    // from this disk (PLUGIN_ARCHITECTURE.md, Every device holds only its
    // installed Apps).
    let appPackageCache = AppPackageCache(
      directory: configuration.dataDirectory.appending(path: "app-packages", directoryHint: .isDirectory),
      store: fileStore, limit: 2 << 30)
    let appPackages = AppPackages(database: database, cache: appPackageCache)
    FileRoutes(signIn: signIn, store: fileStore, packages: appPackages).add(to: router)
    ColdBlobRoutes(signIn: signIn, archiver: archiver).add(to: router)
    AccountRoutes(signIn: signIn).add(to: router)
    ModelRoutes(signIn: signIn, transport: modelTransport, logins: loginRows, usage: usageLedger).add(to: router)
    let application = Application(
      router: router,
      configuration: .init(address: .hostname(configuration.httpHost, port: configuration.httpPort))
    )

    let logger = Logger(label: "harmony.server")
    var services: [any ServiceLifecycle.Service] = [
      application,
      // Flushes and compactions run here, so no request waits on them.
      ShutdownOnCancel("storage-upkeep") { try await database.maintain() },
      // Damage and failed upkeep are logged as they happen; the scrub reads
      // every table once a day.
      ShutdownOnCancel("storage-health") { try await StorageHealth(database: database).run() },
      ShutdownOnCancel("sync-host") { await host.run() },
      // Tables and catalog go through the leader before any work starts;
      // then replies and model sign-ins run side by side.
      ShutdownOnCancel("workers") {
        try await ServerSetup.prepare(server, providers: providers)
        try await ServerSetup.markOwner(server, environment: environment)
        // The operator's links go in before any Alight sign-in, so a first
        // sign-in can never give a linked person a new account.
        if let alight {
          if let links = configuration.accountLinks {
            await identityLinks.writeOperatorLinks(
              links, issuer: alight.verifier.pool.issuer.absoluteString,
              at: Int64((Date().timeIntervalSince1970 * 1_000).rounded()), logger: Logger(label: "harmony.sign-in"))
          }
          await alight.attach(identityLinks)
        }
        await ClaudeLoginImport(environment: environment, refreshes: secrets.keys.keys(of: .claudeImport))?
          .run(rows: loginRows, transport: network, logger: Logger(label: "harmony.model-login-import"))
        try await withThrowingTaskGroup(of: Void.self) { group in
          group.addTask { try await worker.run() }
          group.addTask { await signIns.run() }
          group.addTask { await SearchBackfiller(server: server, database: database).run() }
          // Hook runs and delayed plugin runs (docs/SCHEDULER.md).
          group.addTask {
            await PluginRunDispatcher(
              server: server, database: database, now: { Int64((Date().timeIntervalSince1970 * 1_000).rounded()) }
            ).run()
          }
          // Code reviews (docs/REVIEW.md, The pipeline).
          let reviews = try ReviewCoordinator(
            server: server, database: database, now: { Int64((Date().timeIntervalSince1970 * 1_000).rounded()) })
          group.addTask { await reviews.run() }
          group.addTask { await ServedModelsRefresher(gateway: gateway, rows: loginRows).run() }
          // Each account's Cloud sandbox, made, paused and deleted as asked.
          if let cloud = configuration.cloud {
            let cloudWorker = CloudComputerWorker(
              server: server, database: database,
              sandboxes: ACSCloudSandboxes(
                configuration: cloud, transport: network, template: { settings.cloudTemplate }),
              alightIssuer: configuration.alightAccount?.issuer.absoluteString,
              // One member acts, so two never make the same person's sandbox.
              isResponsible: {
                let live = await server.liveMembers.map(\.id).sorted()
                return live.first.map { $0 == instance } ?? true
              })
            group.addTask { await cloudWorker.run() }
          }
          group.addTask { await prices.run() }
          group.addTask { await usageLedger.run() }
          group.addTask {
            await AppCatalogPublisher(
              dataDirectory: configuration.dataDirectory,
              owner: environment["HARMONY_OWNER"], server: server,
              packages: AppPackageReleaser(store: fileStore, cache: appPackageCache)
            ).run()
          }
          try await group.waitForAll()
        }
      },
      ShutdownOnCancel("memory-librarian") { await librarian.run() },
      ShutdownOnCancel("device-logs") { await DeviceLogPrinter(server: server, database: database).run() },
    ]
    services.append(ShutdownOnCancel("settings") {
      for await change in settingsChanges {
        settings.apply(change.new)
        ServerLogging.apply(settings)
      }
      await settingsClient.stop()
    })
    // One lone server keeps the second copies; a group has no single reader.
    if let issuer = configuration.alightAccount?.issuer.absoluteString, configuration.replication == nil {
      do {
        let mirror = try ConversationMirror.onACS(
          environment: environment, database: database, issuer: issuer, conversations: { settings.mirroredConversationIDs })
        services.append(ShutdownOnCancel("conversation-mirror") { await mirror.run() })
      } catch {
        logger.notice("no second copies are kept", metadata: ["reason": "\(error)"])
      }
    }
    if let reload = secrets.reload {
      // Keys added or removed in ACS take effect without a restart.
      services.append(ShutdownOnCancel("secrets-reload") { await reload.run() })
    }
    if let replicationHost {
      services.append(ShutdownOnCancel("replication-host") { await replicationHost.run() })
      // Applies the log and serves forwarded mutations.
      services.append(ShutdownOnCancel("sync-server") { await server.run() })
    }
    let group = ServiceGroup(
      services: services,
      gracefulShutdownSignals: [.sigterm, .sigint],
      logger: logger
    )
    try await group.run()
  }
}

/// A service whose work ends when its task is cancelled; graceful shutdown
/// cancels it.
struct ShutdownOnCancel: ServiceLifecycle.Service, CustomStringConvertible {
  let description: String
  private let work: @Sendable () async throws -> Void

  init(_ name: String, _ work: @escaping @Sendable () async throws -> Void) {
    self.description = name
    self.work = work
  }

  func run() async throws {
    try await cancelWhenGracefulShutdown { try await work() }
  }
}
