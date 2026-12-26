import Foundation

private final class Stub:URLProtocol {
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        if url.host == "agent.invalid" {
            precondition(request.value(forHTTPHeaderField:"Authorization") == "Bearer test-only")
        } else {
            precondition(["api.openai.com","api.anthropic.com","generativelanguage.googleapis.com"].contains(url.host))
        }
        let path = url.lastPathComponent
        let status = Int(path) ?? 200
        let body:Data
        switch url.host {
        case "api.anthropic.com":
            body = Data(#"{"content":[{"type":"thinking","thinking":"hidden"},{"type":"text","text":"Track 9"}],"stop_reason":"end_turn"}"#.utf8)
        case "generativelanguage.googleapis.com":
            body = Data(#"{"candidates":[{"content":{"parts":[{"text":"hidden","thought":true},{"text":"Track "},{"text":"9"}]},"finishReason":"STOP"}]}"#.utf8)
        default:
            switch path {
            case "oversize": body = Data(repeating:65,count:65537)
            case "tool": body = Data(#"{"choices":[{"message":{"content":null},"finish_reason":"tool_calls"}]}"#.utf8)
            case "partial": body = Data(#"{"choices":[{"message":{"content":"partial"},"finish_reason":"length"}]}"#.utf8)
            case "empty": body = Data("{}".utf8)
            default: body = Data(#"{"choices":[{"message":{"content":"  Track 9  "},"finish_reason":"stop"}]}"#.utf8)
            }
        }
        let response = HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:nil)!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct AgentTests {
    static func localWriting() async throws {
        precondition(DeviceWriting.supports(nil) && DeviceWriting.supports(.builtIn(.reply)))
        precondition(!DeviceWriting.supports(.custom("Shorten")) && !DeviceWriting.supports(.builtIn(.english)))
        for command in DeviceWriting.actions {
            let short = try await DeviceWriting.rewrite(command,selection:"How are you",sentence:true) { instructions,source in
                precondition(instructions.contains(command.sentenceLimit) && source == "How are you")
                return "How are you?"
            }
            precondition(short == "How are you?")
            let result = try await DeviceWriting.rewrite(command,selection:"Selected words") { instructions,source in
                precondition(source == "Selected words" && !instructions.contains(source))
                return "  Preview\n"
            }
            precondition(result == "Preview")
        }
        // Keep the model response independent of the selection's separators.
        // The editor restores them when previewing and applying the result.
        let padded = "\tMeet me \r\n"
        let rewritten = try await DeviceWriting.rewrite(.friendly,selection:padded) { _,source in
            precondition(source.utf8.elementsEqual(padded.utf8))
            return "\n Join me  \n"
        }
        precondition(rewritten == "Join me")
        for text in ["   ",String(repeating:"a",count:401)] {
            do {
                _ = try await DeviceWriting.rewrite(.fix,selection:text) { _,_ in fatalError("invalid selection") }
                fatalError("accepted invalid selection")
            } catch DeviceWriting.Failure.invalid {}
        }
        do {
            _ = try await DeviceWriting.rewrite(.english,selection:"Hello") { _,_ in fatalError("translation") }
            fatalError("accepted translation")
        } catch DeviceWriting.Failure.invalid {}
        for output in ["  ",String(repeating:"b",count:1201)] {
            do {
                _ = try await DeviceWriting.rewrite(.fix,selection:"Hello") { _,_ in output }
                fatalError("invalid rewrite")
            } catch DeviceWriting.Failure.invalid {}
        }
        let cancelled = Task {
            try await DeviceWriting.rewrite(.shorten,selection:"Hello there") { _,_ in
                withUnsafeCurrentTask { $0?.cancel() }
                return "Hello"
            }
        }
        do {
            _ = try await cancelled.value
            fatalError("accepted cancelled result")
        } catch is CancellationError {}
        print("Local writing boundaries and cancellation passed")
    }

    static func nativeProviders(using client:URLSession) async throws {
        var accounts = AgentAccounts()
        let question = "Which platform?"
        for provider in [AgentProvider.openAI,.claude,.gemini] {
            let token = "local-"+provider.rawValue
            let connection = try AgentConnection(provider:provider,model:provider.defaultModel,token:token,custom:"https://wrong.invalid")
            accounts.save(connection)
            let request = try connection.request(question)
            precondition(request.url?.host == provider.host && request.url?.query == nil)
            precondition(!request.url!.absoluteString.contains(token))
            precondition(!String(decoding:request.httpBody!,as:UTF8.self).contains(token))
            let body = try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            let bearer = request.value(forHTTPHeaderField:"Authorization")
            let anthropic = request.value(forHTTPHeaderField:"x-api-key")
            let google = request.value(forHTTPHeaderField:"x-goog-api-key")
            if provider != .gemini {
                precondition(body["model"] as? String == provider.defaultModel)
                precondition(body["messages"] as? [[String:String]] == [["role":"user","content":question]])
            }
            switch provider {
            case .openAI:
                precondition(bearer == "Bearer "+token && anthropic == nil && google == nil)
                precondition(request.url?.absoluteString == AgentConnection.openAI)
                precondition(body["store"] as? Bool == false && body["max_completion_tokens"] as? Int == 1024)
            case .claude:
                precondition(anthropic == token && bearer == nil && google == nil)
                precondition(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
                precondition(request.value(forHTTPHeaderField:"anthropic-version") != nil)
                precondition(body["max_tokens"] as? Int == 1024)
            case .gemini:
                precondition(google == token && bearer == nil && anthropic == nil)
                precondition(request.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/"+provider.defaultModel+":generateContent")
                let inputs = body["contents"] as! [[String:Any]]
                precondition(inputs.count == 1 && inputs[0]["role"] as? String == "user")
                precondition(inputs[0]["parts"] as? [[String:String]] == [["text":question]])
            case .custom: preconditionFailure()
            }
            let reply = try await connection.answer(question,using:client)
            precondition(reply == "Track 9")
            for command in AgentCommand.allCases {
                let prompt = command.prompt("IG I'll be 5 min late.")!
                let sentence = command.prompt("My last sentence",sentence:true)!
                precondition(sentence.contains(command.sentenceLimit) && sentence.hasSuffix("\n\nDraft:\nMy last sentence"))
                precondition(command.prompt(String(repeating:"x",count:400)) != nil)
                precondition(!prompt.contains(command.sentenceLimit))
                precondition((try? connection.request(sentence)) != nil)
                precondition(prompt.hasSuffix("IG I'll be 5 min late."))
                precondition((try? connection.request(prompt)) != nil)
                precondition(command.prompt("   ") == nil && command.prompt(String(repeating:"x",count:401)) == nil)
            }
        }
        for model in ["", "a?key=x", "a:otherMethod", "a/../b", "a%2f", "a#b", "models/id"] {
            precondition((try? AgentConnection(provider:.gemini,model:model,token:"test")) == nil)
        }
        let invalid:[(AgentProvider,String)] = [
            (.claude,#"{"content":[{"type":"text","text":"partial"}],"stop_reason":"max_tokens"}"#),
            (.claude,#"{"content":[{"type":"tool_use"}],"stop_reason":"end_turn"}"#),
            (.claude,#"{"content":[{"type":"text","text":"no"}],"stop_reason":"refusal"}"#),
            (.gemini,#"{"candidates":[{"content":{"parts":[{"text":"partial"}]},"finishReason":"MAX_TOKENS"}]}"#),
            (.gemini,#"{"candidates":[{"content":{"parts":[{"text":"hidden","thought":true}]},"finishReason":"STOP"}]}"#),
            (.gemini,#"{"candidates":[{"content":{"parts":[{"functionCall":{}}]},"finishReason":"STOP"}]}"#),
            (.openAI,#"{"choices":[{"message":{"content":"partial"}}]}"#)
        ]
        for (provider,body) in invalid {
            precondition((try? accounts[provider]!.output(Data(body.utf8))) == nil)
        }
        precondition(accounts.preferred == .gemini && accounts.saved.count == 3)
        try accounts.choose(.openAI)
        let roundtrip = try AgentAccounts.read(JSONEncoder().encode(accounts))
        precondition(roundtrip == accounts)
        accounts.remove(.openAI)
        precondition(accounts.preferred == nil && accounts[.openAI] == nil && accounts.saved.count == 2)
        precondition((try? accounts.choose(.openAI)) == nil)
        for (url,provider) in [(AgentConnection.openAI,AgentProvider.openAI),("https://agent.invalid/ask",.custom)] {
            let legacy = try JSONSerialization.data(withJSONObject:["endpoint":url,"token":"old","model":"legacy"])
            let old = try AgentAccounts.read(legacy)
            precondition(old.preferred == provider && old[provider]?.model == "legacy")
            let mismatched = try JSONSerialization.data(withJSONObject:["endpoint":url,"token":"old","model":"legacy","provider":"claude"])
            precondition((try? AgentAccounts.read(mismatched)) == nil)
        }
        print("OpenAI, Claude and Gemini contracts, writing actions and key migration passed")
    }

    static func main() async throws {
        try await localWriting()
        func search(_ value:String) -> [WritingChoice] {
            ToolSearch(value,target:"Spanish",custom:["Make a Slack update","Replies"]).items.compactMap {
                if case .preview(let choice) = $0 { return choice }
                return nil
            }
        }
        precondition(search("").isEmpty && search("   ").isEmpty)
        precondition(search("translate").contains(.builtIn(.english)))
        precondition(search("SPANISH translation") == [.builtIn(.english)])
        precondition(search("reply") == [.builtIn(.reply)])
        precondition(search("replies") == [.builtIn(.reply),.custom("Replies")])
        precondition(search("slack update") == [.custom("Make a Slack update")])
        precondition(search("voice") == [.builtIn(.cleanup)])
        precondition(search("unknown command").isEmpty)
        func tools(_ query:String, custom:[String] = []) -> ToolSearch {
            ToolSearch(query,target:"Spanish",custom:custom,keys:["Tickets","Tick","Tickets sold"],
                       snippets:["Regards, Alex","Alex"],canReview:true,canGIF:true)
        }
        precondition(tools("").items == [.layout,.keys(["Tickets","Tick","Tickets sold"]),.paste,
                                         .writing,.review,.gifs,.snippet("Regards, Alex"),.snippet("Alex")])
        precondition(tools("  ").suggested == nil && tools("re").suggested == nil)
        precondition(tools("  RePLy  ").suggested == .builtIn(.reply))
        precondition(tools("translate").suggested == .builtIn(.english))
        precondition(tools("spanish translation").suggested == .builtIn(.english))
        let translate = WritingChoice.builtIn(.english)
        precondition(translate.detail(from:nil) == translate.detail(from:"Detect"))
        precondition(translate.detail(from:"French").contains("French"))
        precondition(WritingChoice.custom("Replies").detail(from:nil) != WritingChoice.builtIn(.reply).detail(from:nil))
        precondition(tools("tone").suggested == nil && tools("tone").items.count == 2)
        precondition(tools("replies",custom:["Replies"]).suggested == nil)
        precondition(tools("reply",custom:["reply"]).items.first == .preview(.custom("reply")))
        precondition(tools("reply",custom:["reply"]).suggested == nil)
        precondition(tools("endly").suggested == nil)
        precondition(tools("fix spelling").suggested == .builtIn(.fix))
        precondition(tools("tick").items == [.keys(["Tick","Tickets","Tickets sold"])])
        precondition(tools("alex").items == [.snippet("Alex"),.snippet("Regards, Alex")])
        precondition(tools("left hand").items == [.layout] && tools("width").items == [.layout])
        precondition(tools("clipboard").items == [.paste])
        precondition(tools("giphy").items == [.gifs])
        precondition(ToolSearch("giphy",target:"Spanish",custom:[]).items.isEmpty)
        precondition(ToolSearch("quick fix",target:"Spanish",custom:[]).items.isEmpty)
        let samples = ["outside","outgoing","far outpost","far\r\nout","out","à côté","cafe\u{301}", "🇨🇦\tOut"]
        func found(_ query:String) -> [String] {
            ToolSearch(query,target:"English",custom:[],snippets:samples).items.compactMap {
                if case .snippet(let text) = $0 { return text }
                return nil
            }
        }
        precondition(found("OUT") == ["out","far\r\nout","🇨🇦\tOut","outside","outgoing","far outpost"])
        precondition(found("out fa") == ["far outpost","far\r\nout"])
        precondition(found("ar out") == ["far outpost","far\r\nout"])
        precondition(found("café") == ["cafe\u{301}"])
        precondition(found("🇨🇦") == ["🇨🇦\tOut"])
        precondition(found("côté à") == ["à côté"])
        precondition(tools("paris").items.isEmpty && tools("25 usd to eur").items.isEmpty)
        print("Local command ranking and writing preview checks passed")
        let fields = SmartPaste.fields("Booking ID: ABC1234 on January 14, 2027. Tracking number 1Z1234567890123456")
        precondition(fields.contains("ABC1234") && fields.contains("1Z1234567890123456") && fields.count >= 3)
        precondition(SmartPaste.fields("Your verification code is 123456").isEmpty)
        precondition(AgentCommand.english.prompt("hello",from:"English",to:"French")!.contains("English to French"))
        precondition(AgentCommand.cleanup.prompt("um hello",style:"lowercase")!.contains("lowercase"))
        precondition(AgentCommand.fix.prompt("text",custom:"Short update")!.hasPrefix("Short update"))
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        let client = URLSession(configuration:config,delegate:AgentTransport(),delegateQueue:nil)
        defer { client.invalidateAndCancel() }
        try await nativeProviders(using:client)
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
