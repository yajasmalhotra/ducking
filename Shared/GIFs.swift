import Foundation
import ImageIO
import UniformTypeIdentifiers

// A search session belongs to the open picker. No host text, cookies,
// user identifiers, logged URLs or persistent cache enter these requests.
enum Giphy {
    struct Rendition: Decodable {
        let url:URL
        let size:String?
    }
    struct Images: Decodable {
        let fixed_width_small, fixed_height_small, fixed_height, downsized, original: Rendition?
        var preview:Rendition? { fixed_width_small ?? fixed_height_small ?? fixed_height }
        var copy:Rendition? { downsized ?? fixed_height ?? original ?? preview }
    }
    struct Item: Decodable, Identifiable {
        let id:String
        let title:String?
        let images: Images
    }
    struct Page:Decodable {
        let data:[Item]
        let pagination:Pagination?
        struct Pagination:Decodable { let total_count:Int }
    }
    enum Failure:Error, LocalizedError {
        case key, busy, network, media
        var errorDescription:String? {
            switch self {
            case .key: "Check the GIPHY key in Ducking."
            case .busy: "GIPHY limit reached. Try again later."
            case .network: "Couldn’t reach GIPHY. Try again."
            case .media: "Couldn’t load this GIF. Try another."
            }
        }
    }
    static let session:URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.urlCredentialStorage = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpMaximumConnectionsPerHost = 3
        c.timeoutIntervalForRequest = 12
        c.timeoutIntervalForResource = 20
        return URLSession(configuration:c)
    }()

    static func searchURL(key:String,query:String,offset:Int) throws -> URL {
        guard !key.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw Failure.key }
        var u = URLComponents()
        u.scheme = "https"
        u.host = "api.giphy.com"
        u.path = query.isEmpty ? "/v1/gifs/trending" : "/v1/gifs/search"
        var items = [URLQueryItem(name:"api_key",value:key),URLQueryItem(name:"rating",value:"pg"),
                     URLQueryItem(name:"limit",value:"12"),URLQueryItem(name:"offset",value:String(offset))]
        if !query.isEmpty { items.append(URLQueryItem(name:"q",value:query)) }
        u.queryItems = items
        u.percentEncodedQuery = u.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        guard let url = u.url else { throw Failure.network }
        return url
    }
    private static func fetch(_ url:URL,limit:Int,using client:URLSession) async throws -> Data {
        guard url.scheme == "https", let host = url.host, host.hasSuffix(".giphy.com"),
              url.user == nil, url.password == nil else { throw Failure.media }
        let (data,response) = try await client.data(from:url)
        try Task.checkCancellation()
        switch (response as? HTTPURLResponse)?.statusCode {
        case 401,403: throw Failure.key
        case 429: throw Failure.busy
        case 200: break
        default: throw Failure.network
        }
        guard !data.isEmpty, data.count <= limit else { throw Failure.media }
        return data
    }
    static func page(key:String,query:String,offset:Int,using client:URLSession = session) async throws -> Page {
        let url = try searchURL(key:key,query:query,offset:offset)
        let data = try await fetch(url,limit:2_000_000,using:client)
        return try JSONDecoder().decode(Page.self,from:data)
    }
    static func gif(_ file:Rendition?,preview:Bool,using client:URLSession = session) async throws -> Data {
        let limit = preview ? 1_500_000 : 5_000_000
        guard let file, (Int(file.size ?? "") ?? 0) <= limit else { throw Failure.media }
        let data = try await fetch(file.url,limit:limit,using:client)
        guard let src = CGImageSourceCreateWithData(data as CFData,nil),
              CGImageSourceGetType(src) as String? == UTType.gif.identifier,
              CGImageSourceGetCount(src) > 0 else { throw Failure.media }
        return data
    }
}

#if os(iOS)
import SwiftUI
import UIKit

// Decode the visible thumbnail one frame at a time. An animated UIImage
// would keep every decoded frame of every cell in the extension's heap.
private actor GIFFrames {
    private let source:CGImageSource
    private let count:Int
    private var index = 0
    init?(_ bytes:Data) {
        guard let src = CGImageSourceCreateWithData(bytes as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
              CGImageSourceGetCount(src) > 0 else { return nil }
        source = src
        count = CGImageSourceGetCount(src)
    }
    func next() -> (CGImage,Double)? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                       kCGImageSourceThumbnailMaxPixelSize:200,kCGImageSourceShouldCacheImmediately:true] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source,index,options) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source,index,nil) as? [CFString:Any]
        let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString:Any]
        let delay = gif?[kCGImagePropertyGIFDelayTime] as? Double ?? 0.1
        index = (index+1)%count
        return (image,count == 1 ? 0 : max(0.08,delay))
    }
}

