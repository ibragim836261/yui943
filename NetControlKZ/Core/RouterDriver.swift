import Foundation

/// A router control implementation backed by a real, documented interface.
protocol RouterDriver {
    var kind: RouterControlKind { get }
    var supportsSchedules: Bool { get }
    func connect() async throws -> String
    func loadDevices() async throws -> [RouterDevice]
    func setBlocked(mac: String, name: String, blocked: Bool) async throws
    func loadSchedules() async throws -> [String]
    func assignSchedule(_ schedule: String, mac: String, name: String) async throws
}
