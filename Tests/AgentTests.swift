import Foundation

private final class Stub:URLProtocol {
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        precondition(url.host == "agent.invalid")
        precondition(request.value(forHTTPHeaderField:"Authorization") == "Bearer test-only")
        let path = url.lastPathComponent
        let status = Int(path) ?? 200
        let body:Data
        switch path {
        case "oversize": body = Data(repeating:65,count:65537)
        case "tool": body = Data(#"{"choices":[{"message":{"content":null},"finish_reason":"tool_calls"}]}"#.utf8)
        case "partial": body = Data(#"{"choices":[{"message":{"content":"partial"},"finish_reason":"length"}]}"#.utf8)
        case "empty": body = Data("{}".utf8)
        default: body = Data(#"{"choices":[{"message":{"content":"  Track 9  "},"finish_reason":"stop"}]}"#.utf8)
        }
        let response = HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:nil)!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct AgentTests {
    static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        let client = URLSession(configuration:config,delegate:AgentTransport(),delegateQueue:nil)
        defer { client.invalidateAndCancel() }
        func agent(_ address:String, key:String = "test-only") throws -> AgentConnection {
            try AgentConnection(address:address,model:"reader",token:key)
        }
        let base = "https://agent.invalid/"
        for address in ["http://agent.invalid", "https://me@agent.invalid","https://agent.invalid?key=a",
                        "https://agent.invalid/#bad","https://bad host", "https:///path"] {
            precondition((try? agent(address)) == nil)
        }
        for key in ["","bad key","bad\r\ninjection"] { precondition((try? agent(base,key:key)) == nil) }
        let connection = try agent(base+"v1/chat/completions")
        let roundtrip = try JSONDecoder().decode(AgentConnection.self,from:JSONEncoder().encode(connection))
        precondition(roundtrip == connection)
        precondition((try? connection.request("  ")) == nil)
        precondition((try? connection.request(String(repeating:"a",count:601))) == nil)
        let request = try connection.request("  Which platform? ")
        precondition(request.httpMethod == "POST" && request.url == connection.endpoint)
        let body = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
        precondition(Set(body.keys) == ["model","messages","stream"])
        precondition(body["messages"] as? [[String:String]] == [["role":"user","content":"Which platform?"]])
        let direct = try agent(AgentConnection.openAI).request("test")
        let data = try JSONSerialization.jsonObject(with:direct.httpBody!) as! [String:Any]
        precondition(data["store"] as? Bool == false)
        let reply = try await connection.answer("Which platform?",using:client)
        precondition(reply == "Track 9")
        let failures:[String:AgentConnection.Failure] = ["401":.denied,"429":.limited,"302":.network,
            "500":.network,"empty":.response,"partial":.response,"tool":.response,"oversize":.large]
        for (path,failure) in failures {
            do {
                _ = try await agent(base+path).answer("test",using:client)
                preconditionFailure("accepted "+path)
            } catch let error as AgentConnection.Failure { precondition(error == failure) }
        }
        let task = client.dataTask(with:request)
        AgentTransport().urlSession(client,task:task,willPerformHTTPRedirection:
            HTTPURLResponse(url:connection.endpoint,statusCode:307,httpVersion:nil,headerFields:nil)!,
            newRequest:request) { precondition($0 == nil) }
        task.cancel()
        print("Agent request isolation, transport, response and failure tests passed")
    }
}