private struct GIFPreview:View {
    let item:Giphy.Item
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frame:CGImage?
    @State private var unavailable = false
    var body:some View {
        GeometryReader { proxy in
            ZStack {
                Color.primary.opacity(0.07)
                if let frame {
                    Image(decorative:frame,scale:1).resizable().scaledToFit()
                } else if unavailable {
                    Image(systemName:"photo.badge.exclamationmark")
                } else { ProgressView() }
            }
            .frame(width:proxy.size.width,height:proxy.size.height)
        }
        .clipShape(RoundedRectangle(cornerRadius:10))
        .task(id:reduceMotion) {
            do {
                let data = try await Giphy.gif(item.images.preview,preview:true)
                guard let frames = GIFFrames(data) else { throw Giphy.Failure.media }
                while !Task.isCancelled {
                    guard let (image,delay) = await frames.next() else { throw Giphy.Failure.media }
                    frame = image
                    if delay == 0 || reduceMotion { break }
                    try await Task.sleep(for:.seconds(delay))
                }
            } catch { if !Task.isCancelled { unavailable = true } }
        }
        .onDisappear { frame = nil }
    }
}

// A separate editor with no document proxy, prediction model or defaults.
// Query characters cannot enter the host app or its learning history.
struct PanelQuery:View {
    @State var text:String
    let settings:Preferences
    var previewWriting:((String,WritingChoice)->Void)? = nil
    var agentHost:String? = nil
    var agentPicker:AnyView? = nil
    let cancel:()->Void
    let submit:(String)->Void
    @StateObject private var input = Typing(url:nil,defaults:nil)
    @Environment(\.dynamicTypeSize) private var textSize

