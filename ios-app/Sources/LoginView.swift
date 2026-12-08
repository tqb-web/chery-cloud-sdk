import SwiftUI

struct LoginView: View {
  @EnvironmentObject private var store: CarStore
  @State private var phone = ""
  @State private var password = ""
  @FocusState private var focus: Field?

  private enum Field: Hashable {
    case phone
    case password
  }

  private var canSubmit: Bool {
    phone.count == 11 && !password.isEmpty && !store.busy
  }

  var body: some View {
    ZStack {
      LinearGradient(
        gradient: Gradient(colors: [Color(red: 0.94, green: 0.95, blue: 1.0), Theme.background]),
        startPoint: .top,
        endPoint: .bottom
      )
      .ignoresSafeArea()

      ScrollView {
        VStack(spacing: 0) {
          logo
            .padding(.top, 56)

          Text("Chery")
            .font(.system(size: 32, weight: .bold))
            .padding(.top, 18)

          Text("登录你的奇瑞账号")
            .font(.subheadline)
            .foregroundColor(.secondary)
            .padding(.top, 6)

          VStack(spacing: 14) {
            phoneField
            passwordField
          }
          .padding(.top, 34)

          if !store.message.isEmpty {
            HStack(alignment: .top, spacing: 8) {
              Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
              Text(store.message)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
              Spacer(minLength: 0)
            }
            .foregroundColor(Color(red: 0.72, green: 0.20, blue: 0.16))
            .padding(12)
            .background(Color(red: 0.98, green: 0.92, blue: 0.91), in: RoundedRectangle(cornerRadius: 12))
            .padding(.top, 16)
          }

          Button(action: submit) {
            HStack(spacing: 8) {
              if store.busy {
                ProgressView().tint(.white)
              }
              Text(store.busy ? "登录中…" : "登录")
                .font(.headline)
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
              canSubmit ? Theme.accent : Theme.accent.opacity(0.35),
              in: RoundedRectangle(cornerRadius: 16)
            )
          }
          .disabled(!canSubmit)
          .padding(.top, 22)

          Text("仅用于本人拥有或已授权的账号和车辆\n登录态加密保存在本机钥匙串")
            .font(.caption2)
            .foregroundColor(.secondary)
            .multilineTextAlignment(.center)
            .lineSpacing(3)
            .padding(.top, 22)
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 40)
      }
    }
    .tint(Theme.accent)
  }

  private var logo: some View {
    ZStack {
      Circle()
        .fill(Theme.accent.opacity(0.10))
        .frame(width: 82, height: 82)
      Image(systemName: "car.fill")
        .font(.system(size: 34, weight: .medium))
        .foregroundColor(Theme.accent)
    }
  }

  private var phoneField: some View {
    fieldRow(icon: "iphone", focused: focus == .phone) {
      TextField("手机号", text: $phone)
        .keyboardType(.numberPad)
        .textContentType(.telephoneNumber)
        .focused($focus, equals: .phone)
        .submitLabel(.next)
        .onSubmit { focus = .password }
    }
  }

  private var passwordField: some View {
    fieldRow(icon: "lock", focused: focus == .password) {
      SecureField("密码", text: $password)
        .textContentType(.password)
        .focused($focus, equals: .password)
        .submitLabel(.go)
        .onSubmit(submit)
    }
  }

  private func fieldRow<Content: View>(
    icon: String, focused: Bool, @ViewBuilder content: () -> Content
  ) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .font(.system(size: 16, weight: .medium))
        .foregroundColor(focused ? Theme.accent : Color.secondary)
        .frame(width: 20)
      content()
        .textInputAutocapitalization(.never)
        .disableAutocorrection(true)
    }
    .padding(.horizontal, 16)
    .frame(height: 54)
    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    .overlay {
      RoundedRectangle(cornerRadius: 14)
        .stroke(
          focused ? Theme.accent.opacity(0.55) : Color.black.opacity(0.05),
          lineWidth: 1
        )
    }
  }

  private func submit() {
    guard canSubmit else { return }
    focus = nil
    Task { await store.login(phone: phone, password: password) }
  }
}
