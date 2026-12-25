import Foundation

// One credential is bound to one exact endpoint and model. Never put it in
// Preferences, logs, the URL, crash messages or the vocabulary store.
struct AgentConnection:Codable, Equatable, Sendable {
    static let openAI = "https://api.openai.com/v1/chat/completions"
    static let maxQuestion = 600
    let endpoint:URL
    let model:String
    private let token:String

    enum Failure:Error, LocalizedError {
        case address, model, token, storage, changed, question, denied, limited, network, response, large
        var errorDescription:String? {
            switch self {
            case .address: "Enter a full HTTPS endpoint without credentials, query or fragment."
            case .model: "Enter a model or agent ID."
            case .token: "Enter a valid access key without spaces."
            case .storage: "Can’t access the shared Keychain. Unlock your device and try again."
            case .changed: "The connection changed. Close Ask and reopen it."
            case .question: "Enter a question of up to 600 characters."
            case .denied: "Check your key and model permissions in Ducking."
            case .limited: "Your provider’s limit was reached. Try again later."
            case .network: "Couldn’t reach your agent. Check the connection and endpoint."
            case .response: "No complete text answer. Check the model and Chat Completions endpoint."
            case .large: "The reply is too long. Ask for a shorter answer."
            }
        }
    }

    init(address:String,model:String,token:String) throws {
        let address = address.trimmingCharacters(in:.whitespacesAndNewlines)
        guard address.utf8.count <= 2048, let url = URL(string:address,encodingInvalidCharacters:false),
              url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              !address.contains("\\"), !host.contains("%") else { throw Failure.address }
        let name = model.trimmingCharacters(in:.whitespacesAndNewlines)
        guard (1...180).contains(name.utf8.count), name.rangeOfCharacter(from:.controlCharacters) == nil
        else { throw Failure.model }
        let key = token.trimmingCharacters(in:.whitespacesAndNewlines)
        guard (1...4096).contains(key.utf8.count), key.utf8.allSatisfy({ (33...126).contains($0) })
        else { throw Failure.token }
        self.endpoint = url
        self.model = name
        self.token = key
    }

    func request(_ question:String) throws -> URLRequest {
        let prompt = question.trimmingCharacters(in:.whitespacesAndNewlines)
        guard (1...Self.maxQuestion).contains(prompt.count), prompt.utf8.count <= 8192 else { throw Failure.question }
        var body:[String:Any] = ["model":model, "messages":[["role":"user","content":prompt]], "stream":false]
        if endpoint.absoluteString == Self.openAI {
            body["store"] = false
            body["max_completion_tokens"] = 1024
        }
        var request = URLRequest(url:endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject:body)
        return request
    }

    private struct Reply:Decodable {
        struct Choice:Decodable {
            struct Message:Decodable { let content:String? }
            let message:Message
            let finish_reason:String?
        }
        let choices:[Choice]
    }

    func answer(_ question:String, using session:URLSession = AgentTransport.client) async throws -> String {
        let request = try request(question)
        try Task.checkCancellation()
        let (bytes,response) = try await session.bytes(for:request)
        guard let http = response as? HTTPURLResponse, http.url == endpoint else { throw Failure.network }
        switch http.statusCode {
        case 200: break
        case 401,403: throw Failure.denied
        case 429: throw Failure.limited
        case 400,404,422: throw Failure.response
        default: throw Failure.network
        }
        let limit = 64 * 1024
        guard response.expectedContentLength <= limit else { throw Failure.large }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Failure.large }
            data.append(byte)
        }
        try Task.checkCancellation()
        guard let first = (try? JSONDecoder().decode(Reply.self,from:data))?.choices.first,
              first.finish_reason == nil || first.finish_reason == "stop",
              let text = first.message.content?.trimmingCharacters(in:.whitespacesAndNewlines),
              !text.isEmpty else { throw Failure.response }
        guard text.count <= 4000 else { throw Failure.large }
        return text
    }
}

final class AgentTransport:NSObject, URLSessionTaskDelegate {
    static let client:URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.urlCredentialStorage = nil
        c.urlCache = nil
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 45
        return URLSession(configuration:c,delegate:AgentTransport(),delegateQueue:nil)
    }()
    // Even a same-origin redirect could replay a private question to another service.
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest, completionHandler:@escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

