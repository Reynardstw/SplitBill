import SwiftUI

struct AuthenticationScreen: View {
    @State private var model: AuthenticationViewModel

    init(client: any AuthClient, onAuthenticated: @escaping @MainActor (User) -> Void) {
        _model = State(initialValue: .init(client: client, onAuthenticated: onAuthenticated))
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    Picker("Mode", selection: $model.mode) {
                        ForEach(AuthenticationViewModel.Mode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Account") {
                    if model.mode == .register {
                        TextField("Name", text: $model.displayName)
                            .textContentType(.name)
                    }
                    TextField("Email", text: $model.email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.emailAddress)
                    SecureField("Password (at least 10 characters)", text: $model.password)
                        .textContentType(model.mode == .login ? .password : .newPassword)
                }

                if let message = model.errorMessage {
                    Section {
                        Text(message).foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task { await model.submit() }
                    } label: {
                        if model.isLoading {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            Text(model.mode.rawValue).frame(maxWidth: .infinity)
                        }
                    }
                    .disabled(!model.canSubmit)
                }
            }
            .navigationTitle("SplitBill")
        }
    }
}
