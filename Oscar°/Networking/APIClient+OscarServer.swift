import Foundation
import HTTPTypes
import OpenAPIRuntime

extension APIClient {
  private static let assetByteLimit = 64 * 1024 * 1024

  static let oscarServerConfiguration = Configuration(dateTranscoder: OscarServerDateTranscoder())

  enum ServerProfile {
    case standard
    case snapshot
  }

  private func client(for profile: ServerProfile) -> Client {
    switch profile {
    case .standard: oscarServer
    case .snapshot: oscarServerSnapshot
    }
  }

  func radarFrames(region: String, profile: ServerProfile = .standard) async throws
    -> Components.Schemas.RadarFramesResponse
  {
    switch try await client(for: profile).getRadarFrames(.init(path: .init(region: region))) {
    case .ok(let ok): return try ok.body.json
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func cloudFrames() async throws -> Components.Schemas.RadarFramesResponse? {
    switch try await oscarServer.getCloudFrames(.init()) {
    case .ok(let ok): return try ok.body.json
    case .undocumented(let statusCode, _):
      if statusCode == 404 || statusCode == 503 { return nil }
      throw URLError(.badServerResponse)
    }
  }

  func modelFrames(model: String, profile: ServerProfile = .standard) async throws
    -> Components.Schemas.ModelFramesResponse
  {
    switch try await client(for: profile).getModelFrames(.init(path: .init(model: model))) {
    case .ok(let ok): return try ok.body.json
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func radarMotion(region: String, profile: ServerProfile = .standard) async throws
    -> Components.Schemas.MotionResponse
  {
    switch try await client(for: profile).getRadarMotion(.init(path: .init(region: region))) {
    case .ok(let ok): return try ok.body.json
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func cloudMotion() async throws -> Components.Schemas.MotionResponse {
    switch try await oscarServer.getCloudMotion(.init()) {
    case .ok(let ok): return try ok.body.json
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func modelMotion(model: String) async throws -> Components.Schemas.MotionResponse {
    switch try await oscarServer.getModelMotion(.init(path: .init(model: model))) {
    case .ok(let ok): return try ok.body.json
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func radarGrid(region: String, key: String) async throws -> Data? {
    let output = try await oscarServer.getRadarGrid(
      .init(path: .init(region: region, key: key), query: .init(format: .raw)))
    switch output {
    case .ok(let ok):
      return try await Data(collecting: ok.body.binary, upTo: Self.assetByteLimit)
    case .undocumented(let statusCode, _):
      if statusCode == 404 { return nil }
      throw URLError(.badServerResponse)
    }
  }

  func radarSnowTerrain(region: String) async throws -> Data {
    switch try await oscarServer.getRadarSnowTerrain(.init(path: .init(region: region))) {
    case .ok(let ok):
      return try await Data(collecting: ok.body.binary, upTo: Self.assetByteLimit)
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func radarSnowRelief(region: String) async throws -> Data {
    switch try await oscarServer.getRadarSnowRelief(.init(path: .init(region: region))) {
    case .ok(let ok):
      return try await Data(collecting: ok.body.binary, upTo: Self.assetByteLimit)
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func radarCoverage(region: String) async throws -> Data? {
    switch try await oscarServer.getRadarCoverage(.init(path: .init(region: region))) {
    case .ok(let ok):
      return try await Data(collecting: ok.body.binary, upTo: Self.assetByteLimit)
    case .undocumented(let statusCode, _):
      if statusCode == 404 { return nil }
      throw URLError(.badServerResponse)
    }
  }

  func radarSnowField(region: String, key: String) async throws -> Data {
    switch try await oscarServer.getRadarSnowField(.init(path: .init(region: region, key: key))) {
    case .ok(let ok):
      return try await Data(collecting: ok.body.binary, upTo: Self.assetByteLimit)
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func cloudGrid(key: String) async throws -> Data {
    switch try await oscarServer.getCloudGrid(.init(path: .init(key: key), query: .init(format: .raw))) {
    case .ok(let ok):
      return try await Data(collecting: ok.body.binary, upTo: Self.assetByteLimit)
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func modelGrid(model: String, key: String, variable: String) async throws -> Data? {
    let output = try await oscarServer.getModelGrid(
      .init(path: .init(model: model, key: key, variable: variable)))
    switch output {
    case .ok(let ok):
      return try await Data(collecting: ok.body.image_webp, upTo: Self.assetByteLimit)
    case .undocumented(let statusCode, _):
      if statusCode == 404 { return nil }
      throw URLError(.badServerResponse)
    }
  }

  func radarTile(
    region: String, key: String, z: Int, x: Int, y: Int, profile: ServerProfile = .standard
  ) async throws -> Data {
    let output = try await client(for: profile).getRadarTile(
      .init(path: .init(region: region, key: key, z: z, x: x, y: y)))
    switch output {
    case .ok(let ok):
      return try await Data(collecting: ok.body.image_webp, upTo: Self.assetByteLimit)
    case .undocumented(204, _): return Data()
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func modelTile(
    model: String, key: String, variable: String, z: Int, x: Int, y: Int,
    profile: ServerProfile = .standard
  ) async throws -> Data {
    let output = try await client(for: profile).getModelTile(
      .init(path: .init(model: model, key: key, variable: variable, z: z, x: x, y: y)))
    switch output {
    case .ok(let ok):
      return try await Data(collecting: ok.body.image_webp, upTo: Self.assetByteLimit)
    case .undocumented(204, _): return Data()
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func basemapTile(
    version: String, style: String, z: Int, x: Int, y: Int, profile: ServerProfile = .standard
  ) async throws -> Data {
    let output = try await client(for: profile).getBasemapTile(
      .init(path: .init(version: version, style: style, z: z, x: x, y: y)))
    switch output {
    case .ok(let ok):
      return try await Data(collecting: ok.body.image_webp, upTo: 2 * 1024 * 1024)
    case .undocumented(let status, _): throw URLError(status == 404 ? .fileDoesNotExist : .badServerResponse)
    }
  }

  func colormap(id: String, profile: ServerProfile = .standard) async throws -> Data {
    switch try await client(for: profile).getColormap(.init(path: .init(id: id))) {
    case .ok(let ok):
      return try await Data(collecting: ok.body.binary, upTo: Self.assetByteLimit)
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func windField(
    model: String, key: String, z: Int, x: Int, y: Int, samples: Int
  ) async throws -> Components.Schemas.WindFieldTile {
    let output = try await oscarServer.getWindField(
      .init(path: .init(model: model, key: key, z: z, x: x, y: y), query: .init(samples: samples)))
    switch output {
    case .ok(let ok): return try ok.body.json
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func stormCells(region: String, profile: ServerProfile = .standard) async throws
    -> Components.Schemas.StormCellCollection
  {
    switch try await client(for: profile).getRadarCells(.init(path: .init(region: region))) {
    case .ok(let ok): return try ok.body.json
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func getClimateTmax(_ query: Operations.getClimateTmax.Input.Query) async throws
    -> Components.Schemas.ClimateTmaxResponse
  {
    let output: Operations.getClimateTmax.Output
    do {
      output = try await oscarServerClimate.getClimateTmax(.init(query: query))
    } catch {
      throw Self.climateProxyError(error)
    }
    switch output {
    case .ok(let ok): return try ok.body.json
    case .tooManyRequests(let busy):
      let seconds = min(max(busy.headers.Retry_hyphen_After ?? 5, 1), 30)
      throw ClimateProxyError.busy(retryAfter: TimeInterval(seconds))
    case .badRequest, .undocumented: throw ClimateProxyError.down
    }
  }

  func submitFeedback(_ feedback: Components.Schemas.FeedbackRequest) async throws
    -> Components.Schemas.FeedbackResponse
  {
    switch try await oscarServerSnapshot.submitFeedback(.init(body: .json(feedback))) {
    case .created(let created): return try created.body.json
    case .tooManyRequests: throw FeedbackError.rateLimited
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  func feedbackStatus(id: UUID) async throws -> Components.Schemas.FeedbackStatusValue? {
    switch try await oscarServer.getFeedbackStatus(.init(path: .init(id: id.uuidString.lowercased()))) {
    case .ok(let ok): return try ok.body.json.status
    case .notFound(let notFound):
      guard try notFound.body.json.reason == .unknown_feedback else { throw URLError(.badServerResponse) }
      return nil
    case .undocumented: throw URLError(.badServerResponse)
    }
  }

  static func climateProxyError(_ error: any Error) -> any Error {
    if Task.isCancelled { return CancellationError() }
    if (error as? ClientError)?.response?.status.code == 429 {
      return ClimateProxyError.busy(retryAfter: 5)
    }
    let cause = (error as? ClientError)?.underlyingError ?? error
    if cause is CancellationError { return cause }
    guard let code = (cause as? URLError)?.code else { return ClimateProxyError.down }
    switch code {
    case .timedOut:
      return ClimateProxyError.busy(retryAfter: 5)
    case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
      return ClimateProxyError.offline
    case .cancelled:
      return CancellationError()
    default:
      return ClimateProxyError.down
    }
  }
}

enum ClimateProxyError: Error, Equatable {
  case busy(retryAfter: TimeInterval)
  case down
  case offline
}

enum FeedbackError: Error {
  case rateLimited
  case unauthorized
}

struct OscarServerDateTranscoder: DateTranscoder {
  func encode(_ date: Date) throws -> String { PrecipSeriesDate.string(from: date) }

  func decode(_ string: String) throws -> Date {
    guard let date = PrecipSeriesDate.parse(string) else {
      throw DecodingError.dataCorrupted(
        .init(codingPath: [], debugDescription: "Unparseable oscar-server date: \(string)"))
    }
    return date
  }
}
