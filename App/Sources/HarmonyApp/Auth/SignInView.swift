import ClerkKit
import HarmonyUI
import SwiftUI

/// Signs in with Google or Apple through Clerk's web flow, or with a code sent
/// by email. An address Clerk does not know yet signs up instead, through the
/// same two steps.
struct SignInView: View {
  private enum Attempt {
    case signIn(SignIn)
    case signUp(SignUp)
  }

  /// A button press, performed by `.task(id:)` so no unstructured task is made.
  private struct Request: Hashable {
    enum Kind: Hashable {
      case oauth(OAuthProvider)
      case submit
    }
    let serial = UUID()
    let kind: Kind
  }

  /// Shown as a sheet to add an account, with a way to close it.
  var closable = false

  @State private var email = ""
  @State private var code = ""
  @State private var attempt: Attempt?
  @State private var working = false
  @State private var error: String?
  @State private var request: Request?
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("HarmonyAI")
          .font(.system(.title, design: .serif).weight(.bold))
        Spacer()
        if closable {
          Button("Close", systemImage: "xmark", role: .close) { dismiss() }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
        }
      }
      Spacer()
      Group {
        if attempt == nil {
          Text("Every model.\nOne place to think.")
        } else {
          Text("Check your email")
        }
      }
      .font(.system(size: 38, weight: .regular, design: .serif))
      .multilineTextAlignment(.center)
      .lineSpacing(2)
      Text(
        attempt == nil
          ? "A powerful harness for the best models. Chat, remember, and get real work done."
          : "We sent a code to \(email)."
      )
      .font(.body)
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.center)
      .padding(.top, 14)
      Spacer()

      VStack(spacing: 12) {
        if attempt == nil {
          providerButton("Continue with Apple", provider: .apple) {
            Image(systemName: "apple.logo").font(.system(size: 20))
          }
          providerButton("Continue with Google", provider: .google) {
            Image("GoogleLogo", bundle: .module).resizable().frame(width: 20, height: 20)
          }
          TextField("Personal or work email", text: $email)
            .textContentType(.emailAddress)
            #if os(iOS)
              .keyboardType(.emailAddress)
              .textInputAutocapitalization(.never)
              .submitLabel(.continue)
            #endif
            .autocorrectionDisabled()
            .focused($focused)
            .modifier(FieldStyle())
          if !email.isEmpty {
            primaryButton("Continue with email")
          }
        } else {
          TextField("Code", text: $code)
            .textContentType(.oneTimeCode)
            #if os(iOS)
              .keyboardType(.numberPad)
            #endif
            .focused($focused)
            .modifier(FieldStyle())
          primaryButton("Sign in")
          Button("Use another email") {
            attempt = nil
            code = ""
            error = nil
          }
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .buttonStyle(.plain)
          .padding(.top, 4)
        }
        if let error {
          Text(error)
            .font(.footnote)
            .foregroundStyle(.red)
            .multilineTextAlignment(.center)
        }
      }
      .animation(.snappy(duration: 0.2), value: email.isEmpty)
    }
    .padding(.horizontal, 24)
    .padding(.top, 24)
    .padding(.bottom, 16)
    .frame(maxWidth: 440)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.harmonySystemBackground)
    .onSubmit(submit)
    .onChange(of: Clerk.shared.user?.id) { dismiss() }
    .task(id: request) {
      guard let request else { return }
      await perform(request)
      self.request = nil
    }
  }

  private func perform(_ request: Request) async {
    working = true
    error = nil
    defer { working = false }
    do {
      switch request.kind {
      case .oauth(let provider):
        try await Clerk.shared.auth.signInWithOAuth(provider: provider)
      case .submit:
        if let attempt {
          try await verify(attempt)
        } else {
          attempt = try await start()
        }
      }
    } catch {
      if case .oauth = request.kind, Self.cancelled(error) { return }
      self.error = Self.message(error)
    }
  }

  private func providerButton(
    _ title: String, provider: OAuthProvider, @ViewBuilder icon: () -> some View
  ) -> some View {
    Button {
      signIn(with: provider)
    } label: {
      HStack(spacing: 10) {
        icon()
        Text(title)
      }
      .modifier(FilledStyle(enabled: !working))
    }
    .buttonStyle(.plain)
    .disabled(working)
  }

  private func primaryButton(_ title: String) -> some View {
    Button(action: submit) {
      ZStack {
        Text(title).opacity(working ? 0 : 1)
        if working { ProgressView().tint(.white) }
      }
      .modifier(FilledStyle(enabled: canSubmit || working))
    }
    .buttonStyle(.plain)
    .disabled(!canSubmit)
  }

  private func signIn(with provider: OAuthProvider) {
    request = Request(kind: .oauth(provider))
  }

  private var canSubmit: Bool {
    guard !working else { return false }
    return attempt == nil ? email.contains("@") : code.count >= 6
  }

  private func submit() {
    guard canSubmit else { return }
    request = Request(kind: .submit)
  }

  private func start() async throws -> Attempt {
    let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
    do {
      return .signIn(try await Clerk.shared.auth.signInWithEmailCode(emailAddress: address))
    } catch let error as ClerkAPIError where error.code == "form_identifier_not_found" {
      let signUp = try await Clerk.shared.auth.signUp(emailAddress: address)
      return .signUp(try await signUp.sendEmailCode())
    }
  }

  private func verify(_ attempt: Attempt) async throws {
    let code = code.trimmingCharacters(in: .whitespaces)
    switch attempt {
    case .signIn(let signIn):
      let result = try await signIn.verifyCode(code)
      if result.status != .complete { error = "This account needs another step to sign in." }
    case .signUp(let signUp):
      let result = try await signUp.verifyEmailCode(code)
      if result.status != .complete { error = "This account needs more details to finish signing up." }
    }
  }

  private static func cancelled(_ error: any Error) -> Bool {
    (error as NSError).domain == "com.apple.AuthenticationServices.WebAuthenticationSession"
      && (error as NSError).code == 1
  }

  private static func message(_ error: any Error) -> String {
    if let error = error as? ClerkAPIError {
      if error.code == "session_exists" {
        return "Clerk allows one account at a time. Turn on multi-session in the Clerk dashboard."
      }
      return error.longMessage ?? error.message ?? error.code
    }
    return error.localizedDescription
  }
}

private struct FieldStyle: ViewModifier {
  func body(content: Content) -> some View {
    content
      .textFieldStyle(.plain)
      .font(.body)
      .padding(.horizontal, 18)
      .frame(minHeight: 54)
      .multilineTextAlignment(.center)
      .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12)))
  }
}

private struct FilledStyle: ViewModifier {
  let enabled: Bool

  func body(content: Content) -> some View {
    content
      .font(.body.weight(.semibold))
      .frame(maxWidth: .infinity, minHeight: 54)
      .foregroundStyle(.white)
      .background(Capsule().fill(Color.black.opacity(enabled ? 1 : 0.3)))
      .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
      .contentShape(Capsule())
  }
}
