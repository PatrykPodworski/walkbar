/// One line of a walk's samples file.
public enum Event: Equatable, Sendable {
    case sample(at: Instant, status: Status, frame: String)
    case command(at: Instant, name: String, kmh: Double)
    case link(at: Instant, lost: Bool)

    func json(_ timestamps: Timestamps) -> JSON {
        switch self {
        case .sample(let at, let status, let frame):
            return .object([
                ("at", .string(timestamps.text(at, withMilliseconds: true))),
                ("type", .string("sample")),
                ("belt_state", .int(status.beltState)),
                ("speed_kmh", .double(status.speedKmh)),
                ("mode", .int(status.mode)),
                ("seconds", .int(status.seconds)),
                ("distance_km", .double(status.distanceKm)),
                ("steps", .int(status.steps)),
                ("frame", .string(frame)),
            ])
        case .command(let at, let name, let kmh):
            return .object([
                ("at", .string(timestamps.text(at, withMilliseconds: true))),
                ("type", .string("command")),
                ("command", .string(name)),
                ("kmh", .double(kmh)),
            ])
        case .link(let at, let lost):
            return .object([
                ("at", .string(timestamps.text(at, withMilliseconds: true))),
                ("type", .string("link")),
                ("state", .string(lost ? "lost" : "restored")),
            ])
        }
    }

    init?(line: String) {
        guard let record = JSON.parse(line),
              let at = (record["at"] as? String).flatMap(Timestamps.parse),
              let type = record["type"] as? String
        else { return nil }
        switch type {
        case "sample":
            guard let beltState = record["belt_state"] as? Int, let speedKmh = record["speed_kmh"] as? Double,
                  let mode = record["mode"] as? Int, let seconds = record["seconds"] as? Int,
                  let distanceKm = record["distance_km"] as? Double, let steps = record["steps"] as? Int,
                  let frame = record["frame"] as? String
            else { return nil }
            let status = Status(
                beltState: beltState, speedKmh: speedKmh, mode: mode, seconds: seconds, distanceKm: distanceKm, steps: steps
            )
            self = .sample(at: at, status: status, frame: frame)
        case "command":
            guard let name = record["command"] as? String, let kmh = record["kmh"] as? Double else { return nil }
            self = .command(at: at, name: name, kmh: kmh)
        case "link":
            guard let state = record["state"] as? String else { return nil }
            self = .link(at: at, lost: state == "lost")
        default:
            return nil
        }
    }
}
