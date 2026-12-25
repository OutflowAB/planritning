import AVFoundation
import SwiftUI

/// The office's own account, the same as on the web. The code is for whoever would rather not write the password.
struct SignInView: View {
    let sync: Sync
    /// There is a scan that is sent as soon as this is done.
    var sendsAfter = false
    var onDone: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var address = ""
    @State private var message: String?
    @State private var isBusy = false
    @State private var isReadingCode = false
    @State private var canRead: Bool?
    @FocusState private var field: Field?
    private enum Field { case email, password, address }

    var body: some View {
        NavigationStack {
            RitbyPage(top: 0) {
                RitbyHeading(isReadingCode ? "Skanna koden" : "Logga in")
                    .contentTransition(.opacity)
                Text(isReadingCode ? "Öppna Skannare på datorn, tryck på Koppla telefon och välj att skanna en kod." : "Samma e-post och lösenord som på webben.")
                    .foregroundStyle(Color.ritbySoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                Group {
                    if isReadingCode { reader } else { account }
                }
                .padding(.top, 24)
                Spacer(minLength: 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Stäng", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .tint(Color.ritbyInk)
        .presentationBackground { RitbyGround() }
        .interactiveDismissDisabled(isBusy)
        .onAppear {
            email = sync.email
            address = sync.address
            field = email.isEmpty ? .email : .password
        }
    }

    private var account: some View {
        VStack(spacing: 10) {
            TextField("E-post", text: $email, prompt: .hint("E-post"))
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($field, equals: .email)
                .onSubmit { field = .password }
                .modifier(RitbyField(isActive: field == .email))
            SecureField("Lösenord", text: $password, prompt: .hint("Lösenord"))
                .textContentType(.password)
                .submitLabel(.go)
                .focused($field, equals: .password)
                .onSubmit(signIn)
                .modifier(RitbyField(isActive: field == .password))
            #if DEBUG
            // For whoever runs the web on a computer of their own, such as http://192.168.1.20:3000.
            TextField("Egen server", text: $address, prompt: .hint("Egen server, bara när du bygger själv"))
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($field, equals: .address)
                .modifier(RitbyField(isActive: field == .address))
            #endif
            trouble
            Button(isBusy ? "Loggar in…" : sendsAfter ? "Logga in och skicka" : "Logga in", action: signIn)
                .buttonStyle(.ritbyMain)
                .disabled(isBusy || email.isEmpty || password.isEmpty)
                .padding(.top, 10)
            Button("Skanna koden i stället") {
                withAnimation { (isReadingCode, message) = (true, nil) }
            }
            .buttonStyle(.ritbyQuiet)
            .disabled(isBusy)
        }
    }

    private var reader: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.ritbyGlass)
                if canRead == true {
                    CodeReader(onFound: read)
                        .clipShape(.rect(cornerRadius: 22, style: .continuous))
                } else if canRead == false {
                    Text("Kameran är avstängd för Ritby. Slå på den i Inställningar, eller logga in med e-post.")
                        .foregroundStyle(Color.ritbySoft)
                        .multilineTextAlignment(.center)
                        .padding(24)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            trouble
            Button("Logga in med e-post") {
                withAnimation { (isReadingCode, message) = (false, nil) }
            }
            .buttonStyle(.ritbyQuiet)
            .disabled(isBusy)
        }
        // The camera is asked for only by whoever wants it.
        .task { canRead = await AVCaptureDevice.requestAccess(for: .video) && CodeReader.canRead }
    }

    @ViewBuilder private var trouble: some View {
        if let message {
            Text(message)
                .foregroundStyle(Color.ritbySignal)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
                .transition(.opacity)
        }
    }

    private func signIn() {
        guard !email.isEmpty, !password.isEmpty else { return }
        sync.address = address
        attempt { try await sync.signIn(email: email, password: password) }
    }

    private func read(_ text: String) {
        guard !isBusy else { return }
        if let link = PairingLink(text) {
            attempt { try await sync.connect(to: link.server, with: .secret(link.secret)) }
        } else {
            message = "Det är inte en kod från Ritby."
        }
    }

    private func attempt(_ how: @escaping () async throws -> Void) {
        guard !isBusy else { return }
        (isBusy, message) = (true, nil)
        Task {
            do {
                try await how()
                password = ""
                dismiss()
                onDone()
            } catch {
                withAnimation { message = error.words }
            }
            isBusy = false
        }
    }
}
