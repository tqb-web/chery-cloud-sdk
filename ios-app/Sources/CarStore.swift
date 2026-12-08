import Foundation
import CheryVehicleSDK

struct VehicleItem: Identifiable {
  let vin: String
  let platform: String
  let name: String

  var id: String { vin }

  /// platform 0/1/2 对应 ntsp/dtsp/stsp，必须与车辆一致。
  var protocolName: String {
    switch platform {
    case "1": return "dtsp"
    case "2": return "stsp"
    default: return "ntsp"
    }
  }
}

struct TyreItem: Identifiable {
  let position: String
  let pressure: String
  let temperature: String
  let status: String

  var id: String { position }

  var title: String {
    switch position {
    case "front_left": return "左前"
    case "front_right": return "右前"
    case "rear_left": return "左后"
    case "rear_right": return "右后"
    default: return position
    }
  }

  var isWarning: Bool { status == "warning" }
  var isUnknown: Bool { status == "unknown" }
}

struct CarSnapshot {
  var online = false
  var totalRange = "—"
  var batteryPercent: Double?
  var batteryRange = "—"
  var fuelPercent: Double?
  var fuelRange = "—"
  var odometer = "—"
  var locked: Bool?
  var windowClosed: Bool?
  var tailgateClosed: Bool?
  var airOn: Bool?
  var updatedAt: Date?
}

@MainActor
final class CarStore: ObservableObject {
  @Published var loggedIn = false
  @Published var vehicles: [VehicleItem] = []
  @Published var selectedVehicle: VehicleItem?
  @Published var tyres: [TyreItem] = []
  @Published var tyreWarning: Bool?
  @Published var snapshot = CarSnapshot()
  @Published var busy = false
  @Published var message = ""
  @Published var restoring = true

  private var client: CheryClient?
  private var restored = false
  private static let intFormatter: NumberFormatter = {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.maximumFractionDigits = 0
    return formatter
  }()

  func login(phone: String, password: String) async {
    guard !busy else { return }
    busy = true
    message = ""
    defer { busy = false }
    do {
      let instance = try CheryClient(config: .bundled())
      try await instance.login(phone: phone, password: password)
      client = instance
      loggedIn = true
      saveSession(await instance.exportSession())
      try await loadVehicles()
    } catch {
      message = describe(error)
    }
  }

  /// 启动时从 Keychain 恢复登录态；token 失效会自动退回登录页。
  func restore() async {
    guard !restored else { return }
    restored = true
    defer { restoring = false }
    guard let data = SessionVault.load() else { return }
    guard let session = try? JSONDecoder().decode(Session.self, from: data),
      let instance = try? CheryClient(config: .bundled())
    else {
      SessionVault.clear()
      return
    }
    do {
      try await instance.importSession(session)
    } catch {
      SessionVault.clear()
      return
    }
    client = instance
    loggedIn = true
    do {
      try await loadVehicles()
    } catch {
      handle(error)
    }
  }

  func logout() {
    if let client {
      Task { try? await client.clearSession() }
    }
    SessionVault.clear()
    client = nil
    loggedIn = false
    vehicles = []
    selectedVehicle = nil
    tyres = []
    tyreWarning = nil
    snapshot = CarSnapshot()
    message = ""
  }

  func loadVehicles() async throws {
    guard let client else { return }
    let cars = try await client.vehicles()
    vehicles = cars.compactMap { car in
      let vin = car["vin"].text
      guard !vin.isEmpty else { return nil }
      let name = car["vehicleName"].text
      return VehicleItem(
        vin: vin,
        platform: car["platform"].text,
        name: name.isEmpty ? "车辆 \(vin.suffix(6))" : name
      )
    }
    if selectedVehicle == nil {
      selectedVehicle = vehicles.first
    }
    await persistSession()
  }

