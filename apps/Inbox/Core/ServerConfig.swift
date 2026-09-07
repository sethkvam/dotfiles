import Foundation
struct ServerConfig: Decodable { let csrf_token: String; let capabilities: [String]? }
