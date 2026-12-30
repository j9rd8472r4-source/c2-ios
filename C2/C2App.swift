import QuickLook
import SwiftUI

@main struct C2App: App {
    @State private var laptop = Laptop()
    var body: some Scene {
        WindowGroup { Root(laptop: laptop).tint(.ink) }
    }
}

struct Root: View {
    @Bindable var laptop: Laptop
    @Environment(\.openURL) private var openURL
    var body: some View {
        ZStack {
            Color.ground.ignoresSafeArea()
            if let pass = laptop.pass {
                Screens(laptop: laptop, pass: pass)
                    .id(pass)
                    .ignoresSafeArea(.container)
                    .opacity(laptop.showing == .screens ? 1 : 0)
                    .accessibilityHidden(laptop.showing != .screens)
                if laptop.showing == .opening { Text("Opening C2").words().foregroundStyle(Color.quiet) }
                if laptop.showing == .away { Away(laptop: laptop) }
            } else {
                Pairing(laptop: laptop)
            }
        }
        .quickLookPreview($laptop.file)
        .onOpenURL { laptop.offered = Offer($0) ; if laptop.offered == nil { laptop.problem = "That isn't a C2 code." } }
        // A link could come from anywhere, so it never connects without a yes
        .alert("Connect to this laptop?", isPresented: Binding(get: { laptop.offered != nil }, set: { if !$0 { laptop.offered = nil } }), presenting: laptop.offered) { offer in
            Button("Connect") { Task { await laptop.pair(offer) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("\($0.base.host() ?? "")\n\nOnly connect if you just scanned the code on your own laptop.") }
    }
}

/** First start: point the phone at the code on the laptop */
struct Pairing: View {
    let laptop: Laptop
    @State private var scanning = false
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Text("Connect to your laptop").title()
            Text("Turn on Tailscale on this phone. Then open C2 on your laptop, press Phone, and scan the code it shows.").words().foregroundStyle(Color.quiet)
            if let problem = laptop.problem { Cue(problem, .stop).accessibilityAddTraits(.updatesFrequently) }
            Spacer()
            Button(laptop.pairing ? "Connecting" : "Scan the code") { laptop.problem = nil; scanning = true }.buttonStyle(Pill(main: true)).disabled(laptop.pairing)
        }
        .multilineTextAlignment(.center).padding(24)
        .sheet(isPresented: $scanning) {
            Scanner { text in
                scanning = false
                if let offer = URL(string: text).flatMap(Offer.init) { Task { await laptop.pair(offer) } }
                else { laptop.problem = "That isn't a C2 code." }
            }
        }
    }
}

/** The laptop can't be reached. The screens stay underneath, so half-typed words aren't lost. */
struct Away: View {
    let laptop: Laptop
    @Environment(\.openURL) private var openURL
    @State private var forgetting = false
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Text("Can't reach your laptop").title()
            Text("It may be off or asleep, or C2 may be closed on it. Check Tailscale is on here too. C2 comes back by itself.").words().foregroundStyle(Color.quiet)
            Spacer()
            Button("Try again") { laptop.retry += 1 }.buttonStyle(Pill(main: true))
            Button("Start in cloud") { openURL(URL(string: "https://claude.ai/code")!) }.buttonStyle(Pill())
            Text("Opens the Claude app. Cloud jobs run with your laptop off.").small().foregroundStyle(Color.quiet)
            Button("Connect to a different laptop") { forgetting = true }.buttonStyle(.plain).small().foregroundStyle(Color.quiet).frame(minHeight: 44)
        }
        .multilineTextAlignment(.center).padding(24)
        // The keyboard would stay up from the page underneath and squash this
        .onAppear { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
        .confirmationDialog("Disconnect from this laptop?", isPresented: $forgetting, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { laptop.forget() }
        } message: { Text("You'll need to scan the code on your laptop again.") }
    }
}

// --- The look, from DESIGN.md ---
extension Color {
    private static func both(_ light: UInt, _ dark: UInt) -> Color {
        Color(UIColor { t in
            let c = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(c >> 16 & 255) / 255, green: CGFloat(c >> 8 & 255) / 255, blue: CGFloat(c & 255) / 255, alpha: 1)
        })
    }
    static let ground = both(0xF6F8F8, 0x15191A), ink = both(0x17201F, 0xE6EAE8), onInk = both(0xFFFFFF, 0x15191A)
    static let quiet = both(0x55625F, 0x97A19E), edge = both(0xB9C4C1, 0x56625F), stop = both(0xB3301C, 0xF0705A)
}
extension View {
    func title() -> some View { font(.custom("Schibsted Grotesk", size: 32, relativeTo: .largeTitle).weight(.semibold)).tracking(-0.6).foregroundStyle(Color.ink) }
    func words() -> some View { font(.custom("Schibsted Grotesk", size: 18, relativeTo: .body)).lineSpacing(3) }
    func small() -> some View { font(.custom("Schibsted Grotesk", size: 15, relativeTo: .subheadline)) }
}
struct Cue: View {
    let text: String, color: Color
    init(_ text: String, _ color: Color) { self.text = text; self.color = color }
    var body: some View { HStack(alignment: .firstTextBaseline, spacing: 8) { Circle().frame(width: 10, height: 10); Text(text).words().fontWeight(.semibold) }.foregroundStyle(color) }
}
struct Pill: ButtonStyle {
    var main = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.custom("Schibsted Grotesk", size: 18, relativeTo: .body).weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(main ? Color.onInk : Color.ink)
            .background(Capsule().fill(main ? Color.ink : .clear)).overlay(Capsule().stroke(main ? Color.ink : Color.edge))
            .opacity(configuration.isPressed ? 0.7 : 1).contentShape(Capsule())
    }
}