    // Limit live matching to writing commands. Snippets, keys and links
    // stay out of the field while typing and are searched on submission.
    @ViewBuilder private var writingShortcut:some View {
        if let previewWriting, !textSize.isAccessibilitySize, text.count >= 3 {
            let target = settings.translateTo ?? "English"
            if let choice = ToolSearch(text,target:target,custom:settings.writingCommands ?? []).suggested {
                let title = choice.title(target:target)
                Button { previewWriting(text,choice) } label: {
                    ViewThatFits(in:.horizontal) {
                        Label(title,systemImage:choice.icon).fixedSize()
                        Text(title).fixedSize()
                        Image(systemName:choice.icon)
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
                    .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                }
                .frame(maxWidth:154,alignment:.trailing)
                .accessibilityLabel("Preview "+title)
                .accessibilityHint("Open the writing action without sending text")
            }
        }
    }

    var body:some View {
        let query = $text
        let send = submit
        let asking = agentHost != nil
        let toolSearch = previewWriting != nil
        let limit = asking ? AgentConnection.maxQuestion : 50
        let header = HStack {
            Button(action:cancel) {
                Image(systemName:"chevron.left").frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel(toolSearch ? "Back to commands" : asking ? "Cancel question" : "Cancel GIF search")
            VStack(alignment:.leading,spacing:1) {
                if let agentHost {
                    Text(agentHost).font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                Text(verbatim:text.isEmpty ? (toolSearch ? "Search tools or enter a value" : asking ? "Ask a question" : "Search GIFs") : text)
                    .lineLimit(1).truncationMode(.head)
                    .foregroundStyle(text.isEmpty ? .secondary : .primary)
            }.frame(maxWidth:.infinity,alignment:.leading)
            writingShortcut
            agentPicker
            Button { text = ""; input.refresh() } label: {
                Image(systemName:"xmark.circle.fill").frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel(toolSearch ? "Clear tool search" : asking ? "Clear question" : "Clear GIF search")
        }
        Board(typing:input,systemBackdrop:true,searchHeader:AnyView(header))
            .onAppear {
                input.predictions = false
                input.capitalize = false
                input.returnAction = asking ? .send : .search
                input.context = { query.wrappedValue }
                input.insert = { value in
                    if value == "\n" { send(query.wrappedValue) }
                    else if query.wrappedValue.count+value.count <= limit { query.wrappedValue += value }
                }
                input.erase = {
                    if !query.wrappedValue.isEmpty { query.wrappedValue.removeLast() }
                }
                var prefs = Preferences()
                prefs.colors = settings.colors
                prefs.tapAreas = settings.tapAreas
                prefs.swipeSensitivity = .off
                prefs.previews = settings.previews
                prefs.doubleSpace = false
                input.apply(prefs)
            }
            .onDisappear { input.endSession() }
    }
}

struct GIFPanel:View {
    let key:String?
    let fullAccess:Bool
    let settings:Preferences
    let close:()->Void
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""
    @State private var editing = false
    @State private var items:[Giphy.Item] = []
    @State private var offset = 0
    @State private var hasMore = false
    @State private var request = UUID()
    @State private var notice:String?
    @State private var copying:Giphy.Item?
    @State private var busy = false

    private var setup:String? {
        if key?.isEmpty != false { return "Add your GIPHY key in Ducking → Personalize keyboard → GIFs." }
        if !fullAccess { return "Turn on Allow Full Access for Ducking in iOS Keyboard settings to use online GIFs." }
        return nil
    }
    var body:some View {
        if editing {
            PanelQuery(text:query,settings:settings,cancel:{ editing = false }) { text in
                query = text
                offset = 0
                editing = false
                request = UUID()
            }
        } else {
            VStack(spacing:4) {
                HStack(spacing:4) {
                    Button(action:close) {
                        Image(systemName:"chevron.left").frame(width:44,height:44).contentShape(Rectangle())
                    }.accessibilityLabel("Back to tools")
                    Button { editing = true } label: {
                        HStack(spacing:6) {
                            Image(systemName:"magnifyingglass")
                            Text(query.isEmpty ? "Search GIFs" : query).lineLimit(1)
                            Spacer(minLength:0)
                        }
                        .frame(height:44).contentShape(Rectangle())
                    }.disabled(setup != nil || copying != nil)
                    if let url = Bundle.main.url(forResource:scheme == .dark ? "GiphyDark" : "GiphyLight",withExtension:"png"),
                       let mark = UIImage(contentsOfFile:url.path) {
                        Image(uiImage:mark).renderingMode(.original).resizable().scaledToFit()
                            .frame(width:112,height:26).accessibilityLabel("Powered by GIPHY")
                    } else {
                        Text("Powered by GIPHY").font(.caption.bold())
                    }
                }.frame(height:44)
                if let setup {
                    Text(setup).multilineTextAlignment(.center).padding(.horizontal)
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else if busy {
                    ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity)
                } else if items.isEmpty {
                    Button { request = UUID() } label: {
                        Label(notice ?? "No GIFs found. Try another search.",systemImage:"arrow.clockwise")
                            .multilineTextAlignment(.center).padding()
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    GeometryReader { bounds in
                        let h = max(44,(bounds.size.height-6)/2)
                        ScrollView(.horizontal,showsIndicators:false) {
                            LazyHGrid(rows:[GridItem(.fixed(h),spacing:6),GridItem(.fixed(h),spacing:6)],spacing:6) {
                                ForEach(items) { item in
                                    Button { copying = item } label: {
                                        GIFPreview(item:item).frame(width:max(82,(bounds.size.width-12)/3),height:h)
                                    }.accessibilityLabel("Copy "+(item.title ?? "GIF"))
                                }
                            }
                        }.id(request).disabled(copying != nil)
                    }
                    HStack {
                        Button { offset = max(0,offset-12); request = UUID() } label: {
                            Image(systemName:"chevron.backward").frame(width:44,height:44).contentShape(Rectangle())
                        }.disabled(offset == 0).accessibilityLabel("Previous GIFs")
                        Text(copying != nil ? "Copying…" : notice ?? "Tap a GIF to copy")
                            .font(.subheadline).frame(maxWidth:.infinity).multilineTextAlignment(.center)
                        Button { offset += 12; request = UUID() } label: {
                            Image(systemName:"chevron.forward").frame(width:44,height:44).contentShape(Rectangle())
                        }.disabled(!hasMore).accessibilityLabel("Next GIFs")
                    }.disabled(copying != nil)
                }
            }
            .padding(.horizontal,10)
            .task(id:request) {
                guard setup == nil, let key else { return }
                busy = true
                notice = nil
                items = []
                do {
                    let page = try await Giphy.page(key:key,query:query,offset:offset)
                    try Task.checkCancellation()
                    items = page.data
                    hasMore = !items.isEmpty && offset+items.count < (page.pagination?.total_count ?? offset+12)
                } catch {
                    guard !Task.isCancelled else { return }
                    notice = (error as? Giphy.Failure ?? .network).localizedDescription
                }
                busy = false
            }
            .task(id:copying?.id) {
                guard let item = copying, fullAccess else { return }
                do {
                    let data = try await Giphy.gif(item.images.copy,preview:false)
                    try Task.checkCancellation()
                    UIPasteboard.general.setItems([[UTType.gif.identifier:data]],
                        options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(120)])
                    notice = "Copied. Touch and hold the message to paste."
                    UIAccessibility.post(notification:.announcement,argument:notice)
                } catch {
                    guard !Task.isCancelled else { return }
                    notice = "Couldn’t copy. Try another GIF."
                }
                copying = nil
            }
        }
    }
}
#endif
