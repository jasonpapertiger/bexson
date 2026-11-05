import AuthenticationServices
import CryptoKit
import SwiftUI

/// Sign in with Apple only. Sign-ups outside the family's allowlist are rejected by the
/// database's auth hook; we show a friendly line when that happens.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @State private var nonce = ""
    @State private var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            BexsonMark(size: 40)
                .padding(.bottom, 28)
            Text("Bexson")
                .bxType(.greeting)
                .foregroundStyle(Color.bxInk)
            Text("The family notebook.")
                .font(.geist(17, relativeTo: .body))
                .foregroundStyle(Color.bxMuted)
                .padding(.top, 6)

            if model.authState == .notAllowed {
                Text("This app is private to one family.")
                    .font(.geist(17, .medium, relativeTo: .body))
                    .foregroundStyle(Color.bxInk)
                    .padding(.top, 28)
                Text("If you're a parent here, sign in with the Apple ID on the family list and choose Share My Email.")
                    .font(.geist(15, relativeTo: .subheadline))
                    .foregroundStyle(Color.bxMuted)
                    .padding(.top, 6)
            } else if let message = model.authMessage {
                Text(message)
                    .font(.geist(15, relativeTo: .subheadline))
                    .foregroundStyle(Color.bxDueOverdue)
                    .padding(.top, 28)
            }

            Spacer()

            SignInWithAppleButton(.signIn) { request in
                let raw = Self.randomNonce()
                nonce = raw
                request.requestedScopes = [.fullName, .email]
                request.nonce = Self.sha256(raw)
            } onCompletion: { result in
                handle(result)
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 54)
            .clipShape(Capsule())
            .disabled(isWorking)
            .opacity(isWorking ? 0.6 : 1)

            Text("Pick “Share My Email” so Bexson knows it's you.")
                .font(.geistMono(12, relativeTo: .caption))
                .foregroundStyle(Color.bxMuted)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .padding(.top, 14)
                .padding(.bottom, 24)
        }
        .padding(.horizontal, Spacing.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.bxBg.ignoresSafeArea())
    }

    private func handle(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                model.authMessage = "Sign in didn't work. Please try again."
                return
            }
            isWorking = true
            let nonce = nonce
            Task {
                await model.signInWithApple(idToken: idToken, nonce: nonce)
                isWorking = false
            }
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                model.authMessage = "Sign in didn't work. Please try again."
            }
        }
    }

    static func randomNonce(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var bytes = [UInt8](repeating: 0, count: length)
        let status = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        precondition(status == errSecSuccess, "Unable to generate a nonce")
        return String(bytes.map { charset[Int($0) % charset.count] })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

#Preview("Sign in · Light") {
    PreviewHost { SignInView() }
}

#Preview("Sign in · Dark") {
    PreviewHost(scheme: .dark) { SignInView() }
}
