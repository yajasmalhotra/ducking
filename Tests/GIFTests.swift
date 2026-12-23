import Foundation

// All traffic terminates inside this process. The image is a one-pixel
// transparent test fixture. No GIPHY account or live media is needed.
private final class Stub:URLProtocol {
    static let image = Data(base64Encoded:"R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==")!
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let code = url.absoluteString.contains("limited") ? 429 :
                   url.absoluteString.contains("invalid") ? 403 : 200
        let body = Data(#"{"data":[{"id":"A","title":"One","images":{"fixed_width_small":{"url":"https://media.giphy.com/a.gif?x=1&y=b","size":"35"},"downsized":{"url":"https://media.giphy.com/b.gif"}}},{"id":"B","images":{}}],"pagination":{"total_count":38}}"#.utf8)
        let response = HTTPURLResponse(url:url,statusCode:code,httpVersion:nil,headerFields:nil)!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:url.pathExtension == "gif" ? Self.image : body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct GIFTests {
    static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        let trending = try Giphy.searchURL(key:"mock",query:"",offset:0)
        precondition(trending.path == "/v1/gifs/trending")
        let query = "C++ & cats 🐈?"
        let search = try Giphy.searchURL(key:"mock",query:query,offset:12)
        let items = URLComponents(url:search,resolvingAgainstBaseURL:false)!.queryItems!
        precondition(search.path == "/v1/gifs/search" && search.absoluteString.contains("C%2B%2B"))
        precondition(items.first(where:{$0.name == "q"})?.value == query)
        precondition(items.first(where:{$0.name == "offset"})?.value == "12")
        let page = try await Giphy.page(key:"mock",query:query,offset:0,using:session)
        precondition(page.data.map(\.id) == ["A","B"] && page.pagination?.total_count == 38)
        let images = page.data[0].images
        precondition(images.preview?.url.query == "x=1&y=b" && images.copy?.url.lastPathComponent == "b.gif")
        let data = try await Giphy.gif(images.copy,preview:false,using:session)
        precondition(data == Stub.image)
        for key in ["", "invalid","limited"] {
            do {
                _ = try await Giphy.page(key:key,query:"",offset:0,using:session)
                preconditionFailure("Expected an API error")
            } catch let error as Giphy.Failure {
                precondition(error == (key == "limited" ? .busy : .key))
            }
        }
        for (address,size) in [("https://unrelated.invalid/a.gif","35"),
                               ("https://media.giphy.com/noimage","35"),
                               ("https://media.giphy.com/test.gif","7000000")] {
            do {
                _ = try await Giphy.gif(.init(url:URL(string:address)!,size:size),preview:false,using:session)
                preconditionFailure("Expected to reject invalid media")
            } catch Giphy.Failure.media {}
        }
        print("GIF search, paging, error handling and media checks passed")
    }
}
