import AlightUI
import HarmonyCore
import HarmonyClient
import SwiftUI
import AlightAccount
import AlightAccountUI

/// Signs the device in to its Alight Account, in Harmony's sign-in style:
/// email and password, with the code, new-password and authenticator steps
/// the account asks for, sign-up and password reset. Signing in here signs
/// in every Alight app on the device.
struct AlightAccountSignInForm: View {
  /// An email to start with, such as the address of the account the person
  /// used before Alight Account.
  var suggestedEmail: String?
  @State private var model = AlightAccountSignInModel(account: DeviceAccount.device.client)
  /// A button press, performed by `.task(id:)` so no unstructured task is made.
  @State private var request: Request?

  private struct Request: Hashable {
    enum Action: Hashable { case signIn, passkey, submitCode, signUp, forgotPassword, resend }
    let serial = UUID()
    let action: Action
  }

  var body: some View {
    VStack(spacing: 12) {
      Text(subtitle)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .padding(.bottom, 4)
      fields
      actions
    }
    .disabled(model.isWorking)
    // The package still names the service by its old name in one message.
    .errorBanner(model.message.map { $0.replacing("Tessera", with: "Alight") })
    .onAppear {
      if model.email.isEmpty, let suggestedEmail { model.email = suggestedEmail }
    }
    // The last passkey email, and (iOS) its passkey in the AutoFill bar.
    // "Sign in" with an empty password uses the passkey.
    .task {
      await model.prepare()
      await model.offerPasskeyAutoFill()
    }
    .task(id: request) {
      guard let request else { return }
      switch request.action {
      case .signIn: await model.signIn()
      case .passkey: await model.signInWithPasskey()
      case .submitCode: await model.submitCode()
      case .signUp: await model.signUp()
      case .forgotPassword: await model.forgotPassword()
      case .resend: await model.resendConfirmation()
      }
      self.request = nil
    }
  }

  private var subtitle: String {
    switch model.screen {
    case .signIn where model.passkeysAvailable: "Sign in with your Alight Account, or its passkey."
    case .signIn: "Sign in with your Alight Account, the one account for every Alight app."
    case .code(let challenge) where challenge.kind == .emailCode: "Enter the code we emailed to \(challenge.email)."
    case .code: "Enter the code from your authenticator app."
    case .newPassword: "Choose a new password."
    case .authenticatorSetup: "Add this key to your authenticator app, then enter its code."
    case .signUp: "Create your Alight Account. Use the email you used with Harmony to keep your conversations."
    case .confirmEmail: "Enter the code we emailed to \(model.email)."
    case .forgotPassword: "We’ll email you a code to reset your password."
    case .resetPassword: "Enter the code we emailed and a new password."
    case .signedIn(let profile): "Signed in as \(profile.displayName)."
    }
  }

  @ViewBuilder private var fields: some View {
    switch model.screen {
    case .signIn, .signUp:
      emailField
      SecureField("Password", text: $model.password)
        .textContentType(model.screen == .signUp ? .newPassword : .password)
        .modifier(SignInFieldStyle())
    case .forgotPassword:
      emailField
    case .code, .confirmEmail:
      codeField
    case .newPassword:
      SecureField("New password", text: $model.newPassword)
        .textContentType(.newPassword)
        .modifier(SignInFieldStyle())
    case .resetPassword:
      codeField
      SecureField("New password", text: $model.newPassword)
        .textContentType(.newPassword)
        .modifier(SignInFieldStyle())
    case .authenticatorSetup(let enrollment):
      Text(enrollment.secret).font(.body.monospaced()).textSelection(.enabled)
      if let url = enrollment.provisioningURL {
        Link("Open in authenticator", destination: url).font(.callout)
      }
      codeField
    case .signedIn:
      ProgressView()
    }
  }

  /// `.username` lets AutoFill suggest the account's passkeys.
  private var emailField: some View {
    TextField("Email", text: $model.email)
      .textContentType(model.screen == .signUp ? .emailAddress : .username)
      #if os(iOS)
        .keyboardType(.emailAddress)
        .textInputAutocapitalization(.never)
      #endif
      .autocorrectionDisabled()
      .modifier(SignInFieldStyle())
  }

  private var codeField: some View {
    TextField("Code", text: $model.code)
      .textContentType(.oneTimeCode)
      #if os(iOS)
        .keyboardType(.numberPad)
      #endif
      .modifier(SignInFieldStyle())
  }

  @ViewBuilder private var actions: some View {
    switch model.screen {
    case .signIn:
      primary("Sign in", .signIn)
      if model.passkeysAvailable { passkeyButton }
      HStack(spacing: 18) {
        secondary("Create Alight Account") { model.show(.signUp) }
        secondary("Forgot password?") { model.show(.forgotPassword) }
      }
    case .signUp:
      primary("Create Alight Account", .signUp)
      secondary("I already have an Alight Account") { model.show(.signIn) }
    case .forgotPassword:
      primary("Send code", .forgotPassword)
      secondary("Back") { model.show(.signIn) }
    case .confirmEmail:
      primary("Confirm", .submitCode)
      secondary("Send a new code") { request = Request(action: .resend) }
    case .code, .newPassword, .authenticatorSetup, .resetPassword:
      primary("Continue", .submitCode)
      secondary("Start over") { model.show(.signIn) }
    case .signedIn:
      EmptyView()
    }
  }

  private func primary(_ title: String, _ action: Request.Action) -> some View {
    Button {
      request = Request(action: action)
    } label: {
      ZStack {
        Text(title).opacity(model.isWorking ? 0 : 1)
        if model.isWorking { ProgressView().tint(.white) }
      }
      .modifier(SignInFilledStyle(enabled: !model.isWorking))
    }
    .buttonStyle(.plain)
    .keyboardShortcut(.defaultAction)
  }

  /// Sign in with a passkey: the system's passkey sheet, as Apple's own
  /// sign-in screens offer beside the password.
  private var passkeyButton: some View {
    Button {
      request = Request(action: .passkey)
    } label: {
      Label("Sign in with Passkey", systemImage: "person.badge.key.fill")
        .font(.body.weight(.semibold))
        .frame(maxWidth: .infinity, minHeight: 54)
        .contentShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.18)))
    }
    .buttonStyle(.plain)
    .disabled(model.isWorking)
  }

  private func secondary(_ title: String, action: @escaping () -> Void) -> some View {
    Button(title, action: action)
      .font(.subheadline)
      .foregroundStyle(.secondary)
      .buttonStyle(.plain)
      .padding(.top, 4)
  }
}