  func refresh(_ vehicle: VehicleItem) async {
    guard let client, !busy else { return }
    busy = true
    message = ""
    defer { busy = false }
    do {
      let state = try await client.state(vin: vehicle.vin)
      snapshot = makeSnapshot(from: state, platform: vehicle.protocolName)

      let health = try VehicleHealth.normalize(state, protocolName: vehicle.protocolName)
      tyres = (health["tyres"].array ?? []).map { tyre in
        TyreItem(
          position: tyre["position"].text,
          pressure: readable(tyre["pressure_kpa"], unit: "kPa"),
          temperature: readable(tyre["temperature_c"], unit: "°C"),
          status: tyre["status"].text
        )
      }
      if case .bool(let warning) = health["tyre_warning"] {
        tyreWarning = warning
      } else {
        tyreWarning = nil
      }
      await persistSession()
    } catch {
      handle(error)
    }
  }

  func lock(_ vehicle: VehicleItem) async {
    guard let client, !busy else { return }
    busy = true
    message = ""
    defer { busy = false }
    do {
      let ticket = try await client.lock(vin: vehicle.vin)
      let receipt = try await client.waitForCommand(ticket)
      message = "锁车：\(receipt.status)"
      await persistSession()
    } catch {
      handle(error)
    }
  }

  /// 闪灯鸣笛、关窗等命名控制。默认不走实验开关，失败会原样显示。
  func runControl(_ vehicle: VehicleItem, action: String, params: [String: JSON] = [:], title: String) async {
    guard let client, !busy else { return }
    busy = true
    message = ""
    defer { busy = false }
    do {
      let ticket = try await client.submitUnverified(action: action, params: params, vin: vehicle.vin)
      let receipt = try await client.waitForCommand(ticket)
      message = "\(title)：\(receipt.status)"
      await persistSession()
    } catch {
      handle(error)
    }
  }

  var tyreSummary: String {
    guard let warning = tyreWarning else { return "未知" }
    return warning ? "有告警" : "正常"
  }

  private func makeSnapshot(from state: JSON, platform: String) -> CarSnapshot {
    var result = CarSnapshot()
    result.online = true
    result.updatedAt = Date()

    let total = number(state["mileageSurplus"])
    let electric = number(state["electricitymileage"])
    let battery = number(state["electricitySurplus"])
    let fuel = number(state["oilSurplus"])

    result.totalRange = intText(total)
    result.batteryPercent = battery
    result.batteryRange = intText(electric)
    result.fuelPercent = fuel
    if let total, let electric {
      result.fuelRange = intText(max(0, total - electric))
    }

    if let odometer = number(state["odometer"]) {
      result.odometer = intText(odometer)
    }

    if let lock = number(state["doorLock"]) {
      result.locked = lock == 0
    }
    if let trunk = number(state["trunkDoor"]) {
      result.tailgateClosed = trunk == 0
    }
    if let window = number(state["windowStatus"]) {
      result.windowClosed = window == 0
    }
    // 0 开 / 1 关 是奇瑞通用摘要口径，其他平台不强行解释。
    if platform != "stsp", let air = number(state["airState"]) {
      result.airOn = air == 0
    }
    return result
  }

  private func number(_ value: JSON) -> Double? {
    let number: Double
    switch value {
    case .number(let value):
      number = value
    case .string(let text):
      guard let parsed = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
      number = parsed
    default:
      return nil
    }
    guard number.isFinite, number >= 0 else { return nil }
    if [65535, 4294967295, 281474976710655].contains(number) { return nil }
    return number
  }

  private func intText(_ value: Double?) -> String {
    guard let value else { return "—" }
    return Self.intFormatter.string(from: NSNumber(value: value)) ?? "—"
  }

  private func readable(_ value: JSON, unit: String) -> String {
    let text = value.text
    return text.isEmpty ? "未知" : "\(text) \(unit)"
  }

  /// token 刷新后重新导出，避免重启后用到旧的 refreshToken。
  private func persistSession() async {
    guard let client else { return }
    saveSession(await client.exportSession())
  }

  private func saveSession(_ session: Session) {
    guard let data = try? JSONEncoder().encode(session) else { return }
    SessionVault.save(data)
  }

  private func handle(_ error: Error) {
    if let cheryError = error as? CheryError, case .authentication = cheryError {
      logout()
      message = "登录已过期，请重新登录"
    } else {
      message = describe(error)
    }
  }

  private func describe(_ error: Error) -> String {
    if let cheryError = error as? CheryError {
      return cheryError.description
    }
    return error.localizedDescription
  }
}