#if os(iOS)
import Security
import SwiftUI

enum AgentVault {
    private static var item:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrAccessGroup as String:"group.com.yajasmalhotra.ducking",
         kSecAttrService as String:"com.yajasmalhotra.ducking.agent",
         kSecAttrAccount as String:"connection"]
    }

    static func load() throws -> AgentConnection? {
        var query = item
        query[kSecReturnData as String] = true
        var result:CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary,&result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let connection = try? JSONDecoder().decode(AgentConnection.self,from:data)
        else { throw AgentConnection.Failure.storage }
        return connection
    }

    static func save(_ connection:AgentConnection) throws {
        let values:[String:Any] = [kSecValueData as String:try JSONEncoder().encode(connection),
                                   kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(item as CFDictionary,values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(item.merging(values) { _,v in v } as CFDictionary,nil)
        }
        guard status == errSecSuccess else { throw AgentConnection.Failure.storage }
    }

    static func remove() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AgentConnection.Failure.storage }
    }
}

struct AgentPanel:View {
    let fullAccess:Bool
    let settings:Preferences
    let close:()->Void
    let insert:(String)->Void
    @State private var connection:AgentConnection?
    @State private var question = ""
    @State private var answer = ""
    @State private var error:String?
    @State private var request:UUID?

    var body:some View {
        Group {
            if let connection, request == nil, answer.isEmpty, error == nil {
                PanelQuery(text:question,settings:settings,agentHost:connection.endpoint.host,cancel:close) { text in
                    guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
                    question = text
                    request = UUID()
                }
            } else {
                VStack(spacing:6) {
                    HStack {
                        Button(action:close) {
                            Image(systemName:"chevron.left").frame(width:44,height:44).contentShape(Rectangle())
                        }.accessibilityLabel("Back to tools")
                        Text(connection?.endpoint.host ?? "Ask your agent").font(.subheadline.weight(.medium))
                            .lineLimit(1).truncationMode(.middle).frame(maxWidth:.infinity)
                        if connection != nil {
                            Button(request == nil ? "Edit" : "Stop") {
                                request = nil
                                answer = ""
                                error = nil
                            }.frame(minWidth:44,minHeight:44)
                        } else { Color.clear.frame(width:44,height:44) }
                    }
                    if request != nil {
                        ProgressView("Asking…").frame(maxWidth:.infinity,maxHeight:.infinity)
                    } else if let error {
                        Text(error).multilineTextAlignment(.center)
                            .frame(maxWidth:.infinity,maxHeight:.infinity)
                    } else if !answer.isEmpty {
                        ScrollView {
                            Text(verbatim:answer).frame(maxWidth:.infinity,alignment:.leading)
                                .padding(.vertical,6)
                        }
                        .scrollEdgeEffectHidden()
                        Button { insert(answer) } label: {
                            Label("Insert",systemImage:"text.insert")
                                .foregroundStyle(.white).frame(maxWidth:.infinity,minHeight:32)
                        }.buttonStyle(.glassProminent)
                    }
                }
                .padding(.horizontal,14).padding(.bottom,8)
            }
        }
        .onAppear {
            guard fullAccess else {
                error = "Enable Allow Full Access in iOS Keyboard settings to ask your agent."
                return
            }
            do {
                connection = try AgentVault.load()
                if connection == nil { error = "Connect an agent in Ducking → Personalize keyboard → AI agent." }
            } catch { self.error = AgentConnection.Failure.storage.localizedDescription }
        }
        .task(id:request) {
            guard fullAccess, let connection, let id = request else { return }
            do {
                guard try AgentVault.load() == connection else { throw AgentConnection.Failure.changed }
                let reply = try await connection.answer(question)
                guard !Task.isCancelled, request == id else { return }
                guard try AgentVault.load() == connection else { throw AgentConnection.Failure.changed }
                answer = reply
            } catch {
                guard !Task.isCancelled, request == id else { return }
                self.error = (error as? AgentConnection.Failure ?? .network).localizedDescription
            }
            request = nil
        }
    }
}
#endif
